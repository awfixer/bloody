#!/bin/sh
# A standalone package. Sync this directory to a worker with wasm-ld.
set -eu
if [ "${1:-}" = stage ]; then
    mkdir -p ../dist/universe-build
    cp universe/*.bd universe/build.sh ../dist/universe-build/
    exit
fi
bdc="${BLOOD:-bdc}"
if [ ! -d .bloody ]; then "$bdc" load --stage-only .; fi
"$bdc" check .
"$bdc" test light_tests.bd
"$bdc" build universe --cdylib --target wasm32-unknown-unknown -o universe.wasm
