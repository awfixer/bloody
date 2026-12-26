#!/bin/sh
# tools/stage-tool-ws-test.sh — tests for stage-tool-ws.sh on a fixture tree: the members a tool
# release stages, the workspace declaration, and the legacy .blood view. Never reads the checkout.
set -eu
LC_ALL=C; export LC_ALL

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
work=$(mktemp -d) || exit 2
trap 'rm -rf -- "$work"' EXIT HUP INT TERM

fail() { printf 'stage-tool-ws-test: FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'stage-tool-ws-test: ok: %s\n' "$*"; }

src=$work/src
mkdir -p "$src/std" "$src/pkg/a/sub" "$src/pkg/b" "$src/apps/demo/src" "$src/apps/other"
printf 'Package {\n    name: "root"\n}\n' > "$src/package.bd"
for d in std pkg/a pkg/a/sub pkg/b apps/demo apps/other; do
    printf 'Package {\n    name: "%s"\n    entry: "demo.main"\n}\n' "$(basename -- "$d")" > "$src/$d/package.bd"
done
printf 'fn main() {}\n' > "$src/apps/demo/src/main.bd"
printf 'fn stray() {}\n' > "$src/apps/other/other.bd"

sh "$here/stage-tool-ws.sh" "$work/dst" demo "$src" || fail "staging the demo tool failed"

want='Workspace { members: ["std", "pkg/a", "pkg/a/sub", "pkg/b", "apps/demo"] }'
got=$(cat "$work/dst/workspace.blood")
[ "$got" = "$want" ] || fail "workspace declaration: got '$got', want '$want'"
pass "declares std, every pkg package (nested too) and apps/demo"

for f in package.blood pkg/a/sub/package.blood apps/demo/package.blood apps/demo/src/main.blood; do
    [ -f "$work/dst/$f" ] || fail "missing staged $f"
done
pass "stages the root manifest, the packages and the tool's sources in the legacy names"

[ ! -e "$work/dst/apps/other" ] || fail "apps/other was staged for the demo tool"
pass "leaves other apps out"

[ -z "$(find "$work/dst" -name '*.bd' -print)" ] || fail "a .bd file survived in the legacy view"
pass "leaves no .bd file in the legacy view"

if sh "$here/stage-tool-ws.sh" "$work/bad" 'Bad Name' "$src" 2>/dev/null; then
    fail "accepted an app name with a space"
fi
if sh "$here/stage-tool-ws.sh" "$work/none" nosuch "$src" 2>/dev/null; then
    fail "accepted an app with no package.bd"
fi
pass "refuses a malformed app name and a missing app"
