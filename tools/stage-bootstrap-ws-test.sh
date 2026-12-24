#!/bin/sh
# tools/stage-bootstrap-ws-test.sh — tests for stage-bootstrap-ws.sh's legacy-name
# view used by the pinned seed during the Blood -> Bloody migration.
set -eu
LC_ALL=C; export LC_ALL

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
script=$here/stage-bootstrap-ws.sh
work=$(mktemp -d) || exit 2
trap 'rm -rf -- "$work"' EXIT HUP INT TERM

fail() { printf 'stage-bootstrap-ws-test: FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'stage-bootstrap-ws-test: ok: %s\n' "$*"; }

members=$(sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' "$here/bootstrap-members.txt")

make_fixture() {
    root=$1 ext=$2
    mkdir -p "$root"
    cat > "$root/package.$ext" <<'EOF'
Package {
    name: "demo"
    entry: "demo.main"
}
EOF
    for member in $members; do
        mkdir -p "$root/$member"
        cat > "$root/$member/package.$ext" <<EOF
Package {
    name: "$(basename "$member")"
    batches: [
        Batch { name: "src", include: ["$member/*.$ext"], exclude: ["$member/*_tests.$ext"] }
    ]
}
EOF
        printf 'namespace demo\n// keep .bdc and .bd-suffix untouched; file is src.%s\n' "$ext" \
            > "$root/$member/lib.$ext"
    done
}

# 1. Pre-rename tree: identity copy, no translation.
make_fixture "$work/old" blood
sh "$script" "$work/ws-old" "$work/old" || fail "old-name staging failed"
[ -f "$work/ws-old/package.blood" ] || fail "old root manifest missing"
[ -f "$work/ws-old/compiler/lib.blood" ] || fail "old source missing"
grep -q 'include: \["compiler/\*\.blood"\]' "$work/ws-old/compiler/package.blood" ||
    fail "old manifest changed unexpectedly"
[ -f "$work/ws-old/workspace.blood" ] || fail "old workspace manifest missing"
pass "pre-rename tree stages unchanged"

# 2. Post-rename tree: staged as legacy .blood view for the pinned seed.
make_fixture "$work/new" bd
sh "$script" "$work/ws-new" "$work/new" || fail "renamed-tree staging failed"
[ -f "$work/ws-new/package.blood" ] || fail "translated root manifest missing"
[ -f "$work/ws-new/compiler/package.blood" ] || fail "translated member manifest missing"
[ -f "$work/ws-new/compiler/lib.blood" ] || fail "translated member source missing"
[ ! -e "$work/ws-new/package.bd" ] || fail "package.bd leaked into staged view"
if find "$work/ws-new" -name '*.bd' -print | grep -q .; then
    fail ".bd files leaked into staged view"
fi
grep -q 'include: \["compiler/\*\.blood"\]' "$work/ws-new/compiler/package.blood" ||
    fail "manifest include path not translated to .blood"
grep -q 'keep \.bdc and \.bd-suffix untouched' "$work/ws-new/compiler/lib.blood" ||
    fail "source content was modified by staging"
[ "$(cat "$work/ws-new/compiler/lib.blood")" = "$(cat "$work/new/compiler/lib.bd")" ] ||
    fail "staged source differs from source tree"
grep -q 'Workspace { members: \["std", "compiler", "pkg/\*"\] }' "$work/ws-new/workspace.blood" ||
    fail "staged workspace manifest differs"
pass "renamed tree translates to legacy staged view"

# 3. Manifest path literals with other delimiters (backtick, paren, line end) translate.
printf 'Package { name: "edge" }\n' > "$work/new/compiler/edge.bd"
# Replace the compiler manifest temporarily with delimiter-heavy content.
cp "$work/new/compiler/package.bd" "$work/compiler-manifest.bak"
printf 'Package {\n  name: "compiler"\n  batches: [Batch { name: "src", include: ["compiler/*.bd"] }]\n}\n// `foo.bd`, docs .bd)\n' \
    > "$work/new/compiler/package.bd"
sh "$script" "$work/ws-new2" "$work/new" || fail "delimiter staging failed"
grep -q '`foo\.blood`, docs \.blood)' "$work/ws-new2/compiler/package.blood" ||
    fail "manifest delimiter translation failed"
cp "$work/compiler-manifest.bak" "$work/new/compiler/package.bd"
pass "manifest path delimiters translate"

# 4. Ambiguous root manifests fail closed instead of picking one.
cp "$work/new/package.bd" "$work/new/package.blood"
if sh "$script" "$work/ws-ambiguous" "$work/new" >/dev/null 2>&1; then
    fail "staging accepted both package.blood and package.bd"
fi
rm -f "$work/new/package.blood"
pass "ambiguous root manifests refused"

# 5. Missing member manifest of the source family fails closed.
rm -f "$work/new/std/package.bd"
if sh "$script" "$work/ws-missing" "$work/new" >/dev/null 2>&1; then
    fail "staging accepted missing member package.bd"
fi
pass "missing member manifest refused"

printf 'stage-bootstrap-ws-test: PASS\n'
