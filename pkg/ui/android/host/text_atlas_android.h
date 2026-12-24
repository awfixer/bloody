// C23 shelf-packed R8 text-run atlas, collision-free run cache, and `TextRun` quad emitter.
//
// Shapes single-line `TextRun` entries into normalized textured quads backed by an R8 mask
// and a lazy RGBA8 atlas (1 px outer zero-alpha border and 1 px gutter between packed
// runs, safe for `CLAMP_TO_EDGE` linear filtering). Bloody wraps and ellipsizes before submission.
//
// Threading and lifetime contract:
// - Instances are NOT internally synchronized; callers must serialize all access on the
//   owning renderer thread.
// - The `src->ctx` passed to `bloody_android_text_atlas_create` (and any backing state
//   referenced by `src->rasterize`, `src->font_metrics`, and `src->free_bitmap`) must
//   remain alive until `bloody_android_text_atlas_destroy` returns.
// - `face` indices `>= 7` are normalized to slot `0` before lookup and rasterization to
//   match `pkg/ui/android/host/text_android.h` without duplicating cache entries.
#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "text_android.h"
#include "../../ui_host_abi.h"

#ifdef __cplusplus
extern "C" {
#endif

#define BLOODY_ANDROID_ATLAS_DEFAULT_DIM 2048u
#define BLOODY_ANDROID_ATLAS_MIN_DIM     256u
#define BLOODY_ANDROID_ATLAS_MAX_DIM     4096u
#define BLOODY_ANDROID_ATLAS_MAX_RUNS    262144u
#define BLOODY_ANDROID_ATLAS_MAX_KEY_BYTES 65536u

typedef struct BloodyAndroidTextAtlas BloodyAndroidTextAtlas;

typedef struct BloodyAndroidTextSource {
    void *ctx;
    // Rasterize `text[0..text_len)` at `size_pt` (logical dp) and `scale` (px/dp) into
    // `*out` (zeroed on entry). Returning `true` transfers `out->argb` ownership until
    // `free_bitmap(out)` is called.
    bool (*rasterize)(
        void *ctx,
        const uint8_t *text,
        uint64_t text_len,
        float size_pt,
        uint32_t face,
        float scale,
        uint32_t ink,
        BloodyAndroidTextBitmap *out);
    // Optional (may be `NULL`). Writes `{ ascent, descent, leading, cap_height }` in
    // logical dp (all `>= 0`, `ascent > 0`).
    bool (*font_metrics)(void *ctx, float size_pt, uint32_t face, float out[4]);
    // Release a bitmap returned by a successful `rasterize` call.
    void (*free_bitmap)(BloodyAndroidTextBitmap *bmp);
} BloodyAndroidTextSource;

typedef struct BloodyAndroidTextQuad {
    float rect[4];       // (x, y, w, h) in logical dp.
    float uv[4];         // (u0, v0, u1, v1) normalized in [0, 1].
    float color[4];      // Linear premultiplied RGBA.
    float clip[4];       // (x, y, w, h) in logical dp; all-zero = unclipped, non-positive area = hidden.
    float clip_radii[4]; // (tl, tr, br, bl) corner radii in logical dp.
    float fade_y;        // Soft vertical clip feather in logical dp (0..255; 0 = sharp).
    float fade_clip_y[2];// Original parent vertical clip (y, h) in logical dp when fade_y > 0.
    uint8_t overlay;     // 0 = base, 1 = overlay.
    uint8_t band;        // 0..255 draw band.
    bool colored;        // Sample the lazy RGBA plane instead of the R8 mask.
} BloodyAndroidTextQuad;

// Create a square `dim x dim` R8 atlas at display `scale` (px/dp). `dim == 0` selects
// `BLOODY_ANDROID_ATLAS_DEFAULT_DIM`; otherwise `dim` must be a power of two in
// `[BLOODY_ANDROID_ATLAS_MIN_DIM, BLOODY_ANDROID_ATLAS_MAX_DIM]`. `scale` must be finite
// and `> 0`. `src`, `src->rasterize`, and `src->free_bitmap` are required; `*src` is
// copied. The initial pixel buffer is zeroed, marked dirty over `[0, dim)`, and assigned
// generation 1. Returns `NULL` on invalid arguments or allocation failure.
BLOODY_ANDROID_EXPORT BloodyAndroidTextAtlas *bloody_android_text_atlas_create(
    uint32_t dim,
    float scale,
    const BloodyAndroidTextSource *src);

// Destroy `a` and release all host memory owned by it. Safe to call with `NULL`.
BLOODY_ANDROID_EXPORT void bloody_android_text_atlas_destroy(BloodyAndroidTextAtlas *a);

// Zero the pixel buffer, reset shelf packing, evict all cached runs and font metrics,
// mark `[0, dim)` dirty, and increment the atlas generation. Safe to call with `NULL`.
BLOODY_ANDROID_EXPORT void bloody_android_text_atlas_clear(BloodyAndroidTextAtlas *a);

// Update the display scale (px/dp). If `scale` differs from the current scale (and is
// finite and `> 0`), calls `bloody_android_text_atlas_clear` and returns `true`. Returns
// `false` without clearing when `a` is `NULL`, `scale` is invalid, or unchanged.
BLOODY_ANDROID_EXPORT bool bloody_android_text_atlas_set_scale(
    BloodyAndroidTextAtlas *a,
    float scale);

// Shape single-line `runs[0..run_count)` into `out[0..out_cap)`. Both `*out_base_count`
// and `*out_overlay_count` are zeroed on entry whenever non-`NULL`.
//
// Emitted quads are partitioned into `[0, *out_base_count)` (base, ascending `band`,
// stable within band) followed by `[*out_base_count, *out_base_count + *out_overlay_count)`
// (overlay, ascending `band`, stable within band); truncation at `out_cap` keeps the
// leading prefix of that final paint order.
//
// Each plane that held entries from an earlier frame can clear once when full.
// Restart emission to avoid stale UVs; leave the other plane intact. If one frame
// exceeds a plane's capacity, skip its remaining misses. A bitmap must fit inside
// the plane's one-pixel border, and its key must fit BLOODY_ANDROID_ATLAS_MAX_KEY_BYTES.
// `text_bytes` may be `NULL` when `text_len == 0`.
//
// Returns `false` on invalid arguments (including `run_count > BLOODY_ANDROID_ATLAS_MAX_RUNS`)
// or scratch-buffer allocation failure.
BLOODY_ANDROID_EXPORT bool bloody_android_text_atlas_shape(
    BloodyAndroidTextAtlas *a,
    const TextRun *runs,
    uint32_t run_count,
    const uint8_t *text_bytes,
    uint64_t text_len,
    const ClipRect *clips,
    uint32_t clip_count,
    BloodyAndroidTextQuad *out,
    uint32_t out_cap,
    uint32_t *out_base_count,
    uint32_t *out_overlay_count);

// Borrow the optional RGBA8 plane for uploads. Its width is the mask dimension.
// It shares the owner's lifetime and has its own cache, generation and dirty rows.
BLOODY_ANDROID_EXPORT BloodyAndroidTextAtlas *bloody_android_text_atlas_color(
    BloodyAndroidTextAtlas *a, uint32_t *height);

// Consume and return the pending dirty row span `[out_y0, out_y1)` in pixels. Returns
// `false` if `a` is `NULL` or nothing is dirty. Either output pointer may be `NULL` to
// discard that bound.
BLOODY_ANDROID_EXPORT bool bloody_android_text_atlas_take_dirty(
    BloodyAndroidTextAtlas *a,
    uint32_t *out_y0,
    uint32_t *out_y1);

// Return a read-only pointer to the tightly packed R8 or RGBA8 pixel buffer (or
// `NULL` when `a` is `NULL`). Writes `dim` (or `0`) to `*out_dim` when non-`NULL`.
BLOODY_ANDROID_EXPORT const uint8_t *bloody_android_text_atlas_pixels(
    const BloodyAndroidTextAtlas *a,
    uint32_t *out_dim);

// Return the monotonic atlas generation (starts at 1 for a valid atlas, increments on
// every clear saturating at `UINT64_MAX`, returns 0 for `NULL`).
BLOODY_ANDROID_EXPORT uint64_t bloody_android_text_atlas_generation(
    const BloodyAndroidTextAtlas *a);

#ifdef __cplusplus
}
#endif
