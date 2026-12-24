#!/bin/sh
# Build libbloody_grammar shared library from pkg/grammar.
# Usage: pkg/grammar/build.sh [-o PATH] [--db DIR] [--emit-header PATH]
set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH='' cd -- "$SCRIPT_DIR/../.." && pwd)
BDC_BIN=${BDC_BIN:-bdc}
BDC_CPU=${BDC_CPU:-}
DB=${DB:-}
HEADER=${HEADER:-}
OS=$(uname -s)

if [ "$OS" = "Darwin" ]; then
    OUT=${OUT:-"$ROOT/target/libbloody_grammar.dylib"}
else
    OUT=${OUT:-"$ROOT/target/libbloody_grammar.so"}
fi

while [ "$#" -gt 0 ]; do
    case "$1" in
        -o|--out) OUT=$2; shift 2 ;;
        --db) DB=$2; shift 2 ;;
        --emit-header) HEADER=$2; shift 2 ;;
        -h|--help)
            sed -n '2,3s/^# //p' "$0"
            exit 0
            ;;
        *)
            echo "build.sh: unknown argument: $1" >&2
            exit 2
            ;;
    esac
done

mkdir -p "$(dirname "$OUT")"

TMP_DB=
if [ -z "$DB" ]; then
    TMP_DB=$(mktemp -d "${TMPDIR:-/tmp}/bdc-grammar-db.XXXXXX")
    DB=$TMP_DB
    trap 'rm -rf "$TMP_DB"' EXIT INT TERM
fi

cd "$ROOT"
if [ -n "$HEADER" ]; then
    BDC_CPU="$BDC_CPU" "$BDC_BIN" --db "$DB" build --cdylib --release --emit-header "$HEADER" grammar -o "$OUT"
else
    BDC_CPU="$BDC_CPU" "$BDC_BIN" --db "$DB" build --cdylib --release grammar -o "$OUT"
fi
