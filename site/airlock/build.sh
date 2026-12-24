#!/bin/sh
# Run from site/concepts/home. Only the compile step needs Bloody and wasm-ld.
set -eu
if [ "${1:-}" = compile ]; then
    bdc="${BLOOD:-bdc}"
    if [ ! -d .bloody ]; then "$bdc" load --stage-only .; fi
    "$bdc" check airlock
    "$bdc" test airlock
    "$bdc" build airlock --cdylib --target wasm32-unknown-unknown -o airlock.wasm
    exit
fi
dir=../dist/airlock-build
mkdir -p "$dir/airlock" "$dir/pkg/verify"
cp airlock/*.bd "$dir/airlock/"
{
    printf 'namespace airlock\n\n'
    sed -n '/^fn has_byte/,/^}/p' examples.bd
    cat airlock/scan.template
} > "$dir/airlock/scan.bd"
cp airlock/workspace.template "$dir/workspace.bd"
cp airlock/build.sh "$dir/"
rsync -a --delete --exclude='*_tests.bd' --exclude=verify_walks.bd ../../../pkg/verify/ "$dir/pkg/verify/"
if [ "${1:-}" = stage ]; then exit; fi
(cd "$dir" && sh build.sh compile)
cp "$dir/airlock.wasm" ../dist/airlock.wasm