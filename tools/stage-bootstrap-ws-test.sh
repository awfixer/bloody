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

# Post-1b shape: package.bd manifests, .bd sources, `bloody` realm names, entry
# `bloody.drive.main`, `bloody_core` cross-package names, `BDC_*` env names, and
# the two identifier shapes the Phase 1b mechanical rename produced (a pre-1b
# `*_blood` def whose dotted uses were renamed, and a pre-1b `bloody` identifier
# renamed together with its uses).
make_post1b_fixture() {
    root=$1
    mkdir -p "$root/std" "$root/compiler/drive" "$root/compiler/derive" "$root/compiler/eval" \
        "$root/pkg/core" "$root/pkg/binfmt" "$root/pkg/diff" "$root/pkg/verify"
    cat > "$root/package.bd" <<'EOF'
Package {
    name: "bloody"
    entry: "bloody.drive.main"
}
EOF
    cat > "$root/std/package.bd" <<'EOF'
Package {
    name: "std"
    trust: .Std
    batches: [Batch { name: "std", include: ["std/*.bd"], exclude: ["std/*_tests.bd"] }]
}
EOF
    cat > "$root/compiler/package.bd" <<'EOF'
Package {
    name: "bloody"
    trust: .Compiler
    deps: [Dep { name: "bloody_core" }]
    batches: [Batch { name: "drive", include: ["compiler/drive/*.bd"] }]
}
EOF
    for pkg in binfmt diff verify; do
        printf 'Package {\n    name: "%s"\n    src: "."\n    caps: []\n}\n' "$pkg" \
            > "$root/pkg/$pkg/package.bd"
    done
    printf 'Package {\n    name: "bloody_core"\n    src: "."\n    caps: []\n}\n' \
        > "$root/pkg/core/package.bd"
    cat > "$root/std/lib.bd" <<'EOF'
namespace std;
// env `BDC_RT_GUARD=1` and the `.bdc` store dir are not realm names
pub fn three() -> u64 { 3 }
namespace std.rt;
pub fn monotonic_ns() -> u64 { 0 }
pub fn runtime_hooks() -> str { "__bloody_rt_thread_init bloody_rt_run_job @bloody$$" }
pub fn diag() -> str { "bloody lockdep: static" }
EOF
    cat > "$root/compiler/drive/main.bd" <<'EOF'
namespace bloody.drive;
priv fn vl_len(b: buf<u8>) -> u64 = @intrinsic("buf_len")
pub fn main() -> () {
    let ws_blood = "ws.bd"
    let _c = ws_bloody.clone()
    let w_norm_bloody = "n"
    let _n = w_norm_bloody
    let _t = std.rt.monotonic_ns()
    let _b = bloody_core.DEF_ID_BYTES
    let _sym = "@bloody$$demo.f$00"
    let _msg = "bloody trap: static"
    let _q = "printf 'ok'"
    let _src = "source_filename = \"bloody\""
}
EOF
    printf 'pub const L: str = "bloody.LocalId"\n' > "$root/compiler/derive/map_ids.bd"
    printf 'pub const MA: str = "bloody.eval.MaCatalog"\n' > "$root/compiler/eval/meta_adapt.bd"
    printf 'namespace bloody_core;\npub const DEF_ID_BYTES: u64 = 8\npub fn ident(x: u64) -> u64 { x }\n' \
        > "$root/pkg/core/lib.bd"
    printf 'namespace binfmt;\npub fn one() -> u64 { 1 }\n' > "$root/pkg/binfmt/lib.bd"
    printf 'namespace diff;\npub fn two() -> u64 { 2 }\n' > "$root/pkg/diff/lib.bd"
    printf 'namespace verify;\npub fn four() -> u64 { 4 }\n' > "$root/pkg/verify/lib.bd"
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

# 5b. A .bd source colliding with an existing .blood file fails closed.
make_fixture "$work/coll" bd
printf 'namespace demo\n' > "$work/coll/compiler/lib.blood"
if sh "$script" "$work/ws-coll" "$work/coll" >/dev/null 2>&1; then
    fail "staging accepted .bd source colliding with existing .blood file"
fi
pass ".bd/.blood source collision refused"

# 6. Post-1b tree: realm names translate back to blood for the pinned seed;
#    cross-package, env, and state names stay; def/use identifier pairs stay
#    consistent; the workspace member list keeps the renamed layout.
make_post1b_fixture "$work/p1b"
sh "$script" "$work/ws-p1b" "$work/p1b" || fail "post-1b staging failed"
[ -f "$work/ws-p1b/compiler/drive/main.blood" ] || fail "post-1b source not renamed to .blood"
[ ! -e "$work/ws-p1b/compiler/drive/main.bd" ] || fail "post-1b .bd source leaked"
grep -q 'entry: "blood\.drive\.main"' "$work/ws-p1b/package.blood" ||
    fail "workspace entry not translated to blood.drive.main"
grep -q 'name: "blood"' "$work/ws-p1b/package.blood" ||
    fail "root package name not translated to blood"
grep -q 'name: "blood"' "$work/ws-p1b/compiler/package.blood" ||
    fail "compiler package name not translated to blood"
grep -q 'Dep { name: "bloody_core" }' "$work/ws-p1b/compiler/package.blood" ||
    fail "bloody_core dependency must stay bloody_core"
grep -q 'name: "bloody_core"' "$work/ws-p1b/pkg/core/package.blood" ||
    fail "bloody_core package name must stay bloody_core"
grep -q '^namespace blood\.drive;' "$work/ws-p1b/compiler/drive/main.blood" ||
    fail "namespace bloody.drive not translated to blood.drive"
grep -q '^namespace std;' "$work/ws-p1b/std/lib.blood" ||
    fail "namespace std must stay std"
grep -q '^namespace bloody_core;' "$work/ws-p1b/pkg/core/lib.blood" ||
    fail "namespace bloody_core must stay bloody_core"
grep -q 'namespace std\.rt;' "$work/ws-p1b/std/lib.blood" ||
    fail "namespace std.rt must stay std.rt"
grep -q 'BDC_RT_GUARD=1' "$work/ws-p1b/std/lib.blood" ||
    fail "BDC_* env name must stay"
grep -q '`\.bdc` store dir' "$work/ws-p1b/std/lib.blood" ||
    fail ".bdc state name must stay"
grep -q '"__blood_rt_thread_init blood_rt_run_job @blood$$"' "$work/ws-p1b/std/lib.blood" ||
    fail "staged std runtime symbols were not translated to the pinned seed's legacy names"
grep -q 'bloody_core\.DEF_ID_BYTES' "$work/ws-p1b/compiler/drive/main.blood" ||
    fail "bloody_core cross-package reference must stay"
grep -Fq '@bloody$$demo.f$00' "$work/ws-p1b/compiler/drive/main.blood" ||
    fail "compiler emitted function-symbol prefix must stay on the new bloody$ spelling"
grep -Fq 'let _msg = "bloody trap: static"' "$work/ws-p1b/compiler/drive/main.blood" ||
    fail "compiler diagnostic string text must stay on the new spelling"
grep -Fq 'let _src = "source_filename = \"bloody\""' "$work/ws-p1b/compiler/drive/main.blood" ||
    fail "compiler source_filename string must stay on the new spelling"
grep -Fq 'let _q = "printf '"'"'ok'"'"'"' "$work/ws-p1b/compiler/drive/main.blood" ||
    fail "single quotes inside staged string literals must stay unchanged"
grep -Fq 'pub fn diag() -> str { "bloody lockdep: static" }' "$work/ws-p1b/std/lib.blood" ||
    fail "std diagnostic string text must stay on the new spelling"
grep -Fq 'pub const L: str = "blood.LocalId"' "$work/ws-p1b/compiler/derive/map_ids.blood" ||
    fail "staged derive path string must name the staged blood.LocalId declaration"
grep -Fq 'pub const MA: str = "blood.eval.MaCatalog"' "$work/ws-p1b/compiler/eval/meta_adapt.blood" ||
    fail "staged declared_use string must name the staged blood.eval declaration"
if grep -q 'ws_bloody' "$work/ws-p1b/compiler/drive/main.blood"; then
    fail "ws_blood def/use pair left inconsistent (ws_bloody survived staging)"
fi
if grep -q 'w_norm_bloody' "$work/ws-p1b/compiler/drive/main.blood"; then
    fail "w_norm_bloody def/use pair left inconsistent"
fi
grep -q 'let ws_blood = "ws\.bd"' "$work/ws-p1b/compiler/drive/main.blood" &&
    grep -q 'ws_blood\.clone()' "$work/ws-p1b/compiler/drive/main.blood" ||
    fail "ws_blood def/use pair not consistent in staged view"
grep -q 'let w_norm_blood = "n"' "$work/ws-p1b/compiler/drive/main.blood" &&
    grep -q 'let _n = w_norm_blood' "$work/ws-p1b/compiler/drive/main.blood" ||
    fail "w_norm_blood def/use pair not consistent in staged view"
grep -q 'Workspace { members: \["std", "compiler", "pkg/\*"\] }' "$work/ws-p1b/workspace.blood" ||
    fail "post-1b workspace member list wrong"
pass "post-1b tree stages to legacy blood realm view"

# 6b. Optional members-file and workspace-declaration arguments stage a trimmed tree.
make_post1b_fixture "$work/trim"
printf 'std\npkg/core\n' > "$work/trim-members.txt"
sh "$script" "$work/ws-trim" "$work/trim" "$work/trim-members.txt" \
    'Workspace { members: ["std", "pkg/core"] }' || fail "trimmed staging failed"
[ -f "$work/ws-trim/std/lib.blood" ] || fail "trimmed std missing"
[ -f "$work/ws-trim/pkg/core/lib.blood" ] || fail "trimmed pkg/core missing"
[ ! -e "$work/ws-trim/compiler" ] || fail "trimmed staging copied unlisted member"
grep -q 'Workspace { members: \["std", "pkg/core"\] }' "$work/ws-trim/workspace.blood" ||
    fail "trimmed workspace declaration differs"
pass "optional members-file and workspace declaration stage trimmed tree"

# 7. Real pinned-seed smoke (opt-in via BLOOD_SEED_BIN): the staged post-1b view
#    typechecks, builds, and runs under the seed with the translated entry.
seed=${BLOOD_SEED_BIN:-}
if [ -n "$seed" ]; then
    [ -x "$seed" ] || fail "BLOOD_SEED_BIN is not executable: $seed"
    (cd "$work/ws-p1b" &&
        "$seed" --db "$work/smoke-db" check blood.drive.main) > "$work/smoke-check.log" 2>&1 ||
        { cat "$work/smoke-check.log" >&2; fail "seed check of staged post-1b view failed"; }
    pass "seed check of staged post-1b view passes"
    if (cd "$work/ws-p1b" &&
        "$seed" --db "$work/smoke-db" build blood.drive.main -o "$work/smoke-bin") \
        > "$work/smoke-build.log" 2>&1; then
        "$work/smoke-bin" || fail "seed-built smoke binary did not exit 0"
        pass "seed build+run of staged post-1b view exits 0"
    else
        if [ -n "${BLOOD_SEED_SMOKE_LINK:-}" ]; then
            cat "$work/smoke-build.log" >&2
            fail "seed build of staged post-1b view failed"
        fi
        pass "seed build skipped (host linker unavailable; set BLOOD_SEED_SMOKE_LINK=1 to require it)"
    fi
fi

printf 'stage-bootstrap-ws-test: PASS\n'
