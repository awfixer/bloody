#!/bin/sh
# Build and run the standalone bsqlite DST-2/DST-3 deterministic simulation suite.
# Usage:
#   tools/bsqlite-trust/run_dst.sh [--suite dst2|dst3|all] [--epochs N] [--steps N] [--seed U64] [--dump-dir DIR] [--dump-every N] [--max-failures N] [--only-epoch N] [--selftest-drop-sync] [--replay-check]
#
# Environment:
#   BDC_BIN compiler binary (default: bdc on PATH)
#   BDC_CPU  Optional target CPU override forwarded to bdc (e.g. x86-64-v3)
#   OUT     Optional path to keep the built release binary
set -eu
unset CDPATH

CALL_DIR=$(pwd)
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(cd -- "$SCRIPT_DIR/../.." && pwd)

usage() {
    awk 'NR == 1 { next } !/^#/ { exit } { sub(/^# ?/, ""); print }' "$0"
}

resolve_path() {
    p=$1
    case "$p" in
        */*) ;;
        *) p="./$p" ;;
    esac
    case "$p" in
        /*) printf '%s\n' "$p" ;;
        *) printf '%s/%s\n' "${CALL_DIR%/}" "${p#./}" ;;
    esac
}

DUMP_DIR=""
SELFTEST=0
prev=""
for arg in "$@"; do
    if [ -n "$prev" ]; then
        if [ "$prev" = "--dump-dir" ]; then
            DUMP_DIR=$arg
        fi
        prev=""
        continue
    fi
    case "$arg" in
        -h|--help)
            usage
            exit 0
            ;;
        --selftest-drop-sync)
            SELFTEST=1
            ;;
        --dump-dir)
            prev="--dump-dir"
            ;;
        --dump-dir=*)
            DUMP_DIR=${arg#--dump-dir=}
            ;;
        --suite|--epochs|--steps|--seed|--dump-every|--max-failures|--only-epoch)
            prev="$arg"
            ;;
    esac
done
if [ -n "$DUMP_DIR" ]; then
    DUMP_DIR=$(resolve_path "$DUMP_DIR")
fi

if [ -z "${BDC_BIN:-}" ]; then
    if command -v bdc >/dev/null 2>&1; then
        BDC_BIN=bdc
    else
        echo "run_dst.sh: set BDC_BIN or put bdc on PATH" >&2
        exit 1
    fi
fi
case "$BDC_BIN" in
    /*) ;;
    */*) BDC_BIN="${CALL_DIR%/}/${BDC_BIN#./}" ;;
esac
if ! command -v "$BDC_BIN" >/dev/null 2>&1; then
    echo "run_dst.sh: BLOOD compiler not found or not executable: $BDC_BIN" >&2
    exit 1
fi

TMP=$(mktemp -d "${TMPDIR:-/tmp}/bsqlite-dst.XXXXXX")
TMP=$(resolve_path "$TMP")
cleanup() {
    chmod -R u+w "$TMP" 2>/dev/null || true
    rm -rf "$TMP"
}
trap cleanup EXIT
trap 'trap - EXIT; cleanup; exit 129' HUP
trap 'trap - EXIT; cleanup; exit 130' INT
trap 'trap - EXIT; cleanup; exit 143' TERM

DB="$TMP/db"
WS="$TMP/ws"
mkdir -p "$DB" "$WS/pkg" "$WS/tools/bsqlite-trust"

cp -R "$ROOT/std" "$WS/std"
cp -R "$ROOT/pkg/verify" "$WS/pkg/verify"
cp -R "$ROOT/pkg/bsqlite" "$WS/pkg/bsqlite"
cp -R "$SCRIPT_DIR/dst_pkg" "$WS/tools/bsqlite-trust/dst_pkg"

if [ -d "$ROOT/pkg/diff" ]; then
    cp -R "$ROOT/pkg/diff" "$WS/pkg/diff"
    MEMBERS='"std", "pkg/diff", "pkg/verify", "pkg/bsqlite", "tools/bsqlite-trust/dst_pkg"'
else
    MEMBERS='"std", "pkg/verify", "pkg/bsqlite", "tools/bsqlite-trust/dst_pkg"'
fi
printf 'Workspace { members: [%s] }\n' "$MEMBERS" >"$WS/workspace.bd"

if [ -n "${OUT:-}" ]; then
    BIN=$(resolve_path "$OUT")
    mkdir -p "$(dirname -- "$BIN")"
else
    BIN="$TMP/bsqlite_dst"
fi

if [ -n "${BDC_CPU:-}" ]; then
    export BDC_CPU
fi

cd -- "$WS"
"$BDC_BIN" --db "$DB" build --release bsqlite_dst.main -o "$BIN"

# Remove stale dump subdirectories from earlier runs before invoking the binary.
if [ "$SELFTEST" -eq 0 ] && [ -n "$DUMP_DIR" ] && [ -d "$DUMP_DIR" ]; then
    for old_sub in "$DUMP_DIR"/*; do
        [ -d "$old_sub" ] || continue
        case "$(basename -- "$old_sub")" in
            e*_c*|dst3_e*_c*|fail|fail_e*)
                chmod -R u+w "$old_sub" 2>/dev/null || true
                rm -rf "$old_sub"
                ;;
        esac
    done
fi

cd -- "$CALL_DIR"
bin_rc=0
"$BIN" "$@" || bin_rc=$?

if [ "$SELFTEST" -eq 0 ] && [ -n "$DUMP_DIR" ] && [ -d "$DUMP_DIR" ]; then
    if command -v sqlite3 >/dev/null 2>&1; then
        checked=0
        failed=0
        for case_dir in "$DUMP_DIR"/*; do
            [ -d "$case_dir" ] || continue
            case_name=$(basename -- "$case_dir")
            case "$case_name" in
                e*_c*|dst3_e*_c*|fail|fail_e*) ;;
                *) continue ;;
            esac
            if [ ! -f "$case_dir/db" ]; then
                if [ -f "$case_dir/db-wal" ] || [ -f "$case_dir/db-journal" ] || [ -f "$case_dir/db-shm" ]; then
                    echo "run_dst.sh: sqlite3 FAILED on $case_name: missing db with orphaned sidecar(s)" >&2
                    failed=$((failed + 1))
                fi
                continue
            fi
            chk_dir="$TMP/chk-$checked"
            mkdir -p "$chk_dir"
            for f in db db-wal db-journal db-shm; do
                if [ -f "$case_dir/$f" ]; then
                    cp "$case_dir/$f" "$chk_dir/$f"
                    chmod u+w "$chk_dir/$f" 2>/dev/null || true
                fi
            done
            s_rc=0
            out=$(sqlite3 -init /dev/null -batch -noheader -list "$chk_dir/db" "PRAGMA integrity_check;" 2>&1) || s_rc=$?
            checked=$((checked + 1))
            if [ "$s_rc" -ne 0 ] || [ "$out" != "ok" ]; then
                echo "run_dst.sh: sqlite3 integrity_check FAILED on $case_name (rc=$s_rc): $out" >&2
                failed=$((failed + 1))
            fi
            rm -rf "$chk_dir"
        done
        echo "run_dst.sh: sqlite3 checked=$checked failed=$failed"
        if [ "$failed" -ne 0 ]; then
            exit 1
        fi
    else
        echo "run_dst.sh: sqlite3 not found; skipping dump integrity verification" >&2
    fi
fi
exit "$bin_rc"
