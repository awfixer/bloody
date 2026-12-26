#!/usr/bin/env bash
# Reproducible macOS/Linux verification & Win64 IR emission script for the native Windows
# proof harness (`tools/verify/windows-abi`).
#
# Usage:
#   ./tools/verify/windows-abi/emit_ir_cross.sh [OUT_DIR] [TARGET]
#   TARGET=aarch64-pc-windows-msvc BDC_BIN=/path/to/bdc BDC_STD_STORE=/path/to/std-store \
#       ./tools/verify/windows-abi/emit_ir_cross.sh /tmp/win-m1-out
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT_DIR="${1:-/tmp/win-m1-proof-out}"
TARGET="${2:-${TARGET:-x86_64-pc-windows-msvc}}"
case "$TARGET" in
    x86_64-pc-windows-msvc|aarch64-pc-windows-msvc) ;;
    *)
        echo "error: unsupported Windows target '$TARGET' (expected x86_64-pc-windows-msvc or aarch64-pc-windows-msvc)" >&2
        exit 1
        ;;
esac
BDC_BIN="${BDC_BIN:-$(command -v bdc || true)}"
if [[ -z "$BDC_BIN" && -x "$HOME/.local/bin/bdc" ]]; then
    BDC_BIN="$HOME/.local/bin/bdc"
fi
if [[ -z "$BDC_BIN" || ! -x "$BDC_BIN" ]]; then
    echo "error: could not find bdc binary (set BDC_BIN=/path/to/bdc)" >&2
    exit 1
fi

echo "==> Bloody binary: $BDC_BIN ($("$BDC_BIN" --version))"
if [[ -n "${BDC_STD_STORE:-}" ]]; then
    echo "==> std-store:    $BDC_STD_STORE"
fi
echo "==> Target:       $TARGET"
echo "==> Output dir:   $OUT_DIR"
mkdir -p "$OUT_DIR"

# Stage standalone packages outside any enclosing Bloody repo checkout so `std-store`
# mounts cleanly and the source tree stays free of `.bdc/` directories.
STAGE_DIR="$OUT_DIR/stage"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR"
cp -R "$SCRIPT_DIR/exe" "$STAGE_DIR/exe"
cp -R "$SCRIPT_DIR/dll" "$STAGE_DIR/dll"
rm -rf "$STAGE_DIR/exe/.bdc" "$STAGE_DIR/dll/.bdc"

# 1. Verify win_m1_exe (load, check, lint, emit Win64 LLVM IR).
echo "==> [1/4] win_m1_exe: load + check + lint"
pushd "$STAGE_DIR/exe" >/dev/null
"$BDC_BIN" load .
"$BDC_BIN" check src/
"$BDC_BIN" lint src/

echo "==> [2/4] win_m1_exe: emit $TARGET LLVM IR"
rm -rf "$OUT_DIR/exe-ir"
"$BDC_BIN" build --emit-ir win_m1_exe.main --target "$TARGET" -o "$OUT_DIR/exe-ir"
if ! grep -q "call ptr @__bloody_cell_alloc(i64 [0-9]*, i64 64," "$OUT_DIR/exe-ir"/*.ll; then
    echo "error: expected @__bloody_cell_alloc(..., i64 64, ...) in emitted Win64 IR" >&2
    exit 1
fi
if ! grep -q "SetUnhandledExceptionFilter" "$OUT_DIR/exe-ir"/*.ll || ! grep -q "RtlCaptureStackBackTrace" "$OUT_DIR/exe-ir"/*.ll; then
    echo "error: expected Windows SEH crash handler (SetUnhandledExceptionFilter + RtlCaptureStackBackTrace) in Win64 IR" >&2
    exit 1
fi
echo "    verified @__bloody_cell_alloc(align=64) + SEH backtrace runtime in Win64 EXE IR shards"
popd >/dev/null

# 2. Verify win_m1_dll (load, check, lint, generate C11 header, emit Win64 CDylib IR, host smoke).
echo "==> [3/4] win_m1_dll: load + check + lint + --emit-header + Win64 CDylib IR"
pushd "$STAGE_DIR/dll" >/dev/null
"$BDC_BIN" load .
"$BDC_BIN" check src/
"$BDC_BIN" lint src/

HOST_OS="$(uname -s)"
if [[ "$HOST_OS" == "Darwin" ]]; then
    HOST_LIB="$OUT_DIR/libwin_m1_dll.dylib"
    RPATH_FLAG="-Wl,-rpath,$OUT_DIR"
else
    HOST_LIB="$OUT_DIR/libwin_m1_dll.so"
    RPATH_FLAG="-Wl,-rpath,$OUT_DIR"
fi

"$BDC_BIN" build win_m1_dll --cdylib --dev \
    --emit-header "$OUT_DIR/win_m1_dll.h" \
    -o "$HOST_LIB"

rm -rf "$OUT_DIR/dll-ir"
"$BDC_BIN" build --emit-ir win_m1_dll --cdylib --target "$TARGET" -o "$OUT_DIR/dll-ir"
if ! grep -q "dllexport" "$OUT_DIR/dll-ir"/*.ll; then
    echo "error: expected dllexport symbols in emitted Win64 CDylib IR" >&2
    exit 1
fi
echo "    verified dllexport symbols in Win64 CDylib IR shards"
popd >/dev/null

# 3. Host smoke test of c_abi_driver.c under strict C11 -Werror (verifies header & assertions).
echo "==> [4/4] c_abi_driver.c: host C11 -Wall -Wextra -Werror smoke"
clang -std=c11 -Wall -Wextra -Werror -O2 \
    -I "$OUT_DIR" \
    "$SCRIPT_DIR/c_abi_driver.c" \
    "$HOST_LIB" \
    "$RPATH_FLAG" -lm -lpthread \
    -o "$OUT_DIR/c_abi_driver_host"

"$OUT_DIR/c_abi_driver_host"
BDC_RT_SCRUB=1 BDC_RT_NOCACHE=1 "$OUT_DIR/c_abi_driver_host"

"$OUT_DIR/c_abi_driver_host" --trigger-ffi-trap | grep -x 'WIN_M1_FFI_TRAP_PASS'

cp "$SCRIPT_DIR/c_abi_driver.c" "$OUT_DIR/c_abi_driver.c"
if [[ -n "${TARBALL_OUT:-}" ]]; then
    COPYFILE_DISABLE=1 tar -czf "$TARBALL_OUT" -C "$OUT_DIR" exe-ir dll-ir win_m1_dll.h c_abi_driver.c
    echo "==> Wrote portable tarball (COPYFILE_DISABLE=1): $TARBALL_OUT"
fi
echo "==> Done. Artifacts in $OUT_DIR:"
ls -la "$OUT_DIR"