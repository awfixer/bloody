/* Shared Darwin (macOS and iOS) Keychain C ABI for `pkg/ui/desktop` (`namespace ui.desktop`).
 *
 * Implemented in `darwin/keychain_darwin.m` using only `Foundation` and `Security`
 * (no AppKit or UIKit dependency). Bloody validates keys and secrets before crossing FFI;
 * the Darwin implementation repeats all boundary, NUL, and UTF-8 checks as defense-in-depth.
 */
#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Status codes returned by `bloody_ui_desktop_cred_*` operations. */
#define BLOODY_UI_CRED_OK                   0
#define BLOODY_UI_CRED_ERR_NOT_FOUND        (-1)
#define BLOODY_UI_CRED_ERR_ACCESS_DENIED    (-2)
#define BLOODY_UI_CRED_ERR_INVALID_KEY      (-3)
#define BLOODY_UI_CRED_ERR_INVALID_SECRET   (-4)
#define BLOODY_UI_CRED_ERR_BUFFER_TOO_SMALL (-5)
#define BLOODY_UI_CRED_ERR_FAILED           (-6)

/* Byte limits matching `MAX_CREDENTIAL_KEY_BYTES` and `MAX_CREDENTIAL_SECRET_BYTES` in `cred.bd`. */
#define BLOODY_UI_CRED_MAX_KEY_BYTES    256u
#define BLOODY_UI_CRED_MAX_SECRET_BYTES 65536u

/* Reads the generic-password secret for `(svc, acct)` into `out[0..out_cap]`.
 *
 * `out_len` must be non-NULL and is zeroed on entry. On `BLOODY_UI_CRED_OK`,
 * `*out_len` holds the number of bytes copied into `out` (`1..=BLOODY_UI_CRED_MAX_SECRET_BYTES`).
 * If the stored secret exists and is larger than `out_cap` (or `out == NULL`),
 * `*out_len` is set to the required length and `BLOODY_UI_CRED_ERR_BUFFER_TOO_SMALL` is returned.
 */
int32_t bloody_ui_desktop_cred_get(
    const uint8_t *svc, uint64_t svc_len,
    const uint8_t *acct, uint64_t acct_len,
    uint8_t *out, uint64_t out_cap,
    uint64_t *out_len
);

/* Atomically inserts or updates the generic-password secret for `(svc, acct)`. */
int32_t bloody_ui_desktop_cred_set(
    const uint8_t *svc, uint64_t svc_len,
    const uint8_t *acct, uint64_t acct_len,
    const uint8_t *secret, uint64_t secret_len
);

/* Deletes the generic-password secret for `(svc, acct)`, or returns `BLOODY_UI_CRED_ERR_NOT_FOUND`. */
int32_t bloody_ui_desktop_cred_delete(
    const uint8_t *svc, uint64_t svc_len,
    const uint8_t *acct, uint64_t acct_len
);

#ifdef __cplusplus
}
#endif
