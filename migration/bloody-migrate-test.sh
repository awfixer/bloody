#!/bin/sh
# migration/bloody-migrate-test.sh — integration test for migration/bloody-migrate.zig.
set -eu
LC_ALL=C; export LC_ALL

here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
tool=$here/bloody-migrate.zig
command -v zig >/dev/null 2>&1 || { echo "bloody-migrate-test: zig is required" >&2; exit 2; }
work=$(mktemp -d) || exit 2
trap 'rm -rf -- "$work"' EXIT HUP INT TERM

fail() { printf 'bloody-migrate-test: FAIL: %s\n' "$*" >&2; exit 1; }
pass() { printf 'bloody-migrate-test: ok: %s\n' "$*"; }

make_repo() {
    cd "$work/repo"
    git init -q
    git config user.email test@example.com
    git config user.name test
    mkdir -p docs editors/zed/languages/blood editors/textmate editors/nvim/ftdetect \
        tools/install .github/release compiler pkg/ui site
    printf 'Package { name: "blood" entry: "blood.drive.main" }\n' > package.blood
    printf '// package.blood\nconst d = ".blood/store";\nDRIVE_CLI_NAME: str = "blood"\n// blood build a.blood\nfoo.blood *.blood\n' > compiler/a.blood
    printf '# Blood style\npackage.blood docs/blood-style.md .blood file Blood\n' > docs/blood-style.md
    printf 'id = "blood"\nname = "Blood"\npath_suffixes = ["blood"]\n[grammars.blood]\nsource.blood\n' \
        > editors/zed/languages/blood/config.toml
    printf '{"name":"blood","displayName":"Blood","scopeName":"source.blood","extensions":[".blood"],"path":"./blood.tmLanguage.json"}\n' \
        > editors/textmate/package.json
    printf '{"name":"Blood","scopeName":"source.blood"}\n' > editors/textmate/blood.tmLanguage.json
    printf 'vim.filetype.add({ extension = { blood = "blood" } })\n' > editors/nvim/ftdetect/blood.lua
    printf '#!/bin/sh\n# old installer blood binary\nblood-dev --version\n' > tools/install/install.sh
    printf 'legacy\n' > README.md
    printf 'bridge package.blood .blood\n' > tools/stage-bootstrap-ws.sh
    printf 'seed blood\n' > .github/release/seed.sh
    git add -A
    git commit -qm base
}

mkdir -p "$work/repo"
make_repo

zig run "$tool" -- audit 1a >/dev/null && fail "audit 1a reported clean before apply" || :
zig run "$tool" -- apply 1a >/dev/null || fail "apply 1a failed"
zig run "$tool" -- audit 1a >/dev/null || fail "audit 1a still reports work after apply"

[ -f package.bd ] || fail "package.bd missing"
[ ! -e package.blood ] || fail "package.blood still present"
[ -f compiler/a.bd ] || fail "compiler/a.bd missing"
[ -f docs/bloody-style.md ] || fail "renamed docs page missing"
[ -f editors/zed/languages/bloody/config.toml ] || fail "zed config path not renamed"
[ -f editors/textmate/bloody.tmLanguage.json ] || fail "textmate grammar path not renamed"
[ -f editors/nvim/ftdetect/bloody.lua ] || fail "nvim ftdetect path not renamed"

grep -q 'DRIVE_CLI_NAME: str = "bdc"' compiler/a.bd || fail "DRIVE_CLI_NAME not renamed"
grep -q 'const d = ".blood/store"' compiler/a.bd || fail "hidden store renamed in 1a"
grep -q 'bdc build a.bd' compiler/a.bd || fail "CLI command/example not renamed"
grep -q '\*\.bd' compiler/a.bd || fail "extension example not renamed"
grep -q 'source.bloody' editors/zed/languages/bloody/config.toml || fail "editor scope not renamed"
grep -q 'path_suffixes = \["bd"\]' editors/zed/languages/bloody/config.toml || fail "zed path suffix not renamed"
grep -q '\[grammars.bloody\]' editors/zed/languages/bloody/config.toml || fail "zed grammar key not renamed"
grep -q '"extensions":\["\.bd"\]' editors/textmate/package.json || fail "textmate extension not renamed"
grep -q './bloody.tmLanguage.json' editors/textmate/package.json || fail "textmate grammar path not updated"
grep -q 'bd = "bloody"' editors/nvim/ftdetect/bloody.lua || fail "nvim extension mapping not updated"

[ "$(cat README.md)" = "legacy" ] || fail "README exception modified"
[ "$(cat tools/stage-bootstrap-ws.sh)" = "bridge package.blood .blood" ] || fail "bridge exception modified"
[ "$(cat .github/release/seed.sh)" = "seed blood" ] || fail "seed exception modified"
grep -q 'old installer blood binary' tools/install/install.sh || fail "installer manual-review exception modified"
pass "1a apply/audit fixture"

# Phase 1b fixture: internal names, state, tools, and site/UI paths.
cd "$work/repo"
git add -A >/dev/null; git commit -qm applied-1a
printf 'namespace blood\nfn f() { blood.drive.main(); __blood_trap(); @blood$$; }\nconst dir = ".blood/store";\nconst db = "BLOOD_DB";\nconst t = "blood-dev";\n' \
    > compiler/internal.bd
printf 'package org.bloodlang.ui; class BloodView {}\n' > pkg/ui/BloodView.java
printf '.blood { color: red }\n' > site/NeoBlood.js
git add -A; git commit -qm add-1b
zig run "$tool" -- apply 1b >/dev/null || fail "apply 1b failed"
zig run "$tool" -- audit 1b >/dev/null || fail "audit 1b still reports work after apply"
grep -q 'namespace bloody' compiler/internal.bd || fail "namespace not renamed"
grep -q 'bloody.drive.main' compiler/internal.bd || fail "entry reference not renamed"
grep -q '__bloody_trap' compiler/internal.bd || fail "runtime symbol not renamed"
grep -q '@bloody\$\$' compiler/internal.bd || fail "codegen symbol not renamed"
grep -q '\.bdc/store' compiler/internal.bd || fail "hidden state dir not renamed"
grep -q 'BDC_DB' compiler/internal.bd || fail "env/constant name not renamed"
grep -q 'bdc-dev' compiler/internal.bd || fail "tool name not renamed"
[ -f pkg/ui/BloodyView.java ] || fail "UI path not renamed"
[ ! -e pkg/ui/BloodView.java ] || fail "old UI path remains"
[ -f site/NeoBloody.js ] || fail "site path not renamed"
[ ! -e site/NeoBlood.js ] || fail "old site path remains"
pass "1b apply/audit fixture"

printf 'bloody-migrate-test: PASS\n'
