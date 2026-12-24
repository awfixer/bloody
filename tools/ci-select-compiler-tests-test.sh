#!/bin/sh
# tools/ci-select-compiler-tests-test.sh - deterministic unit tests for tools/ci-select-compiler-tests.sh.
#
#   sh tools/ci-select-compiler-tests-test.sh
#
# Uses temporary local git repositories to verify exact sibling selection, package-root
# `<dir>/<basename>_{tests,test,spec}.bd` and `<dir>/tests.bd` selection, direct test
# edits, `covered()` exclusions, deleted sources, deduplication/sorting, full-package prefix
# expansion, nested directories (without picking the parent's own package-root suite),
# invalid-path rejection, the
# `tools/ci-host-test-inputs.tsv` host-input manifest (globs, `--os`, manifest edits,
# deletions/renames, validation), undeclared `drive_copy_std`/`copy_std_sources` caller detection,
# and live validation that every selector source pattern and `pick` target is tracked.
set -eu
LC_ALL=C
export LC_ALL
# Isolate fixture git repos from caller config, hooks, and repo-location overrides.
GIT_CONFIG_NOSYSTEM=1; export GIT_CONFIG_NOSYSTEM
GIT_CONFIG_GLOBAL=/dev/null; export GIT_CONFIG_GLOBAL
unset CDPATH GIT_CONFIG GIT_CONFIG_SYSTEM GIT_CONFIG_PARAMETERS GIT_CONFIG_COUNT \
  GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_SHALLOW_FILE \
  GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES GIT_TEMPLATE_DIR

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
script=$repo/tools/ci-select-compiler-tests.sh
test_sh=${CI_SELECT_SH:-sh}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/ci-select-compiler-tests-test.XXXXXX")
cleanup() {
  rm -rf "$tmp" || :
}
trap cleanup EXIT
trap 'cleanup; trap - HUP EXIT; kill -HUP $$' HUP
trap 'cleanup; trap - INT EXIT; kill -INT $$' INT
trap 'cleanup; trap - TERM EXIT; kill -TERM $$' TERM

pass=0
fail=0
out=$tmp/out
err=$tmp/err
want=$tmp/want

init_repo() {
  d=$tmp/$1
  rm -rf "$d"
  mkdir -p "$d"
  git -C "$d" init --quiet --template= -b main
  git -C "$d" config user.name "Test User"
  git -C "$d" config user.email "test@example.com"
  git -C "$d" config commit.gpgsign false
  git -C "$d" config core.autocrlf false
}

put_file() {
  d=$tmp/$1
  p=$2
  body=$3
  mkdir -p "$d/$(dirname -- "$p")"
  printf '%s\n' "$body" > "$d/$p"
}

commit_all() {
  d=$tmp/$1
  msg=$2
  git -C "$d" add -A
  git -C "$d" commit --quiet --no-gpg-sign -m "$msg"
}

check_select() {
  d=$tmp/$1
  label=$2
  base=$3
  head=$4
  want_rc=$5
  cat > "$want"
  rc=0
  (CDPATH='' cd -- "$d" && "$test_sh" "$script" "$base" "$head") > "$out" 2> "$err" || rc=$?
  if [ "$rc" -ne "$want_rc" ]; then
    fail=$((fail + 1))
    printf 'FAIL %s: exit %s, want %s\n' "$label" "$rc" "$want_rc" >&2
    printf '  stdout:\n' >&2
    sed 's/^/    /' "$out" >&2
    printf '  stderr:\n' >&2
    sed 's/^/    /' "$err" >&2
    return 0
  fi
  if ! diff -u "$want" "$out" > "$tmp/diff"; then
    fail=$((fail + 1))
    printf 'FAIL %s: stdout mismatch\n' "$label" >&2
    sed 's/^/    /' "$tmp/diff" >&2
    return 0
  fi
  pass=$((pass + 1))
  printf 'ok   %s\n' "$label"
}

# 1. Exact sibling only (no package-root test present).
init_repo r1
put_file r1 compiler/forge/trust.bd "fn a() -> u32 { 1 }"
put_file r1 compiler/forge/trust_tests.bd 'test "t" {}'
commit_all r1 base
put_file r1 compiler/forge/trust.bd "fn a() -> u32 { 2 }"
commit_all r1 edit
check_select r1 "exact sibling when package-root absent" HEAD~1 HEAD 0 <<'EOF'
compiler/forge/trust_tests.bd
EOF

# 2. Package-root fallback when exact sibling is absent.
init_repo r2
put_file r2 compiler/forge/trust.bd "fn a() -> u32 { 1 }"
put_file r2 compiler/forge/forge_tests.bd 'test "t" {}'
commit_all r2 base
put_file r2 compiler/forge/trust.bd "fn a() -> u32 { 2 }"
commit_all r2 edit
check_select r2 "package-root fallback when sibling absent" HEAD~1 HEAD 0 <<'EOF'
compiler/forge/forge_tests.bd
EOF

# 3. Both exact sibling and package-root present: both picked, deduplicated, sorted.
init_repo r3
put_file r3 compiler/forge/trust.bd "fn a() -> u32 { 1 }"
put_file r3 compiler/forge/forge.bd "fn b() -> u32 { 1 }"
put_file r3 compiler/forge/trust_tests.bd 'test "t" {}'
put_file r3 compiler/forge/forge_tests.bd 'test "f" {}'
commit_all r3 base
put_file r3 compiler/forge/trust.bd "fn a() -> u32 { 2 }"
put_file r3 compiler/forge/forge.bd "fn b() -> u32 { 2 }"
commit_all r3 edit
check_select r3 "sibling and package-root both picked, deduplicated, sorted" HEAD~1 HEAD 0 <<'EOF'
compiler/forge/forge_tests.bd
compiler/forge/trust_tests.bd
EOF

# 4. Package-root _test, _spec, and dir/tests.bd; library test.bd/spec.bd ignored.
init_repo r4
put_file r4 compiler/resolve/call.bd "fn c() -> u32 { 1 }"
put_file r4 compiler/resolve/resolve_test.bd 'test "rt" {}'
put_file r4 compiler/resolve/resolve_spec.bd 'test "rs" {}'
put_file r4 compiler/syntax/ast.bd "fn s() -> u32 { 1 }"
put_file r4 compiler/syntax/tests.bd 'test "st" {}'
put_file r4 compiler/syntax/test.bd "fn helper() {}"
put_file r4 std/cli/plan.bd "fn p() -> u32 { 1 }"
put_file r4 std/cli/spec.bd "fn spec_lib() {}"
put_file r4 pkg/ui/view.bd "fn v() -> u32 { 1 }"
put_file r4 pkg/ui/test.bd "fn tape_lib() {}"
commit_all r4 base
put_file r4 compiler/resolve/call.bd "fn c() -> u32 { 2 }"
put_file r4 compiler/syntax/ast.bd "fn s() -> u32 { 2 }"
put_file r4 std/cli/plan.bd "fn p() -> u32 { 2 }"
put_file r4 pkg/ui/view.bd "fn v() -> u32 { 2 }"
commit_all r4 edit
check_select r4 "package-root _test, _spec, and tests.bd; non-test test.bd/spec.bd excluded" HEAD~1 HEAD 0 <<'EOF'
compiler/resolve/resolve_spec.bd
compiler/resolve/resolve_test.bd
compiler/syntax/tests.bd
EOF

# 5. Direct test edit (including covered() test) is picked once via pick_direct.
init_repo r5
put_file r5 compiler/forge/forge_tests.bd 'test "f" { assert true }'
put_file r5 compiler/asm/asm_tests.bd 'test "a" { assert true }'
commit_all r5 base
put_file r5 compiler/forge/forge_tests.bd 'test "f" { assert 1 == 1 }'
put_file r5 compiler/asm/asm_tests.bd 'test "a" { assert 1 == 1 }'
commit_all r5 edit
check_select r5 "direct test edit emitted once even when covered" HEAD~1 HEAD 0 <<'EOF'
compiler/asm/asm_tests.bd
compiler/forge/forge_tests.bd
EOF

# 6. covered() exclusion respected for inferred package-root test and dir/tests.bd.
init_repo r6
put_file r6 compiler/asm/x64.bd "fn x() -> u32 { 1 }"
put_file r6 compiler/asm/asm_tests.bd 'test "a" {}'
put_file r6 compiler/query/plan.bd "fn q() -> u32 { 1 }"
put_file r6 compiler/query/tests.bd 'test "q" {}'
commit_all r6 base
put_file r6 compiler/asm/x64.bd "fn x() -> u32 { 2 }"
put_file r6 compiler/query/plan.bd "fn q() -> u32 { 2 }"
commit_all r6 edit
check_select r6 "covered() excludes inferred package-root tests" HEAD~1 HEAD 0 <<'EOF'
EOF

# 7. Deleted source file still picks surviving sibling and package-root test; deleted test omitted.
init_repo r7
put_file r7 compiler/forge/trust.bd "fn a() -> u32 { 1 }"
put_file r7 compiler/forge/trust_tests.bd 'test "t" {}'
put_file r7 compiler/forge/forge_tests.bd 'test "f" {}'
put_file r7 compiler/forge/gone_tests.bd 'test "g" {}'
commit_all r7 base
rm "$tmp/r7/compiler/forge/trust.bd" "$tmp/r7/compiler/forge/gone_tests.bd"
commit_all r7 delete
check_select r7 "deleted source picks surviving sibling and package-root; deleted test omitted" HEAD~1 HEAD 0 <<'EOF'
compiler/forge/forge_tests.bd
compiler/forge/trust_tests.bd
EOF

# 8. Full-package expansion prefix still expands all package tests cleanly.
init_repo r8
put_file r8 std/crypto/sha256.bd "fn h() -> u32 { 1 }"
put_file r8 std/crypto/crypto_tests.bd 'test "c" {}'
put_file r8 std/crypto/sha256_tests.bd 'test "s" {}'
put_file r8 std/crypto/tests.bd 'test "t" {}'
commit_all r8 base
put_file r8 std/crypto/sha256.bd "fn h() -> u32 { 2 }"
commit_all r8 edit
check_select r8 "full-package expansion prefix emits all tests deduplicated" HEAD~1 HEAD 0 <<'EOF'
std/crypto/crypto_tests.bd
std/crypto/sha256_tests.bd
std/crypto/tests.bd
EOF

# 9. Nested directory picks its own package-root suite, not its parent's package-root suite.
init_repo r9
put_file r9 compiler/drive/drive_tests.bd 'test "d" {}'
put_file r9 compiler/drive/timings/extra.bd "fn e() -> u32 { 1 }"
put_file r9 compiler/drive/timings/timings_tests.bd 'test "tm" {}'
put_file r9 compiler/drive/workspace/manifest_parse.bd "fn m() -> u32 { 1 }"
commit_all r9 base
put_file r9 compiler/drive/timings/extra.bd "fn e() -> u32 { 2 }"
put_file r9 compiler/drive/workspace/manifest_parse.bd "fn m() -> u32 { 2 }"
commit_all r9 edit
check_select r9 "nested dir picks own package-root only, not parent package-root suite" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/timings/timings_tests.bd
EOF

# 10. Unsupported character in .blood path exits 2.
init_repo r10
put_file r10 compiler/forge/trust.bd "fn a() -> u32 { 1 }"
commit_all r10 base
put_file r10 "compiler/forge/bad name.bd" "fn b() -> u32 { 1 }"
commit_all r10 bad
check_select r10 "unsupported character in path exits 2" HEAD~1 HEAD 2 <<'EOF'
EOF
if ! grep -q 'unsupported characters' "$err"; then
  fail=$((fail + 1))
  printf 'FAIL unsupported character stderr: missing expected message\n' >&2
  sed 's/^/    /' "$err" >&2
else
  pass=$((pass + 1))
  printf 'ok   unsupported character stderr mentions refusal\n'
fi

check_select_os() {
  d=$tmp/$1
  label=$2
  os=$3
  base=$4
  head=$5
  want_rc=$6
  cat > "$want"
  rc=0
  (CDPATH='' cd -- "$d" && "$test_sh" "$script" --os "$os" "$base" "$head") > "$out" 2> "$err" || rc=$?
  if [ "$rc" -ne "$want_rc" ]; then
    fail=$((fail + 1))
    printf 'FAIL %s: exit %s, want %s\n' "$label" "$rc" "$want_rc" >&2
    printf '  stdout:\n' >&2
    sed 's/^/    /' "$out" >&2
    printf '  stderr:\n' >&2
    sed 's/^/    /' "$err" >&2
    return 0
  fi
  if ! diff -u "$want" "$out" > "$tmp/diff"; then
    fail=$((fail + 1))
    printf 'FAIL %s: stdout mismatch\n' "$label" >&2
    sed 's/^/    /' "$tmp/diff" >&2
    return 0
  fi
  pass=$((pass + 1))
  printf 'ok   %s\n' "$label"
}

check_err_contains() {
  label=$1
  needle=$2
  if ! grep -qF -e "$needle" "$err"; then
    fail=$((fail + 1))
    printf 'FAIL %s: stderr missing %s\n' "$label" "$needle" >&2
    sed 's/^/    /' "$err" >&2
  else
    pass=$((pass + 1))
    printf 'ok   %s\n' "$label"
  fi
}

seed_host_repo() {
  r=$1
  init_repo "$r"
  put_file "$r" tools/ci-host-test-inputs.tsv "$(printf '# header comment\n# test\trequired_os\tinput_roots\n\ncompiler/drive/build_tests.bd\tlinux\tstd/**\ncompiler/drive/chan_unwind_tests.bd\tlinux\tstd/**\ncompiler/drive/stack_env_closure_tests.bd\tlinux\tstd/**')"
  put_file "$r" compiler/drive/build_tests.bd 'priv fn drive_copy_std(dir: str) {}
test "b" { drive_copy_std("d")? }'
  put_file "$r" compiler/drive/chan_unwind_tests.bd 'test "c" { drive_copy_std("d")? }'
  put_file "$r" compiler/drive/stack_env_closure_tests.bd 'test "s" { drive_copy_std("d")? }'
  put_file "$r" std/sync/channel.bd 'fn ch() -> u32 { 1 }'
  put_file "$r" std/sync/channel_tests.bd 'test "ch" {}'
  put_file "$r" stdlib/other.bd 'fn other() -> u32 { 1 }'
  put_file "$r" compiler/syntax/ast.bd 'fn ast() -> u32 { 1 }'
  put_file "$r" docs/guide.md 'hello'
  commit_all "$r" base
}

# 11. #3968 regression: editing std/sync/channel.bd selects the declared drive_copy_std host tests.
seed_host_repo r11
put_file r11 std/sync/channel.bd 'fn ch() -> u32 { 2 }'
commit_all r11 edit-channel
check_select r11 "host manifest: std/sync/channel.bd selects chan_unwind_tests and siblings (default any)" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/build_tests.bd
compiler/drive/chan_unwind_tests.bd
compiler/drive/stack_env_closure_tests.bd
std/sync/channel_tests.bd
EOF
check_select_os r11 "host manifest: --os linux selects linux host tests" linux HEAD~1 HEAD 0 <<'EOF'
compiler/drive/build_tests.bd
compiler/drive/chan_unwind_tests.bd
compiler/drive/stack_env_closure_tests.bd
std/sync/channel_tests.bd
EOF
check_select_os r11 "host manifest: --os macos filters out linux host tests" macos HEAD~1 HEAD 0 <<'EOF'
std/sync/channel_tests.bd
EOF
check_select_os r11 "host manifest: --os any matches linux host tests" any HEAD~1 HEAD 0 <<'EOF'
compiler/drive/build_tests.bd
compiler/drive/chan_unwind_tests.bd
compiler/drive/stack_env_closure_tests.bd
std/sync/channel_tests.bd
EOF
check_select_os r11 "host manifest: invalid --os exits 2" plan9 HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: invalid --os stderr mentions invalid" "invalid --os"

# 12. Unrelated edits do not select host tests; non-.blood edits inside std/** do.
seed_host_repo r12
put_file r12 docs/guide.md 'updated'
commit_all r12 docs-only
check_select r12 "host manifest: docs-only edit selects nothing" HEAD~1 HEAD 0 <<'EOF'
EOF
put_file r12 stdlib/other.bd 'fn other() -> u32 { 2 }'
commit_all r12 stdlib-prefix
check_select r12 "host manifest: stdlib/ does not match std/**" HEAD~1 HEAD 0 <<'EOF'
EOF
put_file r12 compiler/syntax/ast.bd 'fn ast() -> u32 { 2 }'
commit_all r12 unrelated-compiler
check_select r12 "host manifest: unrelated compiler edit skips host tests" HEAD~1 HEAD 0 <<'EOF'
EOF
put_file r12 std/sync/helper.c 'int x = 1;'
commit_all r12 non-blood-in-std
check_select r12 "host manifest: non-.blood edit under std/** selects host tests" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/build_tests.bd
compiler/drive/chan_unwind_tests.bd
compiler/drive/stack_env_closure_tests.bd
EOF

# 13. Glob forms (exact, single-segment *, mid-path **, comma-separated) and required_os=any.
init_repo r13
put_file r13 tools/ci-host-test-inputs.tsv "$(printf 'compiler/drive/exact_tests.bd\tany\tpkg/core/abi.h,std/sync/*.bd\ncompiler/drive/deep_tests.bd\tmacos\tstd/**/*.h')"
put_file r13 compiler/drive/exact_tests.bd 'test "e" {}'
put_file r13 compiler/drive/deep_tests.bd 'test "d" {}'
put_file r13 pkg/core/abi.h 'int a;'
put_file r13 std/sync/sub/nested.bd 'fn n() {}'
put_file r13 std/sync/top.bd 'fn t() {}'
put_file r13 std/top.h 'int h;'
put_file r13 std/a/b/deep.h 'int dh;'
commit_all r13 base
put_file r13 std/sync/sub/nested.bd 'fn n() { 1 }'
commit_all r13 nested-star
check_select r13 "host manifest: single-segment * does not cross slash" HEAD~1 HEAD 0 <<'EOF'
EOF
put_file r13 std/sync/top.bd 'fn t() { 1 }'
commit_all r13 top-star
check_select_os r13 "host manifest: single-segment * matches and required_os=any passes --os windows" windows HEAD~1 HEAD 0 <<'EOF'
compiler/drive/exact_tests.bd
EOF
put_file r13 pkg/core/abi.h 'int a = 2;'
commit_all r13 exact-outside-roots
check_select r13 "host manifest: comma-separated exact root outside scoped roots matches" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/exact_tests.bd
EOF
put_file r13 std/top.h 'int h = 2;'
commit_all r13 deep-zero-segs
check_select_os r13 "host manifest: std/**/*.h matches zero intermediate segments on macos" macos HEAD~1 HEAD 0 <<'EOF'
compiler/drive/deep_tests.bd
EOF
put_file r13 std/a/b/deep.h 'int dh = 2;'
commit_all r13 deep-many-segs
check_select_os r13 "host manifest: std/**/*.h matches nested path, filtered out on linux" linux HEAD~1 HEAD 0 <<'EOF'
EOF

# 14. Direct edit of a listed host test selects only that test once.
seed_host_repo r14
put_file r14 compiler/drive/chan_unwind_tests.bd 'test "c" { let x = 1; drive_copy_std("d")? }'
commit_all r14 edit-listed-test
check_select r14 "host manifest: direct edit of listed test picks only that test" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/chan_unwind_tests.bd
EOF

# 15. Modifying tools/ci-host-test-inputs.tsv selects all OS-matching listed tests (respecting covered()).
seed_host_repo r15
put_file r15 compiler/drive/extra_tests.bd 'test "ex" {}'
put_file r15 compiler/asm/covered_host_tests.bd 'test "cov" {}'
commit_all r15 add-test-files
put_file r15 tools/ci-host-test-inputs.tsv "$(printf 'compiler/asm/covered_host_tests.bd\tlinux\tstd/**\ncompiler/drive/build_tests.bd\tlinux\tstd/**\ncompiler/drive/chan_unwind_tests.bd\tlinux\tstd/**\ncompiler/drive/extra_tests.bd\tany\tstd/**\ncompiler/drive/stack_env_closure_tests.bd\tlinux\tstd/**')"
commit_all r15 edit-manifest-only
check_select_os r15 "host manifest: editing manifest selects all OS-matching non-covered tests (linux)" linux HEAD~1 HEAD 0 <<'EOF'
compiler/drive/build_tests.bd
compiler/drive/chan_unwind_tests.bd
compiler/drive/extra_tests.bd
compiler/drive/stack_env_closure_tests.bd
EOF
check_select_os r15 "host manifest: editing manifest respects --os macos and skips covered()" macos HEAD~1 HEAD 0 <<'EOF'
compiler/drive/extra_tests.bd
EOF

# 16. Deletions and renames handled cleanly.
seed_host_repo r16
put_file r16 std/sync/old.bd 'fn old() {}'
put_file r16 docs/incoming.txt 'in'
commit_all r16 add-extra
rm "$tmp/r16/std/sync/old.bd"
commit_all r16 del-std-file
check_select r16 "host manifest: deleting file under std/** selects host tests" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/build_tests.bd
compiler/drive/chan_unwind_tests.bd
compiler/drive/stack_env_closure_tests.bd
EOF
git -C "$tmp/r16" mv std/sync/channel.bd docs/moved_channel.txt
commit_all r16 rename-out-of-std
check_select r16 "host manifest: renaming file out of std/** selects host tests" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/build_tests.bd
compiler/drive/chan_unwind_tests.bd
compiler/drive/stack_env_closure_tests.bd
std/sync/channel_tests.bd
EOF
git -C "$tmp/r16" mv docs/incoming.txt std/sync/incoming.txt
commit_all r16 rename-into-std
check_select r16 "host manifest: renaming file into std/** selects host tests" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/build_tests.bd
compiler/drive/chan_unwind_tests.bd
compiler/drive/stack_env_closure_tests.bd
EOF
rm "$tmp/r16/compiler/drive/stack_env_closure_tests.bd"
put_file r16 std/sync/incoming.txt 'changed'
commit_all r16 del-listed-test
check_select r16 "host manifest: deleted listed test is omitted without failing" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/build_tests.bd
compiler/drive/chan_unwind_tests.bd
EOF
check_err_contains "host manifest: deleted listed test warns on stderr" "stack_env_closure_tests.bd"
git -C "$tmp/r16" mv compiler/drive/chan_unwind_tests.bd compiler/drive/chan_renamed_tests.bd
commit_all r16 rename-listed-test-stale
check_select r16 "host manifest: renaming drive_copy_std test without updating manifest fails" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: stale rename stderr names new path" "compiler/drive/chan_renamed_tests.bd"
put_file r16 tools/ci-host-test-inputs.tsv "$(printf 'compiler/drive/build_tests.bd\tlinux\tstd/**\ncompiler/drive/chan_renamed_tests.bd\tlinux\tstd/**')"
commit_all r16 update-manifest-after-rename
check_select r16 "host manifest: updating manifest after rename succeeds without old path" HEAD~2 HEAD 0 <<'EOF'
compiler/drive/build_tests.bd
compiler/drive/chan_renamed_tests.bd
EOF

# 17. Undeclared drive_copy_std caller fails clearly (including multiline/qualified and deleted manifest).
seed_host_repo r17
put_file r17 compiler/drive/sneaky_tests.bd 'test "s" {
  drive_copy_std("d")?
}'
commit_all r17 add-sneaky
check_select r17 "host manifest: undeclared drive_copy_std caller exits 2" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: undeclared caller stderr names test" "compiler/drive/sneaky_tests.bd"
check_err_contains "host manifest: undeclared caller stderr names manifest" "tools/ci-host-test-inputs.tsv"
put_file r17 compiler/drive/sneaky_tests.bd 'test "s" {
  blood.drive.drive_copy_std
    ("d")?
}'
commit_all r17 multiline-sneaky
check_select r17 "host manifest: multiline qualified drive_copy_std call exits 2" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: multiline caller stderr names test" "compiler/drive/sneaky_tests.bd"
rm "$tmp/r17/compiler/drive/sneaky_tests.bd" "$tmp/r17/tools/ci-host-test-inputs.tsv"
commit_all r17 drop-manifest
check_select r17 "host manifest: deleting manifest while callers remain exits 2" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: missing manifest stderr notes absence" "manifest absent in HEAD"
check_err_contains "host manifest: missing manifest stderr names caller" "compiler/drive/chan_unwind_tests.bd"

# 18. No false positives on comments, strings, triple-quoted strings, char literals, fn defs, or substrings.
seed_host_repo r18
cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
// drive_copy_std("line")
/// drive_copy_std("doc")
/* drive_copy_std("blk") */
/* outer /* drive_copy_std("nested") */ still drive_copy_std("after") */
priv fn drive_copy_std(dir: str) {}
fn /* c */ drive_copy_std(dir: str) {}
fn
drive_copy_std(dir: str) {}
priv fn my_drive_copy_std(dir: str) {}
test "m" {
  let a = "drive_copy_std(str)"
  let e = "esc \" drive_copy_std(str)"
  let b = """
    drive_copy_std(triple)
  """
  let q = '\''
  let dq = '"'
  let s = "after dq drive_copy_std(str)"
  my_drive_copy_std("ok")
  let _ = (a, e, b, q, dq, s)
}
BLOOD
commit_all r18 mentions-only
check_select r18 "host manifest: comments/strings/triple-quotes/char-lits/fn-defs/substrings are not flagged" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/mentions_only_tests.bd
EOF
cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
test "m" { let q = '\''; drive_copy_std("real")?; let _ = q }
BLOOD
commit_all r18 real-after-escaped-char
check_select r18 "host manifest: real call after escaped char literal on same line is caught" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: escaped-char caller stderr names test" "compiler/drive/mentions_only_tests.bd"
cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
test "m" { 'outer: for i in 0..1 { drive_copy_std("real")?; let _ = i } }
BLOOD
commit_all r18 real-after-label
check_select r18 "host manifest: real call after loop label apostrophe is caught" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: label caller stderr names test" "compiler/drive/mentions_only_tests.bd"

cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
test "m" {
  let a = r#"drive_copy_std("fake")"#
  let b = r"drive_copy_std(fake0)"
  let c = r""
  let d = r##"
    "/* not a comment
    "# not the closer
    drive_copy_std("fake-multi")
  "##
  let e = r##"quote at eol then hashes on next line
"
## still inside raw string drive_copy_std("fake-eol")
"##
  let f = r#"""""#
  let g = "interp ${r#"drive_copy_std("fake-interp")"#}"
  let h = b"byte ${not a hole}"
  let j = c"cstr ${not a hole}"
  let k = "$${r#\"drive_copy_std(fake-esc)\"#}"
  fn r#drive_copy_std(x: str) {}
  let _ = (a, b, c, d, e, f, g, h, j, k)
}
BLOOD
commit_all r18 raw-mentions-only
check_select r18 "host manifest: raw/byte/C/interp strings and fn r#drive_copy_std are not flagged" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/mentions_only_tests.bd
EOF
cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
test "m" {
  let src = r#"let x = "/*""#
  let _ = src
  drive_copy_std("real")?
}
BLOOD
commit_all r18 raw-slash-star-repro
check_select r18 "host manifest: real call after r#\"let x = \"/*\"\"# is caught" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: raw slash-star caller stderr names test" "compiler/drive/mentions_only_tests.bd"
cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
test "m" {
  let src = r##"
    "/*
    "#
  "##
  let _ = src
  drive_copy_std("real")?
}
BLOOD
commit_all r18 raw-multiline-repro
check_select r18 "host manifest: real call after multiline r##\"...\"## is caught" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: raw multiline caller stderr names test" "compiler/drive/mentions_only_tests.bd"
cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
test "m" {
  let s1 = r#"\"#
  let s2 = r"\"
  let _ = (s1, s2)
  drive_copy_std("real")?
}
BLOOD
commit_all r18 raw-trailing-backslash
check_select r18 "host manifest: trailing backslash in r#\"\\\"# and r\"\\\" does not hide call" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: raw backslash caller stderr names test" "compiler/drive/mentions_only_tests.bd"
cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
test "m" {
  let foo_r = foo_r#"/*"
  let _ = 0r#"/*"
  let _ = foo_r
  drive_copy_std("real")?
}
BLOOD
commit_all r18 ident-ending-in-r
check_select r18 "host manifest: identifier or digit ending in r is not misread as raw string prefix" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: foo_r caller stderr names test" "compiler/drive/mentions_only_tests.bd"
cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
test "m" {
  let s = "wrap: ${r#"/*"#}"
  let t = "slash: ${r"\"}"
  let _ = (s, t)
  drive_copy_std("real")?
}
BLOOD
commit_all r18 raw-inside-interp
check_select r18 "host manifest: raw string inside interpolation hole does not hide call" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: interp raw caller stderr names test" "compiler/drive/mentions_only_tests.bd"
cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
test "m" {
  let r#fn = 1
  let _ = r#fn
  r#drive_copy_std("real")?
}
BLOOD
commit_all r18 raw-ident-call
check_select r18 "host manifest: raw identifier r#drive_copy_std call is caught" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: raw ident caller stderr names test" "compiler/drive/mentions_only_tests.bd"

cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
test "m" {
  let a = r"""drive_copy_std("fake")"""
  let b = r"""blood
    """""
    drive_copy_std("fake-after-5-quotes")
  """
  let _ = (a, b)
}
BLOOD
commit_all r18 raw-block-mentions-only
check_select r18 "host manifest: r\"\"\"...\"\"\" raw block strings (including longer quote run) are ignored" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/mentions_only_tests.bd
EOF
cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
test "m" {
  let s = r"""blood
let x = "/*
"""
  let _ = s
  drive_copy_std("real")?
}
BLOOD
commit_all r18 raw-block-3-repro
check_select r18 "host manifest: real call after r\"\"\"blood...\"\"\" is caught" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: raw block 3 stderr names test" "compiler/drive/mentions_only_tests.bd"
cat <<'BLOOD' > "$tmp/r18/compiler/drive/mentions_only_tests.bd"
test "m" {
  let s = r""""blood
"""/*
""""
  let _ = s
  drive_copy_std("real")?
}
BLOOD
commit_all r18 raw-block-4-repro
check_select r18 "host manifest: real call after r\"\"\"\"blood...\"\"\"\" is caught" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: raw block 4 stderr names test" "compiler/drive/mentions_only_tests.bd"

# 19. Malformed manifest rows are rejected cleanly with exit 2.
check_bad_manifest() {
  bm_label=$1
  bm_body=$2
  bm_needle=$3
  init_repo r19
  mkdir -p "$tmp/r19/tools" "$tmp/r19/docs"
  printf '%s' "$bm_body" > "$tmp/r19/tools/ci-host-test-inputs.tsv"
  printf 'x\n' > "$tmp/r19/docs/a.md"
  commit_all r19 base
  printf 'y\n' > "$tmp/r19/docs/a.md"
  commit_all r19 edit
  check_select r19 "malformed manifest: $bm_label" HEAD~1 HEAD 2 <<'EOF'
EOF
  check_err_contains "malformed manifest stderr: $bm_label" "$bm_needle"
}
check_bad_manifest "spaces instead of tabs" "$(printf 'compiler/drive/a_tests.bd linux std/**\n')" "3 tab-separated columns"
check_bad_manifest "extra column" "$(printf 'compiler/drive/a_tests.bd\tlinux\tstd/**\textra\n')" "3 tab-separated columns"
check_bad_manifest "duplicate test" "$(printf 'compiler/drive/a_tests.bd\tlinux\tstd/**\ncompiler/drive/a_tests.bd\tmacos\tstd/**\n')" "duplicate test entry"
check_bad_manifest "invalid required_os" "$(printf 'compiler/drive/a_tests.bd\tbsd\tstd/**\n')" "invalid required_os"
check_bad_manifest "empty input_roots segment" "$(printf 'compiler/drive/a_tests.bd\tlinux\tstd/**,\n')" "invalid input root"
check_bad_manifest "parent traversal in input_roots" "$(printf 'compiler/drive/a_tests.bd\tlinux\t../std/**\n')" "invalid input root"
check_bad_manifest "non-.blood test" "$(printf 'compiler/drive/a_tests.txt\tlinux\tstd/**\n')" "must end in .blood"
check_bad_manifest "CRLF line ending" "$(printf 'compiler/drive/a_tests.bd\tlinux\tstd/**\r\n')" "CRLF"

# 20. Comment-only manifest with no callers passes cleanly.
init_repo r20
put_file r20 tools/ci-host-test-inputs.tsv "$(printf '# empty manifest\n\n# test\trequired_os\tinput_roots')"
put_file r20 docs/a.md '1'
commit_all r20 base
put_file r20 docs/a.md '2'
commit_all r20 edit
check_select r20 "host manifest: comment-only manifest with no callers exits 0" HEAD~1 HEAD 0 <<'EOF'
EOF

# 21. Full-package prefix expansion refuses a test file containing a space.
init_repo r21
put_file r21 std/crypto/sha256.bd "fn h() -> u32 { 1 }"
put_file r21 "std/crypto/bad name_tests.bd" 'test "b" {}'
commit_all r21 base
put_file r21 std/crypto/sha256.bd "fn h() -> u32 { 2 }"
commit_all r21 edit
check_select r21 "prefix expansion refuses space in test path (exit 2)" HEAD~1 HEAD 2 <<'INNER'
INNER
if ! grep -q 'unsupported characters' "$err"; then
  fail=$((fail + 1))
  printf 'FAIL prefix expansion space stderr: missing expected message\n' >&2
  sed 's/^/    /' "$err" >&2
else
  pass=$((pass + 1))
  printf 'ok   prefix expansion space stderr mentions refusal\n'
fi

# 22. Full-package prefix expansion refuses a non-ASCII test file even with core.quotePath=false.
init_repo r22
git -C "$tmp/r22" config core.quotePath false
nonascii_test=$(printf 'std/crypto/caf\303\251_tests.bd')
put_file r22 std/crypto/sha256.bd "fn h() -> u32 { 1 }"
put_file r22 "$nonascii_test" 'test "n" {}'
commit_all r22 base
put_file r22 std/crypto/sha256.bd "fn h() -> u32 { 2 }"
commit_all r22 edit
check_select r22 "prefix expansion refuses non-ASCII test under core.quotePath=false" HEAD~1 HEAD 2 <<'INNER'
INNER
if ! grep -q 'unsupported characters' "$err"; then
  fail=$((fail + 1))
  printf 'FAIL prefix expansion non-ASCII stderr: missing expected message\n' >&2
  sed 's/^/    /' "$err" >&2
else
  pass=$((pass + 1))
  printf 'ok   prefix expansion non-ASCII stderr mentions refusal\n'
fi

# 23. Full-package prefix expansion still ignores a non-test non-ASCII file under core.quotePath=false.
init_repo r23
git -C "$tmp/r23" config core.quotePath false
nonascii_note=$(printf 'std/crypto/caf\303\251_note.txt')
put_file r23 std/crypto/sha256.bd "fn h() -> u32 { 1 }"
put_file r23 std/crypto/sha256_tests.bd 'test "s" {}'
put_file r23 "$nonascii_note" "note"
commit_all r23 base
put_file r23 std/crypto/sha256.bd "fn h() -> u32 { 2 }"
commit_all r23 edit
check_select r23 "prefix expansion ignores non-test non-ASCII file under core.quotePath=false" HEAD~1 HEAD 0 <<'INNER'
std/crypto/sha256_tests.bd
INNER

# 24. Invoking from a nested subdirectory still resolves repo-root pathspecs and manifest rows.
init_repo r24
put_file r24 tools/nested/.keep ""
put_file r24 compiler/sub/a.bd "fn a() -> u32 { 1 }"
put_file r24 compiler/sub/a_tests.bd 'test "a" {}'
put_file r24 std/core/b.bd "fn b() -> u32 { 1 }"
put_file r24 std/core/b_tests.bd 'test "b" {}'
put_file r24 compiler/drive/h_tests.bd 'test "h" { drive_copy_std() }'
printf 'compiler/drive/h_tests.bd\tany\tdocs/spec.md\n' > "$tmp/r24/tools/ci-host-test-inputs.tsv"
put_file r24 docs/spec.md "v1"
commit_all r24 base
put_file r24 compiler/sub/a.bd "fn a() -> u32 { 2 }"
put_file r24 docs/spec.md "v2"
commit_all r24 edit
for sub in tools/nested compiler/sub; do
  rc=0
  (CDPATH='' cd -- "$tmp/r24/$sub" && "$test_sh" "$script" HEAD~1 HEAD) > "$out" 2> "$err" || rc=$?
  printf 'compiler/drive/h_tests.bd\ncompiler/sub/a_tests.bd\n' > "$want"
  if [ "$rc" -eq 0 ] && diff -u "$want" "$out" > "$tmp/diff"; then
    pass=$((pass + 1))
    printf 'ok   subdirectory invocation from %s selects root-relative tests\n' "$sub"
  else
    fail=$((fail + 1))
    printf 'FAIL subdirectory invocation from %s: rc=%s\n' "$sub" "$rc" >&2
    cat "$tmp/diff" >&2
    cat "$err" >&2
  fi
done

# 25. Invoking from a subdirectory still detects undeclared drive_copy_std callers.
init_repo r25
put_file r25 tools/.keep ""
put_file r25 compiler/drive/u_tests.bd 'test "u" { drive_copy_std() }'
commit_all r25 base
git -C "$tmp/r25" commit --quiet --no-gpg-sign --allow-empty -m edit
rc=0
(CDPATH='' cd -- "$tmp/r25/tools" && "$test_sh" "$script" HEAD~1 HEAD) > "$out" 2> "$err" || rc=$?
if [ "$rc" -eq 2 ] && grep -q 'undeclared drive_copy_std' "$err"; then
  pass=$((pass + 1))
  printf 'ok   subdirectory invocation detects undeclared drive_copy_std caller\n'
else
  fail=$((fail + 1))
  printf 'FAIL subdirectory undeclared drive_copy_std: rc=%s\n' "$rc" >&2
  cat "$err" >&2
fi

# 26. Undeclared copy_std_sources caller detection, ignore cases, and manifest selection.
init_repo r26
put_file r26 std/sys/ip.bd 'fn ip() -> u32 { 1 }'
put_file r26 std/sys/ip_tests.bd 'test "ip" {}'
put_file r26 std/tasks_tests.bd 'pub fn copy_std_sources(src: str, dst: str) {}
test "t" { copy_std_sources("a", "b")? }'
commit_all r26 base
check_select r26 "host manifest: undeclared copy_std_sources without manifest exits 2" HEAD HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: copy_std_sources missing manifest stderr" "manifest absent in HEAD"
check_err_contains "host manifest: copy_std_sources missing manifest names test" "std/tasks_tests.bd"
check_err_contains "host manifest: copy_std_sources missing manifest names helper" "copy_std_sources"

put_file r26 tools/ci-host-test-inputs.tsv "$(printf 'std/tasks_tests.bd\tlinux\tstd/**')"
put_file r26 std/sync/shared_tests.bd 'test "s" {
  std.tasks.copy_std_sources
    ("a", "b")?;
}'
commit_all r26 add-shared
check_select r26 "host manifest: undeclared multiline qualified copy_std_sources exits 2" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: undeclared qualified copy_std_sources names test" "std/sync/shared_tests.bd"
check_err_contains "host manifest: undeclared qualified copy_std_sources names manifest" "tools/ci-host-test-inputs.tsv"

put_file r26 std/sync/shared_tests.bd 'test "s" { std.tasks.r#copy_std_sources("a", "b")? }'
commit_all r26 raw-ident-shared
check_select r26 "host manifest: undeclared r#copy_std_sources exits 2" HEAD~1 HEAD 2 <<'EOF'
EOF
check_err_contains "host manifest: undeclared r#copy_std_sources names test" "std/sync/shared_tests.bd"

cat <<'BLOOD' > "$tmp/r26/std/sync/shared_tests.bd"
// copy_std_sources("line")
/* copy_std_sources("blk") */
pub fn copy_std_sources(src: str, dst: str) {}
fn r#copy_std_sources(src: str, dst: str) {}
fn my_copy_std_sources(src: str, dst: str) {}
test "s" {
  let a = "copy_std_sources(str)"
  let b = r#"copy_std_sources(raw)"#
  let c = """
    copy_std_sources(triple)
  """
  my_copy_std_sources("a", "b")
  let _ = (a, b, c)
}
BLOOD
commit_all r26 mentions-only-copy-std
check_select r26 "host manifest: copy_std_sources comments/strings/fn-defs/substrings ignored" HEAD~1 HEAD 0 <<'EOF'
std/sync/shared_tests.bd
std/tasks_tests.bd
EOF

put_file r26 std/sync/shared_tests.bd 'test "s" { std.tasks.copy_std_sources("a", "b")?; }'
put_file r26 std/crypto/secret_tests.bd 'test "k" { std.tasks.copy_std_sources("a", "b")? }'
put_file r26 tools/ci-host-test-inputs.tsv "$(printf 'std/crypto/secret_tests.bd\tlinux\tstd/**\nstd/sync/shared_tests.bd\tlinux\tstd/**\nstd/tasks_tests.bd\tlinux\tstd/**')"
commit_all r26 register-all-three
put_file r26 std/sys/ip.bd 'fn ip() -> u32 { 2 }'
commit_all r26 edit-ip
check_select r26 "host manifest: std/sys/ip.bd selects all three copy_std_sources tests (default any)" HEAD~1 HEAD 0 <<'EOF'
std/crypto/secret_tests.bd
std/sync/shared_tests.bd
std/sys/ip_tests.bd
std/tasks_tests.bd
EOF
check_select_os r26 "host manifest: std/sys/ip.bd selects all three copy_std_sources tests (--os linux)" linux HEAD~1 HEAD 0 <<'EOF'
std/crypto/secret_tests.bd
std/sync/shared_tests.bd
std/sys/ip_tests.bd
std/tasks_tests.bd
EOF
check_select_os r26 "host manifest: std/sys/ip.bd skips linux copy_std_sources tests (--os macos)" macos HEAD~1 HEAD 0 <<'EOF'
std/sys/ip_tests.bd
EOF

# 27. Live host-input manifest stays LC_ALL=C sorted and maps editor_drift_tests.bd inputs.
live_manifest=$repo/tools/ci-host-test-inputs.tsv
grep -vE '^[[:space:]]*(#|$)' "$live_manifest" > "$tmp/r27.rows"
cut -f1 "$tmp/r27.rows" > "$tmp/r27.keys"
if [ -s "$tmp/r27.keys" ] && sort -cu "$tmp/r27.keys" 2>/dev/null; then
  printf 'ok   live host manifest is non-empty and LC_ALL=C sorted\n'
  pass=$((pass + 1))
else
  printf 'FAIL: tools/ci-host-test-inputs.tsv is empty or not strictly sorted by test in LC_ALL=C order\n' >&2
  fail=$((fail + 1))
fi
grep '^compiler/syntax/editor_drift_tests\.blood	' "$tmp/r27.rows" > "$tmp/r27.edrow" || true
if [ "$(wc -l < "$tmp/r27.edrow" | tr -d ' ')" -eq 1 ]; then
  printf 'ok   live host manifest lists compiler/syntax/editor_drift_tests.bd\n'
  pass=$((pass + 1))
else
  printf 'FAIL: tools/ci-host-test-inputs.tsv missing compiler/syntax/editor_drift_tests.bd row\n' >&2
  fail=$((fail + 1))
fi
init_repo r27
put_file r27 compiler/syntax/editor_drift_tests.bd 'test "ed" {}'
put_file r27 compiler/syntax/parse/token/kinds.bd 'pub enum Keyword {}'
put_file r27 editors/README.md 'hi'
put_file r27 editors/tree-sitter/grammar.js 'module.exports = {}'
put_file r27 editors_other/note.txt 'nope'
put_file r27 site/vendor/landing-base/src/highlight.ts 'export const x = 1'
put_file r27 site/vendor/landing-base/src/other.ts 'export const y = 2'
mkdir -p "$tmp/r27/tools"
cp "$tmp/r27.edrow" "$tmp/r27/tools/ci-host-test-inputs.tsv"
commit_all r27 base
put_file r27 editors/tree-sitter/grammar.js 'module.exports = { a: 1 }'
commit_all r27 edit-grammar
check_select r27 "host manifest: editors/ edit selects editor_drift_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/syntax/editor_drift_tests.bd
EOF
put_file r27 editors/README.md 'hi2'
commit_all r27 edit-editor-readme
check_select r27 "host manifest: editors/README.md edit selects editor_drift_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/syntax/editor_drift_tests.bd
EOF
put_file r27 site/vendor/landing-base/src/highlight.ts 'export const x = 2'
commit_all r27 edit-highlight
check_select r27 "host manifest: site/vendor/landing-base/src/highlight.ts edit selects editor_drift_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/syntax/editor_drift_tests.bd
EOF
put_file r27 compiler/syntax/parse/token/kinds.bd 'pub enum Keyword { Fn }'
commit_all r27 edit-tokens
check_select r27 "host manifest: parse/token/kinds.bd edit selects editor_drift_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/syntax/editor_drift_tests.bd
EOF
put_file r27 editors_other/note.txt 'nope2'
put_file r27 site/vendor/landing-base/src/other.ts 'export const y = 3'
commit_all r27 edit-unrelated
check_select r27 "host manifest: unrelated editors_other and site/vendor/landing-base/src/other ignored" HEAD~1 HEAD 0 <<'EOF'
EOF
check_select_os r27 "host manifest: editor_drift_tests runs on --os linux" linux HEAD~5 HEAD~4 0 <<'EOF'
compiler/syntax/editor_drift_tests.bd
EOF

# 28. Folded prefix-family tests stay selected through plain-subfolder ancestors and stop at package boundaries.
init_repo r28
put_file r28 compiler/emit/native/dev.bd 'fn dev() -> u32 { 1 }'
put_file r28 compiler/emit/native/probe/scan.bd 'fn scan() -> u32 { 1 }'
put_file r28 compiler/resolve/expr/open.bd 'fn open() -> u32 { 1 }'
put_file r28 compiler/codec/expr/read_stack.bd 'fn read_stack() -> u32 { 1 }'
put_file r28 compiler/codec/expr/read/stack.bd 'fn stack() -> u32 { 1 }'
put_file r28 compiler/codec/packed.bd 'fn packed() -> u32 { 1 }'
put_file r28 compiler/codec/canon.bd 'fn canon() -> u32 { 1 }'
put_file r28 compiler/drive/profile/asm_diff.bd 'fn asm_diff() -> u32 { 1 }'
put_file r28 std/json/doc/node.bd 'fn node() -> u32 { 1 }'
put_file r28 compiler/emit/native_dev_tests.bd 'test "t" {}'
put_file r28 compiler/emit/native_tests.bd 'test "t" {}'
put_file r28 compiler/emit/native_probe_tests.bd 'test "t" {}'
put_file r28 compiler/resolve/expr_open_tests.bd 'test "t" {}'
put_file r28 compiler/resolve/expr_tests.bd 'test "t" {}'
put_file r28 compiler/codec/codec_expr_tests.bd 'test "t" {}'
put_file r28 compiler/codec/tests/codec_expr_read_stack_tests.bd 'test "t" {}'
put_file r28 compiler/codec/tests/codec_canon_tests.bd 'test "t" {}'
put_file r28 compiler/codec/tests/packed_tests.bd 'test "t" {}'
put_file r28 compiler/codec/tests/codec_expr_read_tests.bd 'test "t" {}'
put_file r28 compiler/drive/asm_diff_tests.bd 'test "t" {}'
put_file r28 std/json_tests.bd 'test "t" {}'
put_file r28 pkg/ui/sub/package.bd 'name "sub"'
put_file r28 pkg/ui/sub/bar.bd 'fn bar() -> u32 { 1 }'
put_file r28 pkg/ui/sub/bar_tests.bd 'test "t" {}'
put_file r28 pkg/ui/sub/inner/bar.bd 'fn bar() -> u32 { 1 }'
put_file r28 pkg/ui/sub_bar_tests.bd 'test "t" {}'
put_file r28 pkg/ui/sub_tests.bd 'test "t" {}'
put_file r28 pkg/ui/bar_tests.bd 'test "t" {}'
put_file r28 pkg/ui/ws/workspace.bd 'Workspace { members: [] }'
put_file r28 pkg/ui/ws/item.bd 'fn item() -> u32 { 1 }'
put_file r28 pkg/ui/ws/item_tests.bd 'test "t" {}'
put_file r28 pkg/ui/ws_tests.bd 'test "t" {}'
put_file r28 pkg/ui/modws/workspace.bd 'namespace ui.modws; fn ws() -> u32 { 1 }'
put_file r28 pkg/ui/modws/item.bd 'fn item() -> u32 { 1 }'
put_file r28 pkg/ui/modws/item_tests.bd 'test "t" {}'
put_file r28 pkg/ui/modws_tests.bd 'test "t" {}'
mkdir -p "$tmp/r28/pkg/ui/wsdot"
printf '\357\273\277#!/usr/bin/env blood\r// note\r\013\014. \013Workspace\014{ members: [] }\r' > "$tmp/r28/pkg/ui/wsdot/workspace.bd"
put_file r28 pkg/ui/wsdot/item.bd 'fn item() -> u32 { 1 }'
put_file r28 pkg/ui/wsdot/item_tests.bd 'test "t" {}'
put_file r28 pkg/ui/wsdot_tests.bd 'test "t" {}'
mkdir -p "$tmp/r28/pkg/ui/symws"
ln -s 'Workspace { members: [] }' "$tmp/r28/pkg/ui/symws/workspace.bd"
put_file r28 pkg/ui/symws/item.bd 'fn item() -> u32 { 1 }'
put_file r28 pkg/ui/symws/item_tests.bd 'test "t" {}'
put_file r28 pkg/ui/symws_tests.bd 'test "t" {}'
commit_all r28 base
put_file r28 compiler/emit/native/dev.bd 'fn dev() -> u32 { 2 }'
commit_all r28 edit-emit-dev
check_select r28 "folded source: native/dev.bd selects ancestor prefix suites" HEAD~1 HEAD 0 <<'EOF'
compiler/emit/native_dev_tests.bd
compiler/emit/native_tests.bd
EOF
put_file r28 compiler/emit/native/probe/scan.bd 'fn scan() -> u32 { 2 }'
commit_all r28 edit-emit-probe-scan
check_select r28 "folded source: native/probe/scan.bd selects ancestor prefix suites" HEAD~1 HEAD 0 <<'EOF'
compiler/emit/native_probe_tests.bd
compiler/emit/native_tests.bd
EOF
put_file r28 compiler/resolve/expr/open.bd 'fn open() -> u32 { 2 }'
commit_all r28 edit-resolve-expr-open
check_select r28 "folded source: resolve/expr/open.bd selects ancestor prefix suites" HEAD~1 HEAD 0 <<'EOF'
compiler/resolve/expr_open_tests.bd
compiler/resolve/expr_tests.bd
EOF
put_file r28 compiler/codec/expr/read_stack.bd 'fn read_stack() -> u32 { 2 }'
commit_all r28 edit-codec-expr-read-stack
check_select r28 "folded source: codec/expr/read_stack.bd selects ancestor prefix suites" HEAD~1 HEAD 0 <<'EOF'
compiler/codec/codec_expr_tests.bd
compiler/codec/tests/codec_expr_read_stack_tests.bd
EOF
put_file r28 compiler/codec/expr/read_work.bd 'fn read_work() -> u32 { 2 }'
commit_all r28 edit-codec-expr-read-work
check_select r28 "explicit arm: codec/expr/read_work.bd selects codec_expr and read_stack suites" HEAD~1 HEAD 0 <<'EOF'
compiler/codec/codec_expr_tests.bd
compiler/codec/tests/codec_expr_read_stack_tests.bd
EOF
put_file r28 compiler/codec/canon.bd 'fn canon() -> u32 { 2 }'
commit_all r28 edit-codec-canon
check_select r28 "folded source: codec/canon.bd selects tests/ prefix suite" HEAD~1 HEAD 0 <<'EOF'
compiler/codec/tests/codec_canon_tests.bd
EOF
put_file r28 compiler/codec/packed.bd 'fn packed() -> u32 { 2 }'
commit_all r28 edit-codec-packed
check_select r28 "folded source: codec/packed.bd selects same-dir tests/packed_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/codec/tests/packed_tests.bd
EOF
put_file r28 compiler/codec/expr/read/stack.bd 'fn stack() -> u32 { 2 }'
commit_all r28 edit-codec-expr-read-nested-stack
check_select r28 "folded source: codec/expr/read/stack.bd selects 2-level tests/ prefix suites" HEAD~1 HEAD 0 <<'EOF'
compiler/codec/codec_expr_tests.bd
compiler/codec/tests/codec_expr_read_stack_tests.bd
compiler/codec/tests/codec_expr_read_tests.bd
EOF
put_file r28 compiler/drive/profile/asm_diff.bd 'fn asm_diff() -> u32 { 2 }'
commit_all r28 edit-drive-profile-asm-diff
check_select r28 "folded source: drive/profile/asm_diff.bd selects parent/leaf suite" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/asm_diff_tests.bd
EOF
put_file r28 std/json/doc/node.bd 'fn node() -> u32 { 2 }'
commit_all r28 edit-std-json-doc-node
check_select r28 "folded source: std/json/doc/node.bd climbs into std/" HEAD~1 HEAD 0 <<'EOF'
std/json_tests.bd
EOF
put_file r28 pkg/ui/sub/bar.bd 'fn bar() -> u32 { 2 }'
commit_all r28 edit-pkg-ui-sub-bar
check_select r28 "folded source: nested package boundary stops ancestor prefix lookup" HEAD~1 HEAD 0 <<'EOF'
pkg/ui/sub/bar_tests.bd
EOF
put_file r28 pkg/ui/sub/inner/bar.bd 'fn bar() -> u32 { 2 }'
commit_all r28 edit-pkg-ui-sub-inner-bar
check_select r28 "folded source: nested package stops walk keyed on parent leaf and prefix" HEAD~1 HEAD 0 <<'EOF'
pkg/ui/sub/bar_tests.bd
EOF
put_file r28 pkg/ui/ws/item.bd 'fn item() -> u32 { 2 }'
commit_all r28 edit-pkg-ui-ws-item
check_select r28 "folded source: workspace boundary stops ancestor prefix lookup" HEAD~1 HEAD 0 <<'EOF'
pkg/ui/ws/item_tests.bd
EOF
put_file r28 pkg/ui/modws/item.bd 'fn item() -> u32 { 2 }'
commit_all r28 edit-pkg-ui-modws-item
check_select r28 "folded source: Blood source workspace.bd does not stop ancestor prefix lookup" HEAD~1 HEAD 0 <<'EOF'
pkg/ui/modws/item_tests.bd
pkg/ui/modws_tests.bd
EOF
put_file r28 pkg/ui/wsdot/item.bd 'fn item() -> u32 { 2 }'
commit_all r28 edit-pkg-ui-wsdot-item
check_select r28 "folded source: BOM + #! + VT/FF + .Workspace manifest stops ancestor prefix lookup" HEAD~1 HEAD 0 <<'EOF'
pkg/ui/wsdot/item_tests.bd
EOF
put_file r28 pkg/ui/symws/item.bd 'fn item() -> u32 { 2 }'
commit_all r28 edit-pkg-ui-symws-item
check_select r28 "folded source: git symlink 120000 workspace.bd does not stop ancestor prefix lookup" HEAD~1 HEAD 0 <<'EOF'
pkg/ui/symws/item_tests.bd
pkg/ui/symws_tests.bd
EOF

# Direct unit checks for tools/workspace-manifest.sh: bounds (16 MiB exact accept vs +1 reject),
# NUL bytes, strict RFC 3629 UTF-8 (including valid multibyte at EOF and invalid bytes after head),
# streaming performance on 1 MiB single-line and 50k-line inputs, and has_symlink_parent_under.
wm_rc=0
(
  . "$repo/tools/workspace-manifest.sh"
  # 1. Exact 16_777_216 bytes accepted; 16_777_217 bytes rejected.
  hdr='Workspace { members: [] }
'
  hdr_len=${#hdr}
  exact_pad=$((16777216 - hdr_len))
  if ! { printf '%s' "$hdr"; dd if=/dev/zero bs=65536 count=256 2>/dev/null | tr '\000' ' ' | head -c "$exact_pad"; } | is_workspace_manifest_stream; then
    exit 10
  fi
  if { printf '%s' "$hdr"; dd if=/dev/zero bs=65536 count=257 2>/dev/null | tr '\000' ' ' | head -c "$((exact_pad + 1))"; } | is_workspace_manifest_stream; then
    exit 11
  fi
  # 2. NUL bytes rejected (both mid-head and after head).
  if printf 'Workspace\000junk\n{\n' | is_workspace_manifest_stream; then
    exit 12
  fi
  if printf 'Workspace {\000' | is_workspace_manifest_stream; then
    exit 13
  fi
  # 3. Valid multibyte UTF-8 at EOF accepted; invalid UTF-8 rejected.
  if ! printf 'Workspace { members: [] }\n// \364\217\277\277\355\237\277' | is_workspace_manifest_stream; then
    exit 14
  fi
  if printf '\377Workspace { members: [] }\n' | is_workspace_manifest_stream; then
    exit 15
  fi
  if printf 'Workspace { members: [] }\n\364\220\200\200' | is_workspace_manifest_stream; then
    exit 16
  fi
  if printf 'Workspace { members: [] }\n\370\210\200\200\200' | is_workspace_manifest_stream; then
    exit 17
  fi
  if printf 'Workspace { members: [] }\n\355\240\200' | is_workspace_manifest_stream; then
    exit 18
  fi
  # 4. Streaming linear-time checks: 1 MiB single line (Workspace & source) and 50k lines.
  if ! { printf 'Workspace { members: ["'; dd if=/dev/zero bs=1024 count=1024 2>/dev/null | tr '\000' 'a'; printf '"] }\n'; } | is_workspace_manifest_stream; then
    exit 19
  fi
  if { printf 'namespace repro; // '; dd if=/dev/zero bs=1024 count=1024 2>/dev/null | tr '\000' 'a'; printf '\n'; } | is_workspace_manifest_stream; then
    exit 20
  fi
  if ! awk 'BEGIN { print "Workspace { members: ["; for (i = 0; i < 50000; i++) print "  \"pkg/m" i "\","; print "] }" }' | is_workspace_manifest_stream; then
    exit 21
  fi
  # 5. has_symlink_parent_under fails closed on leading `/` and `..` segments as well as symlinks.
  hsp_dir="$tmp/hsp_check"
  mkdir -p "$hsp_dir/real/sub"
  ln -s "$hsp_dir/real" "$hsp_dir/link"
  if ! has_symlink_parent_under "$hsp_dir" "/abs/workspace.bd"; then exit 22; fi
  if ! has_symlink_parent_under "$hsp_dir" "../outside/workspace.bd"; then exit 23; fi
  if ! has_symlink_parent_under "$hsp_dir" "real/../outside/workspace.bd"; then exit 24; fi
  if ! has_symlink_parent_under "$hsp_dir" "link/workspace.bd"; then exit 25; fi
  if has_symlink_parent_under "$hsp_dir" "real/sub/workspace.bd"; then exit 26; fi
) || wm_rc=$?
if [ "$wm_rc" -eq 0 ]; then
  pass=$((pass + 1))
  printf 'ok   workspace-manifest.sh streaming bounds, NUL, strict UTF-8, and confinement guards\n'
else
  fail=$((fail + 1))
  printf 'FAIL workspace-manifest.sh streaming/confinement guard (rc=%s)\n' "$wm_rc" >&2
fi

# 29. Editing only compiler/drive/session/resident.bd selects daemon_tests and state_tests.
init_repo r29
put_file r29 compiler/drive/session/resident.bd 'fn resident() -> u32 { 1 }'
put_file r29 compiler/drive/daemon/daemon_tests.bd 'test "d" {}'
put_file r29 compiler/drive/daemon/state_tests.bd 'test "s" {}'
commit_all r29 base
put_file r29 compiler/drive/session/resident.bd 'fn resident() -> u32 { 2 }'
commit_all r29 edit
check_select r29 "resident.bd selects daemon_tests and state_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/daemon/daemon_tests.bd
compiler/drive/daemon/state_tests.bd
EOF

# 30. Editing only compiler/drive/session/execute.bd selects the drive test suites.
init_repo r30
put_file r30 compiler/drive/session/execute.bd 'fn execute() -> u32 { 1 }'
put_file r30 compiler/drive/run_tests.bd 'test "r" {}'
put_file r30 compiler/drive/qv2/frozen_ordinary_tests.bd 'test "f" {}'
put_file r30 compiler/drive/qv2/scoped_borrow_tests.bd 'test "b" {}'
put_file r30 compiler/drive/qv2/staged_tests.bd 'test "s" {}'
commit_all r30 base
put_file r30 compiler/drive/session/execute.bd 'fn execute() -> u32 { 2 }'
commit_all r30 edit
check_select r30 "execute.bd selects drive test suites" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/qv2/frozen_ordinary_tests.bd
compiler/drive/qv2/scoped_borrow_tests.bd
compiler/drive/qv2/staged_tests.bd
compiler/drive/run_tests.bd
EOF

# 30b. Prove entry authorization and query edits select the shared regression suite.
init_repo r30b
put_file r30b compiler/query/stage/entry_needs.bd 'fn entry() -> u32 { 1 }'
put_file r30b compiler/drive/profile/query_prove.bd 'fn prove() -> u32 { 1 }'
put_file r30b compiler/drive/session/prepare_readonly_tests.bd 'test "p" {}'
commit_all r30b base
put_file r30b compiler/query/stage/entry_needs.bd 'fn entry() -> u32 { 2 }'
commit_all r30b edit-entry
check_select r30b "entry_needs selects prepare_readonly_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/session/prepare_readonly_tests.bd
EOF
put_file r30b compiler/drive/profile/query_prove.bd 'fn prove() -> u32 { 2 }'
commit_all r30b edit-prove
check_select r30b "query_prove selects prepare_readonly_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/session/prepare_readonly_tests.bd
EOF

# 31. Editing only compiler/lint/rules/<rule>.blood still selects lint_tests.bd.
init_repo r31
put_file r31 compiler/lint/rules/arena_view.bd 'fn arena_view() -> u32 { 1 }'
put_file r31 compiler/lint/arena_view_tests.bd 'test "a" {}'
put_file r31 compiler/lint/lint_tests.bd 'test "l" {}'
put_file r31 compiler/lint/rules_tests.bd 'test "r" {}'
commit_all r31 base
put_file r31 compiler/lint/rules/arena_view.bd 'fn arena_view() -> u32 { 2 }'
commit_all r31 edit
check_select r31 "compiler/lint/rules/* selects lint_tests.bd alongside leaf and rules tests" HEAD~1 HEAD 0 <<'EOF'
compiler/lint/arena_view_tests.bd
compiler/lint/lint_tests.bd
compiler/lint/rules_tests.bd
EOF

# 32. Editing only compiler/drive/test_plan_k2.bd selects its moved test in test_run/plan_tests.bd.
init_repo r32
put_file r32 compiler/drive/test_plan_k2.bd 'fn plan() -> u32 { 1 }'
put_file r32 compiler/drive/test_run/plan_tests.bd 'test "p" {}'
commit_all r32 base
put_file r32 compiler/drive/test_plan_k2.bd 'fn plan() -> u32 { 2 }'
commit_all r32 edit
check_select r32 "test_plan_k2.bd selects test_run/plan_tests.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/test_run/plan_tests.bd
EOF

# 32b. Editing only compiler/drive/test_run/exec/entry.bd selects concurrent_tests.bd and plan_tests.bd.
init_repo r32b
put_file r32b compiler/drive/test_run/exec/entry.bd 'fn entry() -> u32 { 1 }'
put_file r32b compiler/drive/test_run/concurrent_tests.bd 'test "c" {}'
put_file r32b compiler/drive/test_run/plan_tests.bd 'test "p" {}'
commit_all r32b base
put_file r32b compiler/drive/test_run/exec/entry.bd 'fn entry() -> u32 { 2 }'
commit_all r32b edit
check_select r32b "test_run/exec/entry.bd selects concurrent_tests.bd and plan_tests.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/test_run/concurrent_tests.bd
compiler/drive/test_run/plan_tests.bd
EOF

# 32c. Editing only compiler/drive/test_run/replay.bd selects qv2/staged_tests.bd and concurrent_tests.bd.
init_repo r32c
put_file r32c compiler/drive/test_run/replay.bd 'fn replay() -> u32 { 1 }'
put_file r32c compiler/drive/qv2/staged_tests.bd 'test "s" {}'
put_file r32c compiler/drive/test_run/concurrent_tests.bd 'test "c" {}'
commit_all r32c base
put_file r32c compiler/drive/test_run/replay.bd 'fn replay() -> u32 { 2 }'
commit_all r32c edit
check_select r32c "test_run/replay.bd selects qv2/staged_tests.bd and concurrent_tests.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/qv2/staged_tests.bd
compiler/drive/test_run/concurrent_tests.bd
EOF

# 32d. Editing only compiler/drive/test_run/exec/lock.bd selects concurrent_tests.bd and plan_tests.bd.
init_repo r32d
put_file r32d compiler/drive/test_run/exec/lock.bd 'fn lock() -> u32 { 1 }'
put_file r32d compiler/drive/test_run/concurrent_tests.bd 'test "c" {}'
put_file r32d compiler/drive/test_run/plan_tests.bd 'test "p" {}'
commit_all r32d base
put_file r32d compiler/drive/test_run/exec/lock.bd 'fn lock() -> u32 { 2 }'
commit_all r32d edit
check_select r32d "test_run/exec/lock.bd selects concurrent_tests.bd and plan_tests.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/test_run/concurrent_tests.bd
compiler/drive/test_run/plan_tests.bd
EOF

# 32e. Editing only compiler/drive/test_run/exec/{run,batch,core}.bd selects concurrent_tests.bd (and scalpel_tests.bd for core.bd).
init_repo r32e
put_file r32e compiler/drive/test_run/exec/run.bd 'fn run() -> u32 { 1 }'
put_file r32e compiler/drive/test_run/exec/batch.bd 'fn batch() -> u32 { 1 }'
put_file r32e compiler/drive/test_run/exec/core.bd 'fn core() -> u32 { 1 }'
put_file r32e compiler/drive/test_run/concurrent_tests.bd 'test "c" {}'
put_file r32e compiler/drive/scalpel_tests.bd 'test "s" {}'
commit_all r32e base
put_file r32e compiler/drive/test_run/exec/run.bd 'fn run() -> u32 { 2 }'
commit_all r32e edit-run
check_select r32e "test_run/exec/run.bd selects concurrent_tests.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/test_run/concurrent_tests.bd
EOF
put_file r32e compiler/drive/test_run/exec/batch.bd 'fn batch() -> u32 { 2 }'
commit_all r32e edit-batch
check_select r32e "test_run/exec/batch.bd selects concurrent_tests.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/test_run/concurrent_tests.bd
EOF
put_file r32e compiler/drive/test_run/exec/core.bd 'fn core() -> u32 { 2 }'
commit_all r32e edit-core
check_select r32e "test_run/exec/core.bd selects scalpel_tests.bd and concurrent_tests.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/scalpel_tests.bd
compiler/drive/test_run/concurrent_tests.bd
EOF

# 33. Editing only compiler/lint/rules/unused/needs.bd selects lint_tests.bd, rules_tests.bd and unused_needs_tests.bd.
init_repo r33
put_file r33 compiler/lint/rules/unused/needs.bd 'fn needs() -> u32 { 1 }'
put_file r33 compiler/lint/lint_tests.bd 'test "l" {}'
put_file r33 compiler/lint/rules_tests.bd 'test "r" {}'
put_file r33 compiler/lint/unused_needs_tests.bd 'test "u" {}'
commit_all r33 base
put_file r33 compiler/lint/rules/unused/needs.bd 'fn needs() -> u32 { 2 }'
commit_all r33 edit
check_select r33 "compiler/lint/rules/unused/needs.bd selects lint, rules and unused_needs tests" HEAD~1 HEAD 0 <<'EOF'
compiler/lint/lint_tests.bd
compiler/lint/rules_tests.bd
compiler/lint/unused_needs_tests.bd
EOF

# 34. Editing cli_guide.bd selects all four guide test suites (eval_dx_tests, new_tests, cli_tests, query_tests); compiler/lint sources select eval_dx_tests; lint test edits stay test-only.
init_repo r34
put_file r34 compiler/drive/cli_guide.bd 'fn guide() -> u32 { 1 }'
put_file r34 compiler/drive/cli/eval_dx_tests.bd 'test "e" {}'
put_file r34 compiler/drive/cli/new_tests.bd 'test "n" {}'
put_file r34 compiler/drive/cli_tests.bd 'test "c" {}'
put_file r34 compiler/drive/read/query_tests.bd 'test "q" {}'
put_file r34 compiler/drive/guide_data.bd 'fn guide_data() -> u32 { 1 }'
put_file r34 compiler/drive/cli_parse_tests.bd 'test "cp" {}'
put_file r34 compiler/lint/rules/unused/fails.bd 'fn fails() -> u32 { 1 }'
put_file r34 compiler/lint/types.bd 'fn types() -> u32 { 1 }'
put_file r34 compiler/lint/lint_tests.bd 'test "l" {}'
put_file r34 compiler/lint/rules_tests.bd 'test "r" {}'
put_file r34 compiler/lint/unused_fails_tests.bd 'test "u" {}'
commit_all r34 base
put_file r34 compiler/drive/cli_guide.bd 'fn guide() -> u32 { 2 }'
commit_all r34 edit-cli-guide
check_select r34 "cli_guide.bd selects eval_dx_tests, new_tests, cli_tests and query_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/cli/eval_dx_tests.bd
compiler/drive/cli/new_tests.bd
compiler/drive/cli_tests.bd
compiler/drive/read/query_tests.bd
EOF
put_file r34 compiler/drive/guide_data.bd 'fn guide_data() -> u32 { 2 }'
commit_all r34 edit-guide-data
check_select r34 "guide_data.bd selects cli_parse_tests and cli_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/cli_parse_tests.bd
compiler/drive/cli_tests.bd
EOF
put_file r34 compiler/lint/rules/unused/fails.bd 'fn fails() -> u32 { 2 }'
commit_all r34 edit-lint-rule
check_select r34 "compiler/lint/rules/unused/fails.bd selects eval_dx, lint, rules and unused_fails tests" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/cli/eval_dx_tests.bd
compiler/lint/lint_tests.bd
compiler/lint/rules_tests.bd
compiler/lint/unused_fails_tests.bd
EOF
put_file r34 compiler/lint/types.bd 'fn types() -> u32 { 2 }'
commit_all r34 edit-lint-source
check_select r34 "compiler/lint/types.bd selects eval_dx and lint tests" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/cli/eval_dx_tests.bd
compiler/lint/lint_tests.bd
EOF
put_file r34 compiler/lint/lint_tests.bd 'test "l" { assert true }'
commit_all r34 edit-lint-test
check_select r34 "compiler/lint/lint_tests.bd test-only edit stays test-only" HEAD~1 HEAD 0 <<'EOF'
compiler/lint/lint_tests.bd
EOF
put_file r34 compiler/lint/rules/unused/fails_tests.bd 'test "f" { assert true }'
commit_all r34 edit-lint-nested-test
check_select r34 "compiler/lint/rules/unused/fails_tests.bd nested test-only edit stays test-only" HEAD~1 HEAD 0 <<'EOF'
compiler/lint/rules/unused/fails_tests.bd
EOF

# 35. Editing core VM files selects their eval suites without pulling in unrelated eval suites.
init_repo r35
put_file r35 compiler/eval/value.bd 'fn value() -> u32 { 1 }'
put_file r35 compiler/eval/interp_seq.bd 'fn interp_seq() -> u32 { 1 }'
put_file r35 compiler/eval/interp.bd 'fn interp() -> u32 { 1 }'
put_file r35 compiler/eval/audit_soundness_vm_tests.bd 'test "a" {}'
put_file r35 compiler/eval/budget_tests.bd 'test "b" {}'
put_file r35 compiler/eval/buf_write_tests.bd 'test "w" {}'
put_file r35 compiler/eval/interp_tests.bd 'test "i" {}'
put_file r35 compiler/eval/interp_edges_tests.bd 'test "e" {}'
put_file r35 compiler/eval/interp_host_tests.bd 'test "h" {}'
put_file r35 compiler/eval/interp_place_tests.bd 'test "p" {}'
put_file r35 compiler/eval/interp_rt_cells_tests.bd 'test "r" {}'
put_file r35 compiler/eval/interp_seq_tests.bd 'test "s" {}'
put_file r35 compiler/eval/consts_tests.bd 'test "c" {}'
put_file r35 compiler/eval/interp_scalar_tests.bd 'test "sc" {}'
put_file r35 compiler/eval/vm_exec_tests.bd 'test "ve" {}'
put_file r35 compiler/eval/interp_seq_bytes_tests.bd 'test "sb" {}'
put_file r35 compiler/eval/interp_seq_place_tests.bd 'test "sp" {}'
put_file r35 compiler/eval/value_view_tests.bd 'test "v" {}'
put_file r35 compiler/eval/vm_fibers_tests.bd 'test "f" {}'
put_file r35 compiler/eval/plan_tests.bd 'test "pl" {}'
commit_all r35 base
put_file r35 compiler/eval/value.bd 'fn value() -> u32 { 2 }'
commit_all r35 edit-value
check_select r35 "compiler/eval/value.bd selects all core VM eval suites but not plan_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/eval/audit_soundness_vm_tests.bd
compiler/eval/budget_tests.bd
compiler/eval/buf_write_tests.bd
compiler/eval/interp_edges_tests.bd
compiler/eval/interp_host_tests.bd
compiler/eval/interp_place_tests.bd
compiler/eval/interp_rt_cells_tests.bd
compiler/eval/interp_seq_bytes_tests.bd
compiler/eval/interp_seq_place_tests.bd
compiler/eval/interp_seq_tests.bd
compiler/eval/interp_tests.bd
compiler/eval/value_view_tests.bd
compiler/eval/vm_fibers_tests.bd
EOF
put_file r35 compiler/eval/interp_seq.bd 'fn interp_seq() -> u32 { 2 }'
commit_all r35 edit-interp-seq
check_select r35 "compiler/eval/interp_seq.bd selects budget, consts, interp, interp_rt_cells, interp_scalar, interp_seq, interp_seq_bytes, interp_seq_place and vm_exec tests" HEAD~1 HEAD 0 <<'EOF'
compiler/eval/budget_tests.bd
compiler/eval/consts_tests.bd
compiler/eval/interp_rt_cells_tests.bd
compiler/eval/interp_scalar_tests.bd
compiler/eval/interp_seq_bytes_tests.bd
compiler/eval/interp_seq_place_tests.bd
compiler/eval/interp_seq_tests.bd
compiler/eval/interp_tests.bd
compiler/eval/vm_exec_tests.bd
EOF
put_file r35 compiler/eval/interp.bd 'fn interp() -> u32 { 2 }'
commit_all r35 edit-interp
check_select r35 "compiler/eval/interp.bd selects budget, interp_edges and interp tests" HEAD~1 HEAD 0 <<'EOF'
compiler/eval/budget_tests.bd
compiler/eval/interp_edges_tests.bd
compiler/eval/interp_tests.bd
EOF
put_file r35 compiler/eval/budget_tests.bd 'test "b" { assert true }'
commit_all r35 edit-budget-test
check_select r35 "compiler/eval/budget_tests.bd test-only edit stays test-only" HEAD~1 HEAD 0 <<'EOF'
compiler/eval/budget_tests.bd
EOF

# 36. compiler/llvm pure subfolder moves still select their root *_tests.bd siblings.
init_repo r36
put_file r36 compiler/llvm/crypto/sha256.bd 'fn sha256() -> u32 { 1 }'
put_file r36 compiler/llvm/crypto/probes.bd 'fn probes() -> u32 { 1 }'
put_file r36 compiler/llvm/ir/consts.bd 'fn consts() -> u32 { 1 }'
put_file r36 compiler/llvm/ir/preamble.bd 'fn preamble() -> u32 { 1 }'
put_file r36 compiler/llvm/objc/block.bd 'fn block() -> u32 { 1 }'
put_file r36 compiler/llvm/abi.bd 'fn abi() -> u32 { 1 }'
put_file r36 compiler/llvm/loop_idioms/patterns.bd 'fn patterns() -> u32 { 1 }'
put_file r36 compiler/llvm/llvm_simd_tests.bd 'test "s" {}'
put_file r36 compiler/llvm/aes_gcm_tests.bd 'test "a" {}'
put_file r36 compiler/llvm/cpu_features_tests.bd 'test "c" {}'
put_file r36 compiler/llvm/crc32_tests.bd 'test "r" {}'
put_file r36 compiler/llvm/sha1_tests.bd 'test "1" {}'
put_file r36 compiler/llvm/sha256_avx2_tests.bd 'test "2" {}'
put_file r36 compiler/llvm/sha512_tests.bd 'test "5" {}'
put_file r36 compiler/llvm/llvm_consts_tests.bd 'test "k" {}'
put_file r36 compiler/llvm/llvm_preamble_tests.bd 'test "p" {}'
put_file r36 compiler/llvm/objc_ir_tests.bd 'test "o" {}'
put_file r36 compiler/llvm/llvm_abi_tests.bd 'test "b" {}'
put_file r36 compiler/llvm/llvm_loop_idiom_tests.bd 'test "l" {}'
commit_all r36 base
put_file r36 compiler/llvm/crypto/sha256.bd 'fn sha256() -> u32 { 2 }'
commit_all r36 edit-crypto-sha256
check_select r36 "llvm move: crypto/sha256.bd selects llvm_simd_tests and sha256_avx2_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_simd_tests.bd
compiler/llvm/sha256_avx2_tests.bd
EOF
put_file r36 compiler/llvm/crypto/probes.bd 'fn probes() -> u32 { 2 }'
commit_all r36 edit-crypto-probes
check_select r36 "llvm move: crypto/probes.bd selects all crypto suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/aes_gcm_tests.bd
compiler/llvm/cpu_features_tests.bd
compiler/llvm/crc32_tests.bd
compiler/llvm/llvm_simd_tests.bd
compiler/llvm/sha1_tests.bd
compiler/llvm/sha256_avx2_tests.bd
compiler/llvm/sha512_tests.bd
EOF
put_file r36 compiler/llvm/ir/consts.bd 'fn consts() -> u32 { 2 }'
commit_all r36 edit-ir-consts
check_select r36 "llvm move: ir/consts.bd selects llvm_consts_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_consts_tests.bd
EOF
put_file r36 compiler/llvm/ir/preamble.bd 'fn preamble() -> u32 { 2 }'
commit_all r36 edit-ir-preamble
check_select r36 "llvm move: ir/preamble.bd selects llvm_preamble_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_preamble_tests.bd
EOF
put_file r36 compiler/llvm/objc/block.bd 'fn block() -> u32 { 2 }'
commit_all r36 edit-objc-block
check_select r36 "llvm move: objc/block.bd selects objc_ir_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/objc_ir_tests.bd
EOF
put_file r36 compiler/llvm/abi.bd 'fn abi() -> u32 { 2 }'
commit_all r36 edit-abi
check_select r36 "llvm move: abi.bd selects llvm_abi_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_abi_tests.bd
EOF
put_file r36 compiler/llvm/loop_idioms/patterns.bd 'fn patterns() -> u32 { 2 }'
commit_all r36 edit-loop-idioms-patterns
check_select r36 "llvm move: loop_idioms/patterns.bd selects singular llvm_loop_idiom_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_loop_idiom_tests.bd
EOF

# 37. compiler/llvm subfolder moves map onto their package-root suites, nested test files
#     stay direct-only, and the folded parent/leaf fallback stays scoped to compiler/llvm.
init_repo r37
put_file r37 compiler/llvm/glue/ownership.bd 'fn ownership() -> u32 { 1 }'
put_file r37 compiler/llvm/glue/tags.bd 'fn tags() -> u32 { 1 }'
put_file r37 compiler/llvm/llvm_type_glue/enums_closures_runtime.bd 'fn enums_closures_runtime() -> u32 { 1 }'
put_file r37 compiler/llvm/ir/unit_consts.bd 'fn unit_consts() -> u32 { 1 }'
put_file r37 compiler/llvm/body/ops.bd 'fn ops() -> u32 { 1 }'
put_file r37 compiler/llvm/body/place_ops.bd 'fn place_ops() -> u32 { 1 }'
put_file r37 compiler/llvm/body/wide_mul.bd 'fn wide_mul() -> u32 { 1 }'
put_file r37 compiler/llvm/ffi/cresults.bd 'fn cresults() -> u32 { 1 }'
put_file r37 compiler/llvm/runtime/sub/thing.bd 'fn thing() -> u32 { 1 }'
put_file r37 compiler/llvm/runtime/sub/package.bd 'package compiler.llvm.runtime.sub'
put_file r37 compiler/llvm/ffi/trampoline_emit.bd 'fn trampoline_emit() -> u32 { 1 }'
put_file r37 compiler/llvm/ffi/cdylib_embed.bd 'fn cdylib_embed() -> u32 { 1 }'
put_file r37 compiler/llvm/buf/resize.bd 'fn resize() -> u32 { 1 }'
put_file r37 compiler/llvm/llvm_unit_entry.bd 'fn unit_entry() -> u32 { 1 }'
put_file r37 compiler/llvm/llvm_unit_input/verify.bd 'fn verify() -> u32 { 1 }'
put_file r37 compiler/llvm/runtime/freestanding.bd 'fn freestanding() -> u32 { 1 }'
put_file r37 compiler/llvm/runtime/wasm.bd 'fn wasm() -> u32 { 1 }'
put_file r37 compiler/llvm/runtime/libc.bd 'fn libc() -> u32 { 1 }'
put_file r37 compiler/llvm/runtime/sigs.bd 'fn sigs() -> u32 { 1 }'
put_file r37 compiler/llvm/llvm_rt_views.bd 'fn views() -> u32 { 1 }'
put_file r37 compiler/llvm/llvm_rt_prelude.bd 'fn prelude() -> u32 { 1 }'
put_file r37 compiler/llvm/llvm_rt_glue.bd 'fn runtime_ops() -> u32 { 1 }'
put_file r37 compiler/llvm/llvm_crash_unwind.bd 'fn crash_unwind() -> u32 { 1 }'
put_file r37 compiler/llvm/runtime/export_frame.bd 'fn export_frame() -> u32 { 1 }'
put_file r37 compiler/llvm/objc/block.bd 'fn block() -> u32 { 1 }'
put_file r37 compiler/llvm/objc/try.bd 'fn objc_try() -> u32 { 1 }'
put_file r37 compiler/llvm/ffi/trampoline.bd 'fn trampoline() -> u32 { 1 }'
put_file r37 compiler/llvm/unit/export.bd 'fn export() -> u32 { 1 }'
put_file r37 compiler/llvm/objc/objc_extra_tests.bd 'test "objc" {}'
put_file r37 compiler/llvm/tests.bd 'test "root" {}'
put_file r37 compiler/llvm/buf/tests.bd 'test "buf" {}'
put_file r37 compiler/llvm/buf/foo_test.bd 'test "foo" {}'
put_file r37 compiler/llvm/buf/foo_spec.bd 'test "foospec" {}'
put_file r37 compiler/llvm/runtime/sub_thing_tests.bd 'test "subthing" {}'
put_file r37 compiler/foo/bar/baz.bd 'fn baz() -> u32 { 1 }'
put_file r37 compiler/foo/foo_baz_tests.bd 'test "baz" {}'
put_file r37 compiler/llvm/aes_gcm_tests.bd 'test "a" {}'
put_file r37 compiler/llvm/carry_arith_tests.bd 'test "b" {}'
put_file r37 compiler/llvm/cdylib_trap_abi_tests.bd 'test "c" {}'
put_file r37 compiler/llvm/cp2_backend_tests.bd 'test "d" {}'
put_file r37 compiler/llvm/cpu_features_tests.bd 'test "e" {}'
put_file r37 compiler/llvm/crash_trace_tests.bd 'test "f" {}'
put_file r37 compiler/llvm/crc32_tests.bd 'test "g" {}'
put_file r37 compiler/llvm/ffi_callback_tests.bd 'test "h" {}'
put_file r37 compiler/llvm/ffi_sink_tests.bd 'test "i" {}'
put_file r37 compiler/llvm/llvm_body_tests.bd 'test "j" {}'
put_file r37 compiler/llvm/llvm_buf_check_tests.bd 'test "j1" {}'
put_file r37 compiler/llvm/llvm_buf_emplace_tests.bd 'test "j2" {}'
put_file r37 compiler/llvm/llvm_buf_fill_tests.bd 'test "j3" {}'
put_file r37 compiler/llvm/buf_separate_storage_tests.bd 'test "j3b" {}'
put_file r37 compiler/llvm/library_trap_firewall_tests.bd 'test "j3c" {}'
put_file r37 compiler/llvm/llvm_mutex_unwind_tests.bd 'test "j3d" {}'
put_file r37 compiler/llvm/llvm_wasm32_gep_tests.bd 'test "j4" {}'
put_file r37 compiler/llvm/llvm_wasm32_tests.bd 'test "j5" {}'
put_file r37 compiler/llvm/llvm_wasm_rt_tests.bd 'test "j6" {}'
put_file r37 compiler/llvm/llvm_cargs_tests.bd 'test "k" {}'
put_file r37 compiler/llvm/llvm_const_index_tests.bd 'test "l" {}'
put_file r37 compiler/llvm/llvm_consts_tests.bd 'test "m" {}'
put_file r37 compiler/llvm/llvm_drop_drain_tests.bd 'test "n" {}'
put_file r37 compiler/llvm/llvm_enum_drop_tests.bd 'test "o" {}'
put_file r37 compiler/llvm/llvm_fn_emit_tests.bd 'test "p" {}'
put_file r37 compiler/llvm/llvm_glue_index_tests.bd 'test "q" {}'
put_file r37 compiler/llvm/llvm_hot_unwind_tests.bd 'test "r" {}'
put_file r37 compiler/llvm/llvm_frame_bounds_tests.bd 'test "s0" {}'
put_file r37 compiler/llvm/llvm_rc_tests.bd 'test "s" {}'
put_file r37 compiler/llvm/llvm_rt_region_tests.bd 'test "t" {}'
put_file r37 compiler/llvm/llvm_rt_sigs_tests.bd 'test "u" {}'
put_file r37 compiler/llvm/llvm_rt_views_tests.bd 'test "v" {}'
put_file r37 compiler/llvm/llvm_runtime_c_tests.bd 'test "w" {}'
put_file r37 compiler/llvm/llvm_str_byte_tests.bd 'test "x" {}'
put_file r37 compiler/llvm/llvm_str_push_tests.bd 'test "y" {}'
put_file r37 compiler/llvm/llvm_trampoline_tests.bd 'test "z" {}'
put_file r37 compiler/llvm/llvm_traps_tests.bd 'test "aa" {}'
put_file r37 compiler/llvm/llvm_type_glue_tests.bd 'test "ab" {}'
put_file r37 compiler/llvm/llvm_unit_entry_tests.bd 'test "ac" {}'
put_file r37 compiler/llvm/llvm_unit_keys_tests.bd 'test "ad" {}'
put_file r37 compiler/llvm/llvm_unit_rt_tests.bd 'test "ae" {}'
put_file r37 compiler/llvm/llvm_unit_tests.bd 'test "af" {}'
put_file r37 compiler/llvm/llvm_unit_unwind_tests.bd 'test "ag" {}'
put_file r37 compiler/llvm/mul_wide_tests.bd 'test "ah" {}'
put_file r37 compiler/llvm/objc_ir_tests.bd 'test "ai" {}'
put_file r37 compiler/llvm/sha1_tests.bd 'test "aj" {}'
put_file r37 compiler/llvm/sha512_tests.bd 'test "ak" {}'
put_file r37 compiler/llvm/stack_cap_unwind_tests.bd 'test "al" {}'
commit_all r37 base
put_file r37 compiler/llvm/glue/ownership.bd 'fn ownership() -> u32 { 2 }'
commit_all r37 edit-glue-ownership
check_select r37 "llvm move: glue/ownership.bd selects rc, enum-drop, type-glue, and glue-index suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_enum_drop_tests.bd
compiler/llvm/llvm_glue_index_tests.bd
compiler/llvm/llvm_rc_tests.bd
compiler/llvm/llvm_type_glue_tests.bd
EOF
put_file r37 compiler/llvm/glue/tags.bd 'fn tags() -> u32 { 2 }'
commit_all r37 edit-glue-tags
check_select r37 "llvm move: glue/tags.bd selects type-glue, unit-rt, and unit-keys suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_type_glue_tests.bd
compiler/llvm/llvm_unit_keys_tests.bd
compiler/llvm/llvm_unit_rt_tests.bd
EOF
put_file r37 compiler/llvm/llvm_type_glue/enums_closures_runtime.bd 'fn enums_closures_runtime() -> u32 { 2 }'
commit_all r37 edit-glue-enums-closures
check_select r37 "llvm move: llvm_type_glue/enums_closures_runtime.bd selects type-glue, drop-drain, and frame-bounds suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_drop_drain_tests.bd
compiler/llvm/llvm_frame_bounds_tests.bd
compiler/llvm/llvm_type_glue_tests.bd
EOF
put_file r37 compiler/llvm/ir/unit_consts.bd 'fn unit_consts() -> u32 { 2 }'
commit_all r37 edit-ir-unit-consts
check_select r37 "llvm move: ir/unit_consts.bd selects consts and unit-rt suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_consts_tests.bd
compiler/llvm/llvm_unit_rt_tests.bd
EOF
put_file r37 compiler/llvm/body/ops.bd 'fn ops() -> u32 { 2 }'
commit_all r37 edit-body-ops
check_select r37 "llvm move: body/ops.bd selects fn-emit and body suites (body via ancestor walk)" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_body_tests.bd
compiler/llvm/llvm_fn_emit_tests.bd
EOF
put_file r37 compiler/llvm/body/place_ops.bd 'fn place_ops() -> u32 { 2 }'
commit_all r37 edit-body-place-ops
check_select r37 "llvm move: body/place_ops.bd selects cp2 backend and body suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/cp2_backend_tests.bd
compiler/llvm/llvm_body_tests.bd
EOF
put_file r37 compiler/llvm/body/wide_mul.bd 'fn wide_mul() -> u32 { 2 }'
commit_all r37 edit-body-wide-mul
check_select r37 "llvm move: body/wide_mul.bd selects mul-wide and body suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_body_tests.bd
compiler/llvm/mul_wide_tests.bd
EOF
put_file r37 compiler/llvm/ffi/cresults.bd 'fn cresults() -> u32 { 2 }'
commit_all r37 edit-ffi-cresults
check_select r37 "llvm move: ffi/cresults.bd selects cargs suite" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_cargs_tests.bd
EOF
put_file r37 compiler/llvm/ffi/trampoline_emit.bd 'fn trampoline_emit() -> u32 { 2 }'
commit_all r37 edit-ffi-trampoline-emit
check_select r37 "llvm move: ffi/trampoline_emit.bd selects trampoline and ffi callback suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/ffi_callback_tests.bd
compiler/llvm/llvm_trampoline_tests.bd
EOF
put_file r37 compiler/llvm/ffi/cdylib_embed.bd 'fn cdylib_embed() -> u32 { 2 }'
commit_all r37 edit-ffi-cdylib-embed
check_select r37 "llvm move: ffi/cdylib_embed.bd selects cdylib trap abi and library trap firewall suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/cdylib_trap_abi_tests.bd
compiler/llvm/library_trap_firewall_tests.bd
EOF
put_file r37 compiler/llvm/buf/resize.bd 'fn resize() -> u32 { 2 }'
commit_all r37 edit-buf-resize
check_select r37 "llvm move: buf/resize.bd selects all buf suites and buf/tests.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/buf/tests.bd
compiler/llvm/buf_separate_storage_tests.bd
compiler/llvm/llvm_buf_check_tests.bd
compiler/llvm/llvm_buf_emplace_tests.bd
compiler/llvm/llvm_buf_fill_tests.bd
EOF
put_file r37 compiler/llvm/llvm_unit_entry.bd 'fn unit_entry() -> u32 { 2 }'
commit_all r37 edit-llvm-unit-entry
check_select r37 "llvm move: llvm_unit_entry.bd selects unit-entry suite and root tests via pick_stem and dir fallback" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_unit_entry_tests.bd
compiler/llvm/tests.bd
EOF
put_file r37 compiler/llvm/llvm_unit_input/verify.bd 'fn verify() -> u32 { 2 }'
commit_all r37 edit-unit-verify
check_select r37 "llvm move: llvm_unit_input/verify.bd selects unit-keys suite" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_unit_keys_tests.bd
EOF
put_file r37 compiler/llvm/runtime/wasm.bd 'fn wasm() -> u32 { 2 }'
commit_all r37 edit-runtime-wasm
check_select r37 "llvm move: runtime/wasm.bd selects wasm rt and wasm32 suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_wasm32_gep_tests.bd
compiler/llvm/llvm_wasm32_tests.bd
compiler/llvm/llvm_wasm_rt_tests.bd
EOF
put_file r37 compiler/llvm/runtime/freestanding.bd 'fn freestanding() -> u32 { 2 }'
commit_all r37 edit-runtime-freestanding
check_select r37 "llvm move: runtime/freestanding.bd selects wasm rt and wasm32 suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_wasm32_gep_tests.bd
compiler/llvm/llvm_wasm32_tests.bd
compiler/llvm/llvm_wasm_rt_tests.bd
EOF
put_file r37 compiler/llvm/runtime/libc.bd 'fn libc() -> u32 { 2 }'
commit_all r37 edit-runtime-libc
check_select r37 "llvm move: runtime/libc.bd selects runtime-c suite" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_runtime_c_tests.bd
EOF
put_file r37 compiler/llvm/runtime/sigs.bd 'fn sigs() -> u32 { 2 }'
commit_all r37 edit-runtime-sigs
check_select r37 "llvm move: runtime/sigs.bd selects rt-sigs suite" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_rt_sigs_tests.bd
EOF
put_file r37 compiler/llvm/llvm_rt_views.bd 'fn views() -> u32 { 2 }'
commit_all r37 edit-runtime-views
check_select r37 "llvm move: llvm_rt_views.bd selects rt-views, str, and rt-region suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_rt_region_tests.bd
compiler/llvm/llvm_rt_views_tests.bd
compiler/llvm/llvm_str_byte_tests.bd
compiler/llvm/llvm_str_push_tests.bd
compiler/llvm/tests.bd
EOF
put_file r37 compiler/llvm/llvm_rt_prelude.bd 'fn prelude() -> u32 { 2 }'
commit_all r37 edit-runtime-prelude
check_select r37 "llvm move: llvm_rt_prelude.bd selects traps, fn-emit, unit-rt, and rt-region suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_fn_emit_tests.bd
compiler/llvm/llvm_rt_region_tests.bd
compiler/llvm/llvm_traps_tests.bd
compiler/llvm/llvm_unit_rt_tests.bd
compiler/llvm/tests.bd
EOF
put_file r37 compiler/llvm/llvm_rt_glue.bd 'fn runtime_ops() -> u32 { 2 }'
commit_all r37 edit-runtime-ops
check_select r37 "llvm move: llvm_rt_glue.bd selects type-glue, rt-views, str-byte, and str-push suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_rt_views_tests.bd
compiler/llvm/llvm_str_byte_tests.bd
compiler/llvm/llvm_str_push_tests.bd
compiler/llvm/llvm_type_glue_tests.bd
compiler/llvm/tests.bd
EOF
put_file r37 compiler/llvm/llvm_crash_unwind.bd 'fn crash_unwind() -> u32 { 2 }'
commit_all r37 edit-llvm-crash-unwind
check_select r37 "llvm move: llvm_crash_unwind.bd selects unwind, unit-rt, crash, stack-cap, hot-unwind, and mutex-unwind suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/crash_trace_tests.bd
compiler/llvm/llvm_hot_unwind_tests.bd
compiler/llvm/llvm_mutex_unwind_tests.bd
compiler/llvm/llvm_unit_rt_tests.bd
compiler/llvm/llvm_unit_unwind_tests.bd
compiler/llvm/stack_cap_unwind_tests.bd
compiler/llvm/tests.bd
EOF
put_file r37 compiler/llvm/runtime/export_frame.bd 'fn export_frame() -> u32 { 2 }'
commit_all r37 edit-runtime-export-frame
check_select r37 "llvm move: runtime/export_frame.bd selects unwind, unit-rt, crash, stack-cap, hot-unwind, and mutex-unwind suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/crash_trace_tests.bd
compiler/llvm/llvm_hot_unwind_tests.bd
compiler/llvm/llvm_mutex_unwind_tests.bd
compiler/llvm/llvm_unit_rt_tests.bd
compiler/llvm/llvm_unit_unwind_tests.bd
compiler/llvm/stack_cap_unwind_tests.bd
EOF
put_file r37 compiler/llvm/objc/block.bd 'fn block() -> u32 { 2 }'
commit_all r37 edit-objc-block
check_select r37 "llvm objc block selects objc-ir and ffi-callback suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/ffi_callback_tests.bd
compiler/llvm/objc_ir_tests.bd
EOF
put_file r37 compiler/llvm/objc/try.bd 'fn objc_try() -> u32 { 2 }'
commit_all r37 edit-objc-try
check_select r37 "llvm objc try selects only objc-ir suite" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/objc_ir_tests.bd
EOF
put_file r37 compiler/llvm/ffi/trampoline.bd 'fn trampoline() -> u32 { 2 }'
commit_all r37 edit-ffi-trampoline
check_select r37 "llvm ffi trampoline selects ffi-callback and trampoline suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/ffi_callback_tests.bd
compiler/llvm/llvm_trampoline_tests.bd
EOF
put_file r37 compiler/llvm/unit/export.bd 'fn export() -> u32 { 2 }'
commit_all r37 edit-unit-export
check_select r37 "llvm unit export selects ffi-callback and unit suites via ancestor fold" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/ffi_callback_tests.bd
compiler/llvm/llvm_unit_tests.bd
EOF
put_file r37 compiler/llvm/objc/objc_extra_tests.bd 'test "objc2" {}'
commit_all r37 edit-nested-llvm-test
check_select r37 "llvm nested test file edit stays direct-only" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/objc/objc_extra_tests.bd
EOF
put_file r37 compiler/llvm/tests.bd 'test "root2" {}'
commit_all r37 edit-llvm-root-tests
check_select r37 "llvm root tests.bd edit stays direct-only" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/tests.bd
EOF
put_file r37 compiler/llvm/buf/tests.bd 'test "buf2" {}'
commit_all r37 edit-llvm-buf-tests
check_select r37 "llvm buf/tests.bd edit stays direct-only" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/buf/tests.bd
EOF
put_file r37 compiler/llvm/buf/foo_test.bd 'test "foo2" {}'
commit_all r37 edit-llvm-buf-foo-test
check_select r37 "llvm buf/foo_test.bd edit stays direct-only" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/buf/foo_test.bd
EOF
put_file r37 compiler/llvm/buf/foo_spec.bd 'test "foospec2" {}'
commit_all r37 edit-llvm-buf-foo-spec
check_select r37 "llvm buf/foo_spec.bd edit stays direct-only" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/buf/foo_spec.bd
EOF
put_file r37 compiler/llvm/runtime/sub/thing.bd 'fn thing() -> u32 { 2 }'
commit_all r37 edit-llvm-nested-package
check_select r37 "llvm nested package.bd stops the ancestor walk" HEAD~1 HEAD 0 <<'EOF'
EOF
put_file r37 compiler/foo/bar/baz.bd 'fn baz() -> u32 { 2 }'
commit_all r37 edit-non-llvm-nested
check_select r37 "non-llvm folder does not invoke parent_base_leaf fold" HEAD~1 HEAD 0 <<'EOF'
EOF

# 38. Live drift guard: every compiler/eval/ test file referencing a top-level symbol
# defined in compiler/eval/interp_seq.bd is selected when interp_seq.bd changes.
r38_awk='
  {
    sub(/\r$/, "")
    while (sub(/^@[A-Za-z_][A-Za-z0-9_.]*(\([^)]*\))?[ \t]+/, "")) {}
    if (/^(pub|priv)[ \t]+/) sub(/^(pub|priv)[ \t]+/, "")
    if (/^(fn|struct|enum|const)[ \t]+/) {
      sub(/^(fn|struct|enum|const)[ \t]+/, "")
      if (match($0, /^[A-Za-z_][A-Za-z0-9_]*/)) print substr($0, RSTART, RLENGTH)
    }
  }
'
live_seq=$repo/compiler/eval/interp_seq.bd
if [ ! -f "$live_seq" ]; then
  printf 'FAIL: live drift guard missing compiler/eval/interp_seq.bd\n' >&2
  fail=$((fail + 1))
else
  r38_rc=0
  LC_ALL=C awk "$r38_awk" "$live_seq" > "$tmp/r38.syms.raw" || r38_rc=$?
  if [ "$r38_rc" -ne 0 ]; then
    printf 'FAIL: live drift guard awk symbol extraction failed on compiler/eval/interp_seq.bd (exit %s)\n' "$r38_rc" >&2
    fail=$((fail + 1))
  elif ! LC_ALL=C sort -u "$tmp/r38.syms.raw" > "$tmp/r38.syms"; then
    printf 'FAIL: live drift guard failed to sort extracted symbols from compiler/eval/interp_seq.bd\n' >&2
    fail=$((fail + 1))
  elif [ ! -s "$tmp/r38.syms" ]; then
    printf 'FAIL: live drift guard extracted no symbols from compiler/eval/interp_seq.bd\n' >&2
    fail=$((fail + 1))
  elif ! grep -qxF 'seq_index' "$tmp/r38.syms"; then
    printf 'FAIL: live drift guard extracted symbols missing seq_index from compiler/eval/interp_seq.bd\n' >&2
    fail=$((fail + 1))
  else
    r38_rc=0
    find "$repo/compiler/eval" -type f \( -name '*_tests.bd' -o -name '*_test.bd' -o -name '*_spec.bd' -o -name 'tests.bd' \) ! -name 'interp_test.bd' > "$tmp/r38.files.raw" || r38_rc=$?
    if [ "$r38_rc" -ne 0 ]; then
      printf 'FAIL: live drift guard find failed under compiler/eval (exit %s)\n' "$r38_rc" >&2
      fail=$((fail + 1))
    elif ! LC_ALL=C sort "$tmp/r38.files.raw" > "$tmp/r38.files"; then
      printf 'FAIL: live drift guard failed to sort compiler/eval test file list\n' >&2
      fail=$((fail + 1))
    elif [ ! -s "$tmp/r38.files" ]; then
      printf 'FAIL: live drift guard found no compiler/eval test files\n' >&2
      fail=$((fail + 1))
    else
      r38_rc=0
      R38_PREFIX="$repo/" find "$repo/compiler/eval" -type f \( -name '*_tests.bd' -o -name '*_test.bd' -o -name '*_spec.bd' -o -name 'tests.bd' \) ! -name 'interp_test.bd' -exec awk '
        BEGIN { prefix = ENVIRON["R38_PREFIX"] }
        FNR == NR { syms[$0] = 1; next }
        {
          if (FILENAME in seen) next
          line = $0
          sub(/^[ \t]+/, "", line)
          if (line ~ /^\/\//) next
          n = split(line, toks, /[^A-Za-z0-9_]+/)
          for (i = 1; i <= n; i++) {
            if (toks[i] in syms) {
              print substr(FILENAME, length(prefix) + 1)
              seen[FILENAME] = 1
              next
            }
          }
        }
      ' "$tmp/r38.syms" {} + > "$tmp/r38.callers.raw" || r38_rc=$?
      if [ "$r38_rc" -ne 0 ]; then
        printf 'FAIL: live drift guard awk caller scan failed under compiler/eval (exit %s)\n' "$r38_rc" >&2
        fail=$((fail + 1))
      elif ! LC_ALL=C sort -u "$tmp/r38.callers.raw" > "$tmp/r38.callers"; then
        printf 'FAIL: live drift guard failed to sort compiler/eval test callers\n' >&2
        fail=$((fail + 1))
      elif [ ! -s "$tmp/r38.callers" ]; then
        printf 'FAIL: live drift guard found no compiler/eval test callers of compiler/eval/interp_seq.bd\n' >&2
        fail=$((fail + 1))
      else
      init_repo r38
      mkdir -p "$tmp/r38/compiler/eval"
      put_file r38 compiler/eval/interp_seq.bd 'fn interp_seq() -> u32 { 1 }'
      while IFS= read -r tf; do
        rel=${tf#"$repo/"}
        put_file r38 "$rel" 'test "t" {}'
      done < "$tmp/r38.files"
      commit_all r38 base
      put_file r38 compiler/eval/interp_seq.bd 'pub fn interp_seq() -> u32 { 2 }'
      commit_all r38 edit-interp-seq
      rc=0
      (CDPATH='' cd -- "$tmp/r38" && "$test_sh" "$script" HEAD~1 HEAD) > "$tmp/r38.selected" 2> "$tmp/r38.err" || rc=$?
      LC_ALL=C sort -u "$tmp/r38.selected" > "$tmp/r38.selected.sorted"
      comm_rc=0
      comm -23 "$tmp/r38.callers" "$tmp/r38.selected.sorted" > "$tmp/r38.missing" || comm_rc=$?
      if [ "$rc" -ne 0 ]; then
        printf 'FAIL live drift guard: selector exit %s, want 0\n' "$rc" >&2
        sed 's/^/    /' "$tmp/r38.err" >&2
        fail=$((fail + 1))
      elif [ "$comm_rc" -ne 0 ]; then
        printf 'FAIL live drift guard: comm failed comparing callers against selected tests (exit %s)\n' "$comm_rc" >&2
        fail=$((fail + 1))
      elif [ -s "$tmp/r38.missing" ]; then
        printf 'FAIL live drift guard: compiler/eval/interp_seq.bd change misses referencing eval tests:\n' >&2
        sed 's/^/    /' "$tmp/r38.missing" >&2
        fail=$((fail + 1))
      else
        printf 'ok   live drift guard selects every compiler/eval test referencing compiler/eval/interp_seq.bd\n'
        pass=$((pass + 1))
      fi
      fi
    fi
  fi
fi

# 38b. Attribute-stripping unit check for the live drift guard symbol extractor.
cat > "$tmp/r38_attr_unit.bd" <<'EOF'
@inline pub fn f_inline() {}
@cfg(foo) @inline priv fn f_multi() {}
@align(16) pub struct S_attr {}
fn f_bare() {}
// @inline pub fn f_comment() {}
pub const C_plain: u64 = 1
EOF
r38_unit_rc=0
LC_ALL=C awk "$r38_awk" "$tmp/r38_attr_unit.bd" > "$tmp/r38.unit.raw" || r38_unit_rc=$?
if [ "$r38_unit_rc" -ne 0 ]; then
  printf 'FAIL: live drift guard attribute unit awk extraction failed (exit %s)\n' "$r38_unit_rc" >&2
  fail=$((fail + 1))
elif ! LC_ALL=C sort -u "$tmp/r38.unit.raw" > "$tmp/r38.unit.syms"; then
  printf 'FAIL: live drift guard attribute unit failed to sort extracted symbols\n' >&2
  fail=$((fail + 1))
else
  cat > "$tmp/r38.unit.want" <<'EOF'
C_plain
S_attr
f_bare
f_inline
f_multi
EOF
  if cmp -s "$tmp/r38.unit.syms" "$tmp/r38.unit.want"; then
    printf 'ok   live drift guard attribute unit strips leading attributes and keywords\n'
    pass=$((pass + 1))
  else
    printf 'FAIL: live drift guard attribute unit symbol mismatch\n' >&2
    sed 's/^/    /' "$tmp/r38.unit.syms" >&2
    fail=$((fail + 1))
  fi
fi

# 39. Exempt production interp_test.bd is not treated as a test or host caller;
# editing it selects its *_tests sibling.
init_repo r39
put_file r39 compiler/eval/interp.bd 'fn interp() -> u32 { 1 }'
put_file r39 compiler/eval/interp_tests.bd 'test "i" {}'
put_file r39 compiler/eval/budget_tests.bd 'test "b" {}'
put_file r39 compiler/eval/interp_edges_tests.bd 'test "e" {}'
put_file r39 compiler/eval/interp_test.bd 'priv fn drive_copy_std(dir: str) {}
fn interp_test() -> u32 { drive_copy_std("d")? 1 }'
put_file r39 compiler/eval/interp_test_tests.bd 'test "t" {}'
commit_all r39 base
put_file r39 compiler/eval/interp_test.bd 'priv fn drive_copy_std(dir: str) {}
fn interp_test() -> u32 { drive_copy_std("d")? 2 }'
commit_all r39 edit
check_select r39 "interp_test.bd edit selects interp_test_tests.bd only" HEAD~1 HEAD 0 <<'EOF'
compiler/eval/interp_test_tests.bd
EOF
put_file r39 compiler/eval/interp.bd 'fn interp() -> u32 { 2 }'
commit_all r39 edit-interp
check_select r39 "interp.bd edit never emits exempt interp_test.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/eval/budget_tests.bd
compiler/eval/interp_edges_tests.bd
compiler/eval/interp_tests.bd
EOF
put_file r39 compiler/eval/interp.bd 'fn interp() -> u32 { 3 }'
put_file r39 compiler/eval/interp_test.bd 'priv fn drive_copy_std(dir: str) {}
fn interp_test() -> u32 { drive_copy_std("d")? 3 }'
commit_all r39 edit-interp-with-test
check_select r39 "interp.bd with interp_test.bd edit never emits exempt interp_test.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/eval/budget_tests.bd
compiler/eval/interp_edges_tests.bd
compiler/eval/interp_test_tests.bd
compiler/eval/interp_tests.bd
EOF

# 40. Live manifest maps compiler/lint/rules/landmines.bd and pkg/verify/**/*.bd
# to compiler/lint/fake_test_tests.bd.
init_repo r40
put_file r40 tools/ci-host-test-inputs.tsv "$(cat "$repo/tools/ci-host-test-inputs.tsv")"
put_file r40 compiler/lint/fake_test_tests.bd 'test "f" {}'
put_file r40 compiler/lint/rules/landmines.bd 'fn landmines() -> u32 { 1 }'
put_file r40 pkg/verify/checks.bd 'fn checks() -> u32 { 1 }'
put_file r40 pkg/verify/sub/checks.bd 'fn nested_checks() -> u32 { 1 }'
commit_all r40 base
put_file r40 compiler/lint/rules/landmines.bd 'fn landmines() -> u32 { 2 }'
commit_all r40 edit-landmines
check_select r40 "host manifest: landmines.bd selects fake_test_tests.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/lint/fake_test_tests.bd
EOF
put_file r40 pkg/verify/checks.bd 'fn checks() -> u32 { 2 }'
commit_all r40 edit-verify-checks
check_select r40 "host manifest: pkg/verify/**/*.bd selects fake_test_tests.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/lint/fake_test_tests.bd
EOF
put_file r40 pkg/verify/sub/checks.bd 'fn nested_checks() -> u32 { 2 }'
commit_all r40 edit-verify-nested-checks
check_select r40 "host manifest: pkg/verify/**/*.bd matches nested subdirectories" HEAD~1 HEAD 0 <<'EOF'
compiler/lint/fake_test_tests.bd
EOF

# 41. LLVM frame-bounds production file edits select llvm_frame_bounds_tests.bd.
init_repo r41
put_file r41 compiler/llvm/llvm_frame_bounds_tests.bd 'test "fb" {}'
put_file r41 compiler/llvm/llvm_fn_emit_tests.bd 'test "fe" {}'
put_file r41 compiler/codegen/layout_tests.bd 'test "l" {}'
put_file r41 compiler/codegen/layout.bd 'fn layout() -> u32 { 1 }'
put_file r41 compiler/check/sig/type.bd 'fn type() -> u32 { 1 }'
put_file r41 compiler/asm/native/abi.bd 'fn abi() -> u32 { 1 }'
put_file r41 compiler/asm/native/frame.bd 'fn frame() -> u32 { 1 }'
put_file r41 compiler/asm/native/ffi.bd 'fn ffi() -> u32 { 1 }'
put_file r41 compiler/llvm/body/fn_emit.bd 'fn fn_emit() -> u32 { 1 }'
put_file r41 compiler/llvm/body/values.bd 'fn values() -> u32 { 1 }'
commit_all r41 base
for r41_path in \
  compiler/codegen/layout.bd \
  compiler/check/sig/type.bd \
  compiler/asm/native/abi.bd \
  compiler/asm/native/frame.bd \
  compiler/asm/native/ffi.bd \
  compiler/llvm/body/fn_emit.bd \
  compiler/llvm/body/values.bd
do
  put_file r41 "$r41_path" 'fn changed() -> u32 { 2 }'
  commit_all r41 "edit-$r41_path"
  case $r41_path in
    compiler/codegen/layout.bd)
      check_select r41 "llvm frame bounds: $r41_path selects layout and bounds suites" HEAD~1 HEAD 0 <<'EOF'
compiler/codegen/layout_tests.bd
compiler/llvm/llvm_frame_bounds_tests.bd
EOF
      ;;
    compiler/llvm/body/fn_emit.bd)
      check_select r41 "llvm frame bounds: $r41_path selects fn_emit and bounds suites" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_fn_emit_tests.bd
compiler/llvm/llvm_frame_bounds_tests.bd
EOF
      ;;
    *)
      check_select r41 "llvm frame bounds: $r41_path selects bounds suite" HEAD~1 HEAD 0 <<'EOF'
compiler/llvm/llvm_frame_bounds_tests.bd
EOF
      ;;
  esac
done

# 42. pkg/verify/conc.bd selects conc_models_tests.bd and the package-root
# verify_tests.bd; unrelated pkg/verify files do not select conc_models_tests.bd.
init_repo r42
put_file r42 pkg/verify/conc_models_tests.bd 'test "cm" {}'
put_file r42 pkg/verify/verify_tests.bd 'test "v" {}'
put_file r42 pkg/verify/conc.bd 'fn conc() -> u32 { 1 }'
put_file r42 pkg/verify/other.bd 'fn other() -> u32 { 1 }'
commit_all r42 base
put_file r42 pkg/verify/conc.bd 'fn conc() -> u32 { 2 }'
commit_all r42 edit-conc
check_select r42 "conc.bd selects conc_models_tests.bd and package-root verify_tests.bd" HEAD~1 HEAD 0 <<'EOF'
pkg/verify/conc_models_tests.bd
pkg/verify/verify_tests.bd
EOF
put_file r42 pkg/verify/other.bd 'fn other() -> u32 { 2 }'
commit_all r42 edit-other
check_select r42 "unrelated pkg/verify file does not select conc_models_tests.bd" HEAD~1 HEAD 0 <<'EOF'
pkg/verify/verify_tests.bd
EOF

# 42b. Editing each scalpel subject selects scalpel_tests.bd without suppressing sibling tests;
# the guide arm keeps its targets; unrelated compiler/drive files do not select scalpel_tests.bd.
init_repo r44
put_file r44 compiler/drive/scalpel_tests.bd 'test "s" {}'
put_file r44 compiler/drive/lint/cache_tests.bd 'test "c" {}'
put_file r44 compiler/drive/lint/lint_tests.bd 'test "l" {}'
put_file r44 compiler/drive/cli_tests.bd 'test "cli" {}'
put_file r44 compiler/drive/other_tests.bd 'test "o" {}'
put_file r44 compiler/drive/scalpel_cli.bd 'fn scalpel_cli() -> u32 { 1 }'
put_file r44 compiler/drive/terminal.bd 'fn terminal() -> u32 { 1 }'
put_file r44 compiler/drive/test_run/receipt.bd 'fn receipt() -> u32 { 1 }'
put_file r44 compiler/drive/test_run/exec/core.bd 'fn core() -> u32 { 1 }'
put_file r44 compiler/drive/packages/cli/authority.bd 'fn authority() -> u32 { 1 }'
put_file r44 compiler/drive/qv2/evidence.bd 'fn evidence() -> u32 { 1 }'
put_file r44 compiler/drive/cli_guide.bd 'fn cli_guide() -> u32 { 1 }'
put_file r44 compiler/drive/lint/cache.bd 'fn cache() -> u32 { 1 }'
put_file r44 compiler/drive/other.bd 'fn other() -> u32 { 1 }'
commit_all r44 base
for r44_subject in compiler/drive/scalpel_cli.bd compiler/drive/terminal.bd compiler/drive/test_run/receipt.bd compiler/drive/test_run/exec/core.bd compiler/drive/packages/cli/authority.bd compiler/drive/qv2/evidence.bd; do
  put_file r44 "$r44_subject" 'fn changed() -> u32 { 2 }'
  commit_all r44 "edit $r44_subject"
  check_select r44 "$r44_subject selects scalpel_tests.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/scalpel_tests.bd
EOF
done
put_file r44 compiler/drive/lint/cache.bd 'fn cache() -> u32 { 2 }'
commit_all r44 edit-cache
check_select r44 "lint/cache.bd selects cache_tests, lint_tests and scalpel_tests with expanded=0" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/lint/cache_tests.bd
compiler/drive/lint/lint_tests.bd
compiler/drive/scalpel_tests.bd
EOF
put_file r44 compiler/drive/other.bd 'fn other() -> u32 { 2 }'
commit_all r44 edit-other
check_select r44 "unrelated compiler/drive file does not select scalpel_tests.bd" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/other_tests.bd
EOF
put_file r44 compiler/drive/cli_guide.bd 'fn cli_guide() -> u32 { 2 }'
commit_all r44 edit-cli-guide
check_select r44 "cli_guide.bd selects cli_tests and scalpel_tests" HEAD~1 HEAD 0 <<'EOF'
compiler/drive/cli_tests.bd
compiler/drive/scalpel_tests.bd
EOF

# 43. Live selector path guard: every non-exclusion `case` source pattern and `pick` target
# in tools/ci-select-compiler-tests.sh must exist in the live tracked tree.
r43_rc=0
git -C "$repo" ls-files > "$tmp/r43.tracked" || r43_rc=$?
if [ "$r43_rc" -ne 0 ] || [ ! -s "$tmp/r43.tracked" ]; then
  printf 'FAIL: live selector path guard could not list tracked files (exit %s)\n' "$r43_rc" >&2
  fail=$((fail + 1))
else
  r43_awk='
    function odd_trailing_bs(s,   i, n) {
      n = 0
      for (i = length(s); i >= 1 && substr(s, i, 1) == "\\"; i--) n++
      return (n % 2) == 1
    }
    function safe_root_line(s,   i) { for (i = 1; i <= length(s); i++) if (index("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._/- \t", substr(s, i, 1)) == 0) return 0; return 1 }
    function safe_cov_pat(s,   i) { for (i = 1; i <= length(s); i++) if (index("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._/-*?[]!", substr(s, i, 1)) == 0) return 0; return 1 }
    function count_kw(s, kw,   n, rest, re, endi, last) {
      n = 0
      rest = s
      re = "(^|[ \t;&|()<>])" kw "([ \t;&|()<>]|$)"
      while (match(rest, re)) {
        n++
        endi = RSTART + RLENGTH - 1
        last = substr(rest, endi, 1)
        if (index(" \t;&|()<>", last) > 0 && endi > 1) rest = substr(rest, endi)
        else break
      }
      return n
    }
    function strip_comment(s, prev_sep,   i, ch, dq, sq, esc) {
      dq = 0
      sq = 0
      esc = 0
      for (i = 1; i <= length(s); i++) {
        ch = substr(s, i, 1)
        if (esc) { esc = 0; prev_sep = 0; continue }
        if (!sq && ch == "\\") { esc = 1; prev_sep = 0; continue }
        if (!sq && ch == "\"") { dq = !dq; prev_sep = 0; continue }
        if (!dq && ch == "\047") { sq = !sq; prev_sep = 0; continue }
        if (!dq && !sq && ch == "#" && prev_sep) {
          return substr(s, 1, i - 1)
        }
        prev_sep = (!dq && !sq && index(" \t;&|()<>", ch) > 0)
      }
      return s
    }
    function glob_re(p,   re, i, ch, j, cls) {
      re = "^"
      for (i = 1; i <= length(p); i++) {
        ch = substr(p, i, 1)
        if (ch == "*") re = re ".*"
        else if (ch == "?") re = re "."
        else if (ch == "[") {
          j = index(substr(p, i + 1), "]")
          if (j > 1) {
            cls = substr(p, i + 1, j - 1)
            if (cls != "!" && substr(cls, 1, 1) != "^" && index(cls, "\\") == 0 && index(cls, "[:") == 0 && index(cls, "[.") == 0 && index(cls, "[=") == 0) {
              if (substr(cls, 1, 1) == "!") cls = "^" substr(cls, 2)
              re = re "[" cls "]"
              i += j
            } else re = re "\\["
          } else re = re "\\["
        }
        else if (index("\\^$.|+(){}", ch) > 0) re = re "\\" ch
        else re = re ch
      }
      return re "$"
    }
    function bad_bracket(p,   i, n, j, cls, c, k, prev_end) {
      n = length(p)
      i = 1
      while (i <= n) {
        if (substr(p, i, 1) != "[") { i++; continue }
        j = index(substr(p, i + 1), "]")
        if (j == 0) return 0
        cls = substr(p, i + 1, j - 1)
        if (cls == "" || cls == "!" || substr(cls, 1, 1) == "^" || index(cls, "\\") > 0 || index(cls, "[:") > 0 || index(cls, "[.") > 0 || index(cls, "[=") > 0) return 1
        c = cls
        if (substr(c, 1, 1) == "!") c = substr(c, 2)
        prev_end = 0
        for (k = 1; k <= length(c); k++) {
          if (k > 1 && k < length(c) && substr(c, k, 1) == "-") {
            if (prev_end == k - 1) return 1
            if (substr(c, k - 1, 1) > substr(c, k + 1, 1)) return 1
            prev_end = k + 1
            k++
          }
        }
        i += j + 1
      }
      return 0
    }
    function has_glob(p) {
      return index(p, "*") > 0 || index(p, "?") > 0 || index(p, "[") > 0
    }
    function split_roots(   n, i) {
      n = split(roots_str, rparts, /[ \t]+/)
      nroots = 0
      for (i = 1; i <= n; i++) {
        if (rparts[i] != "") {
          nroots++
          roots[nroots] = rparts[i]
        }
      }
    }
    function in_scope(p,   r, root) {
      for (r = 1; r <= nroots; r++) {
        root = roots[r]
        if (p == root || substr(p, 1, length(root) + 1) == root "/") return 1
      }
      return 0
    }
    function is_covered(p,   k) {
      for (k = 1; k <= ncov; k++) {
        if (!has_glob(cov[k])) {
          if (p == cov[k]) return 1
        } else if (p ~ glob_re(cov[k])) return 1
      }
      return 0
    }
    function replace_all(s, needle, repl,   out, idx) {
      out = ""
      while ((idx = index(s, needle)) > 0) {
        out = out substr(s, 1, idx - 1) repl
        s = substr(s, idx + length(needle))
      }
      return out s
    }
    function bad(msg) {
      print msg > "/dev/stderr"
      errors++
    }
    function check_pick(target, lineNo) {
      checked++
      if (index(target, "$") > 0) {
        bad(lineNo ": " target " (unexpanded loop variable)")
        return
      }
      if (target !~ /\.blood$/) {
        bad(lineNo ": " target " (pick target is not a .blood file)")
        return
      }
      if (!in_scope(target)) {
        bad(lineNo ": " target " (pick target outside selector roots)")
        return
      }
      if (!(target in tracked)) {
        bad(lineNo ": " target)
        return
      }
      if (is_covered(target)) {
        bad(lineNo ": " target " (pick target is shadowed by covered())")
      }
    }
    FNR == NR { tracked[$0] = 1; next }
    {
      raw_code = strip_comment($0, !(in_roots && roots_str != "" && roots_str !~ /[ \t]$/))
      code = raw_code
      sub(/[ \t]+$/, "", code)
      if (!inblock) {
        if (!incov && !saw_set && code ~ /^set -- /) {
          saw_set = 1
          cont = odd_trailing_bs(raw_code)
          if (cont) line = substr(raw_code, 1, length(raw_code) - 1)
          else line = code
          sub(/^set -- /, "", line)
          if (!safe_root_line(line)) {
            bad(FNR ": unsupported syntax in set -- root list")
            in_roots = 0
            next
          }
          roots_str = line
          if (cont) in_roots = 1
          else split_roots()
          next
        } else if (in_roots) {
          cont = odd_trailing_bs(raw_code)
          if (cont) line = substr(raw_code, 1, length(raw_code) - 1)
          else line = code
          if (!safe_root_line(line)) {
            bad(FNR ": unsupported syntax in set -- root list")
            in_roots = 0
            next
          }
          roots_str = roots_str line
          if (!cont) {
            in_roots = 0
            split_roots()
          }
          next
        }
        if (!incov) {
          if (code ~ /^[ \t]*covered\(\)[ \t]*\{[ \t]*$/) {
            incov = 1
            next
          }
        } else {
          if (code ~ /^[ \t]*$/) next
          if (code ~ /^[ \t]*\}[ \t]*$/) {
            incov = 0
            next
          }
          if (code ~ /\\$/) {
            bad(FNR ": unsupported line continuation in covered()")
            next
          }
          if (code ~ /^[ \t]*(case \$1 in|esac|return 1)[ \t]*$/) next
          if (code ~ /^[^()]+\)[ \t]*return 0[ \t]*;;[ \t]*$/) {
            line = code
            pos = index(line, ")")
            if (pos > 0) {
              pats = substr(line, 1, pos - 1)
              sub(/^[ \t]+/, "", pats)
              sub(/[ \t]+$/, "", pats)
              if (pats == "") {
                bad(FNR ": empty pattern in covered()")
                next
              }
              n = split(pats, cparts, "|")
              for (k = 1; k <= n; k++) {
                pat = cparts[k]
                sub(/^[ \t]+/, "", pat)
                sub(/[ \t]+$/, "", pat)
                if (pat == "") {
                  bad(FNR ": empty alternative in covered()")
                  continue
                }
                if (bad_bracket(pat)) {
                  bad(FNR ": unsupported bracket expression in covered(): " pat)
                  continue
                }
                if (!safe_cov_pat(pat)) {
                  bad(FNR ": unsupported syntax in covered(): " pat)
                  continue
                }
                ncov++
                cov[ncov] = pat
              }
            }
            next
          }
          bad(FNR ": unsupported line in covered()")
          next
        }
        if (code == "  expanded=0") { saw_expanded = 1; next }
        if (saw_expanded && code == "  case $f in") {
          inblock = 1
          nested_case = 0
          saw_block = 1
          next
        }
        next
      }
      if (code ~ /^[ \t]*$/) next
      if (code == "  esac" && nested_case == 0) {
        inblock = 0
        saw_expanded = 0
        next
      }
      if (code ~ /(^|[ \t;&|()<>])(case|esac)([ \t;&|()<>]|$)/) {
        bad(FNR ": unsupported nested or inline case/esac in selector case block")
        nested_case += count_kw(code, "case") - count_kw(code, "esac")
        if (nested_case < 0) nested_case = 0
        next
      }
      if (code ~ /;;[ \t]*[^ \t]/) {
        bad(FNR ": unsupported trailing code after ;; in selector case block")
        next
      }
      if (code ~ /^[ \t]*\(/) {
        bad(FNR ": unsupported parenthesized arm or subshell in selector case block")
        next
      }
      if (code ~ /\\$/) {
        bad(FNR ": unsupported line continuation in selector case block")
        next
      }
      if (code ~ /^[ \t]*for([ \t]|$)/) {
        if (loopvar != "" || code !~ /^[ \t]*for[ \t]+_[A-Za-z0-9_]+[ \t]+in[ \t]+[^;|&()]+;[ \t]*do[ \t]*$/) {
          bad(FNR ": unsupported for loop syntax in selector case block")
          next
        }
        line = code
        sub(/^[ \t]*for[ \t]+/, "", line)
        loopvar = line
        sub(/[ \t]+in[ \t].*/, "", loopvar)
        sub(/[ \t]+$/, "", loopvar)
        looplist = line
        sub(/^[^ \t]+[ \t]+in[ \t]+/, "", looplist)
        sub(/;[ \t]*do[ \t]*$/, "", looplist)
        sub(/^[ \t]+/, "", looplist)
        sub(/[ \t]+$/, "", looplist)
        if (looplist ~ /^[ \t]*$/) {
          bad(FNR ": unsupported for loop syntax in selector case block")
          loopvar = ""
          looplist = ""
          next
        }
        next
      }
      if (code ~ /^[ \t]*done[ \t]*$/ || code ~ /^[ \t]*done[ \t]*;;[ \t]*$/) {
        if (loopvar == "") {
          bad(FNR ": unmatched done in selector case block")
        } else {
          loopvar = ""
          looplist = ""
        }
        next
      }
      if (code ~ /^[ \t]*;;[ \t]*$/) next
      arm_pats = ""
      arm_body = ""
      have_arm = 0
      rest = code
      pos = index(code, ")")
      lp = index(code, "(")
      if (pos > 0 && (lp == 0 || lp > pos)) {
        arm_pats = substr(code, 1, pos - 1)
        sub(/^[ \t]+/, "", arm_pats)
        sub(/[ \t]+$/, "", arm_pats)
        arm_body = substr(code, pos + 1)
        sub(/^[ \t]+/, "", arm_body)
        sub(/[ \t]+$/, "", arm_body)
        have_arm = 1
        rest = arm_body
      }
      rem = ""
      while (match(rest, /(^|[ \t;&|()<>])pick "[^"]*"/)) {
        lead = substr(rest, RSTART, 1)
        if (lead == "p") plen = 0
        else plen = 1
        nxt = substr(rest, RSTART + RLENGTH, 1)
        if (nxt != "" && index(" \t;&|()<>", nxt) == 0) {
          rem = rem substr(rest, 1, RSTART + RLENGTH - 1)
          rest = substr(rest, RSTART + RLENGTH)
          continue
        }
        rem = rem substr(rest, 1, RSTART - 1) " "
        token = substr(rest, RSTART + plen, RLENGTH - plen)
        target = token
        sub(/^pick "/, "", target)
        sub(/"$/, "", target)
        if (loopvar != "") {
          needle = "$" "{" loopvar "}"
          if (index(target, needle) > 0) {
            n = split(looplist, words, /[ \t]+/)
            for (k = 1; k <= n; k++) {
              if (words[k] != "") check_pick(replace_all(target, needle, words[k]), FNR)
            }
            rest = substr(rest, RSTART + RLENGTH)
            continue
          }
        }
        check_pick(target, FNR)
        rest = substr(rest, RSTART + RLENGTH)
      }
      rem = rem rest
      if (rem ~ /(^|[ \t;&|()<>])done([ \t;&|()<>]|$)/) {
        bad(FNR ": unsupported inline done in selector case block")
        next
      }
      if (rem ~ /(^|[ \t;&|()<>])pick([ \t;&|()<>]|$)/) {
        bad(FNR ": unsupported pick syntax (expected double-quoted pick \"...\")")
      }
      if (have_arm) {
        if (arm_body ~ /^;;$/) next
        if (arm_pats ~ /^[ \t]*$/) next
        n = split(arm_pats, parts, "|")
        for (k = 1; k <= n; k++) {
          pat = parts[k]
          sub(/^[ \t]+/, "", pat)
          sub(/[ \t]+$/, "", pat)
          if (pat == "") continue
          checked++
          if (has_glob(pat)) {
            if (bad_bracket(pat)) {
              bad(FNR ": unsupported bracket expression: " pat)
              continue
            }
            re = glob_re(pat)
            found = 0
            for (t in tracked) {
              if (in_scope(t) && (t ~ /\.blood$/) && (t ~ re)) { found = 1; break }
            }
            if (!found) bad(FNR ": " pat)
          } else if (!in_scope(pat) || pat !~ /\.blood$/ || !(pat in tracked)) {
            bad(FNR ": " pat)
          }
        }
      }
    }
    END {
      if (nroots == 0) bad("0: could not extract selector root set from script")
      if (ncov == 0) bad("0: could not extract covered() patterns from script")
      if (incov != 0) bad("0: unterminated covered() function")
      if (saw_block == 0) bad("0: could not locate selector case block in script")
      if (inblock != 0) bad("0: unterminated selector case block")
      if (loopvar != "") bad("0: unterminated for loop in selector case block")
      if (checked == 0) bad("0: selector case block matched zero arms or picks")
      if (errors > 0) exit 1
      print checked
    }
  '
  r43_rc=0
  LC_ALL=C awk "$r43_awk" "$tmp/r43.tracked" "$script" > "$tmp/r43.count" 2> "$tmp/r43.err" || r43_rc=$?
  r43_count=$(cat "$tmp/r43.count")
  if [ "$r43_rc" -ne 0 ]; then
    printf 'FAIL: live selector path guard found stale selector paths or pick targets:\n' >&2
    sed 's/^/    /' "$tmp/r43.err" >&2
    fail=$((fail + 1))
  elif [ -z "$r43_count" ] || [ "$r43_count" -le 0 ]; then
    printf 'FAIL: live selector path guard checked zero selector patterns or pick targets\n' >&2
    fail=$((fail + 1))
  else
    printf 'ok   live selector path guard checked %s source patterns and pick targets against tracked files\n' "$r43_count"
    pass=$((pass + 1))
  fi
  cat > "$tmp/r43.mini_tracked" <<'EOF'
compiler/a.bd
compiler/docs/README.md
compiler/query/q_tests.bd
compiler/ok_tests.bd
other/x.bd
EOF
  cat > "$tmp/r43.mini_bad" <<'EOF'
set -- compiler # other
covered() {
  case $1 in
    compiler/query/* | compiler/query2/*) return 0 ;;
  esac
  return 1
}
  expanded=0
  case $f in
    compiler/missing.bd) : ;;
    compiler/docs/*) : ;;
    compiler/a.bd) pick "other/x.bd" ;;
    compiler/a.bd) pick "compiler/query/q_tests.bd" ;;
    for _x in a; do pick "compiler/ok_tests.bd"; done
    pick compiler/ok_tests.bd
    compiler/[]) : ;;
    compiler/[!]) : ;;
    compiler/[^]) pick "compiler/ok_tests.bd" ;;
    compiler/[\]) pick "compiler/ok_tests.bd" ;;
    compiler/[[:alpha:]]) : ;;
    compiler/[z-a]) : ;;
    compiler/a.bd \
    compiler/a.bd) pick compiler/ok_tests.bd; pick "compiler/ok_tests.bd" ;;
    compiler/a.bd) pick 'compiler/ok_tests.bd'; pick "compiler/ok_tests.bd" ;;
    compiler/a.bd) pick  "compiler/ok_tests.bd"; pick "compiler/ok_tests.bd" ;;
    compiler/a.bd) pick "compiler/ok_tests.bd"x ;;
    compiler/a.bd)pick compiler/ok_tests.bd ;;
      compiler/missing2.bd) pick "compiler/ok_tests.bd" ;;
      for _x in a; do for _y in b; do
      for _x in a; do
      for _y in b; do
      done
      done
    (compiler/missing_p.bd) pick "compiler/ok_tests.bd" ;;
    compiler/a.bd) pick "compiler/ok_tests.bd" ;; compiler/missing_t.bd) : ;;
    case $target_os in
  esac
    compiler/after_nested.bd) : ;;
    compiler/a.bd) pick "compiler/ok_tests.bd" ;; # done pick "compiler/missing3.bd"
    compiler/zz*) ;; # excluded
    compiler/[+--0-5].bd) : ;;
  esac
EOF
  cat > "$tmp/r43.mini_want" <<'EOF'
10: compiler/missing.bd
11: compiler/docs/*
12: other/x.bd (pick target outside selector roots)
13: compiler/query/q_tests.bd (pick target is shadowed by covered())
14: unsupported for loop syntax in selector case block
15: unsupported pick syntax (expected double-quoted pick "...")
16: unsupported bracket expression: compiler/[]
17: unsupported bracket expression: compiler/[!]
18: unsupported bracket expression: compiler/[^]
19: unsupported bracket expression: compiler/[\]
20: unsupported bracket expression: compiler/[[:alpha:]]
21: unsupported bracket expression: compiler/[z-a]
22: unsupported line continuation in selector case block
23: unsupported pick syntax (expected double-quoted pick "...")
24: unsupported pick syntax (expected double-quoted pick "...")
25: unsupported pick syntax (expected double-quoted pick "...")
26: unsupported pick syntax (expected double-quoted pick "...")
27: unsupported pick syntax (expected double-quoted pick "...")
28: compiler/missing2.bd
29: unsupported for loop syntax in selector case block
31: unsupported for loop syntax in selector case block
33: unmatched done in selector case block
34: unsupported parenthesized arm or subshell in selector case block
35: unsupported trailing code after ;; in selector case block
36: unsupported nested or inline case/esac in selector case block
37: unsupported nested or inline case/esac in selector case block
38: compiler/after_nested.bd
41: compiler/[+--0-5].bd
EOF
  r43_neg_rc=0
  LC_ALL=C awk "$r43_awk" "$tmp/r43.mini_tracked" "$tmp/r43.mini_bad" > "$tmp/r43.mini_out" 2> "$tmp/r43.mini_err" || r43_neg_rc=$?
  r43_neg_ok=1
  if [ "$r43_neg_rc" -ne 1 ]; then
    printf 'FAIL: live selector path guard self-test exited %s (want 1)\n' "$r43_neg_rc" >&2
    r43_neg_ok=0
  fi
  if ! diff -u "$tmp/r43.mini_want" "$tmp/r43.mini_err" > "$tmp/r43.mini_diff"; then
    printf 'FAIL: live selector path guard self-test stderr mismatch:\n' >&2
    sed 's/^/    /' "$tmp/r43.mini_diff" >&2
    r43_neg_ok=0
  fi
  if [ "$r43_neg_ok" -eq 0 ]; then
    sed 's/^/    /' "$tmp/r43.mini_err" >&2
    fail=$((fail + 1))
  else
    printf 'ok   live selector path guard self-test rejects invalid selector constructs\n'
    pass=$((pass + 1))
  fi
  cat > "$tmp/r43.mini_cov" <<'EOF'
set -- compiler
covered() {
  case $1 in
    compiler/query/*) return 0 ;;
    compiler/"query"/*) return 0 ;;
    compiler/[^q]/*) return 0 ;;
    compiler/query/*)
      return 0 ;;
    compiler/a/*) return 0 ;; compiler/b/*) return 0 ;;
    compiler/[[:alpha:]]k_tests.bd) return 0 ;;
    (compiler/c/*) return 0 ;;
    compiler/`printf ok`_tests.bd) return 0 ;;
    compiler/'q'/*) return 0 ;;
    compiler/q\/*) return 0 ;;
    compiler/$q/*) return 0 ;;
        ) return 0 ;;
    compiler/[+---z]/*) return 0 ;;
  esac
  return 1
}
  expanded=0
  case $f in
    compiler/a.bd) : ;;
  esac
EOF
  cat > "$tmp/r43.cov_want" <<'EOF'
5: unsupported syntax in covered(): compiler/"query"/*
6: unsupported bracket expression in covered(): compiler/[^q]/*
7: unsupported line in covered()
8: unsupported line in covered()
9: unsupported line in covered()
10: unsupported bracket expression in covered(): compiler/[[:alpha:]]k_tests.bd
11: unsupported line in covered()
12: unsupported syntax in covered(): compiler/`printf ok`_tests.bd
13: unsupported syntax in covered(): compiler/'q'/*
14: unsupported syntax in covered(): compiler/q\/*
15: unsupported syntax in covered(): compiler/$q/*
16: empty pattern in covered()
17: unsupported bracket expression in covered(): compiler/[+---z]/*
EOF
  r43_cov_rc=0
  LC_ALL=C awk "$r43_awk" "$tmp/r43.mini_tracked" "$tmp/r43.mini_cov" > "$tmp/r43.cov_out" 2> "$tmp/r43.cov_err" || r43_cov_rc=$?
  r43_cov_ok=1
  if [ "$r43_cov_rc" -ne 1 ]; then
    printf 'FAIL: live selector path guard covered() self-test exited %s (want 1)\n' "$r43_cov_rc" >&2
    r43_cov_ok=0
  fi
  if ! diff -u "$tmp/r43.cov_want" "$tmp/r43.cov_err" > "$tmp/r43.cov_diff"; then
    printf 'FAIL: live selector path guard covered() self-test stderr mismatch:\n' >&2
    sed 's/^/    /' "$tmp/r43.cov_diff" >&2
    r43_cov_ok=0
  fi
  if [ "$r43_cov_ok" -eq 0 ]; then
    sed 's/^/    /' "$tmp/r43.cov_err" >&2
    fail=$((fail + 1))
  else
    printf 'ok   live selector path guard self-test rejects invalid covered() forms\n'
    pass=$((pass + 1))
  fi
  r43_roots_ok=1
  r43_roots_n=0
  for r43_line in 'set -- compiler \ ' 'set -- compiler \\' 'set -- compiler \ # note' 'set -- compiler\\\' "set -- compiler ; : other" "set -- compiler 'x other y'"; do
    r43_roots_n=$((r43_roots_n + 1))
    {
      printf '%s\n' "$r43_line"
      printf '%s\n' ': other'
      printf '%s\n' 'covered() {'
      printf '%s\n' '  case $1 in'
      printf '%s\n' '    compiler/query/*) return 0 ;;'
      printf '%s\n' '  esac'
      printf '%s\n' '  return 1'
      printf '%s\n' '}'
      printf '%s\n' '  expanded=0'
      printf '%s\n' '  case $f in'
      printf '%s\n' '    other/x.bd) pick "other/x.bd" ;;'
      printf '%s\n' '  esac'
    } > "$tmp/r43.roots$r43_roots_n"
    r43_rc=0
    LC_ALL=C awk "$r43_awk" "$tmp/r43.mini_tracked" "$tmp/r43.roots$r43_roots_n" > "$tmp/r43.roots_out" 2> "$tmp/r43.roots_err" || r43_rc=$?
    if [ "$r43_rc" -ne 1 ] || ! grep -q 'unsupported syntax in set -- root list' "$tmp/r43.roots_err"; then
      printf 'FAIL: live selector path guard set -- root self-test #%s exited %s\n' "$r43_roots_n" "$r43_rc" >&2
      sed 's/^/    /' "$tmp/r43.roots_err" >&2
      r43_roots_ok=0
    fi
  done
  r43_roots_n=$((r43_roots_n + 1))
  {
    printf '%s\n' 'set -- compiler \'
    printf '%s\n' '  pkg \\'
    printf '%s\n' ': other'
    printf '%s\n' 'covered() {'
    printf '%s\n' '  case $1 in'
    printf '%s\n' '    compiler/query/*) return 0 ;;'
    printf '%s\n' '  esac'
    printf '%s\n' '  return 1'
    printf '%s\n' '}'
    printf '%s\n' '  expanded=0'
    printf '%s\n' '  case $f in'
    printf '%s\n' '    other/x.bd) pick "other/x.bd" ;;'
    printf '%s\n' '  esac'
  } > "$tmp/r43.roots$r43_roots_n"
  r43_rc=0
  LC_ALL=C awk "$r43_awk" "$tmp/r43.mini_tracked" "$tmp/r43.roots$r43_roots_n" > "$tmp/r43.roots_out" 2> "$tmp/r43.roots_err" || r43_rc=$?
  if [ "$r43_rc" -ne 1 ] || ! grep -q 'unsupported syntax in set -- root list' "$tmp/r43.roots_err"; then
    printf 'FAIL: live selector path guard set -- root self-test #%s exited %s\n' "$r43_roots_n" "$r43_rc" >&2
    sed 's/^/    /' "$tmp/r43.roots_err" >&2
    r43_roots_ok=0
  fi
  r43_roots_n=$((r43_roots_n + 1))
  {
    printf '%s\n' 'set -- compiler\'
    printf '%s\n' 'other'
    printf '%s\n' 'covered() {'
    printf '%s\n' '  case $1 in'
    printf '%s\n' '    compiler/query/*) return 0 ;;'
    printf '%s\n' '  esac'
    printf '%s\n' '  return 1'
    printf '%s\n' '}'
    printf '%s\n' '  expanded=0'
    printf '%s\n' '  case $f in'
    printf '%s\n' '    compiler/a.bd) pick "compiler/ok_tests.bd" ;;'
    printf '%s\n' '  esac'
  } > "$tmp/r43.roots$r43_roots_n"
  r43_rc=0
  LC_ALL=C awk "$r43_awk" "$tmp/r43.mini_tracked" "$tmp/r43.roots$r43_roots_n" > "$tmp/r43.roots_out" 2> "$tmp/r43.roots_err" || r43_rc=$?
  cat > "$tmp/r43.roots8_want" <<'EOF'
11: compiler/ok_tests.bd (pick target outside selector roots)
11: compiler/a.bd
EOF
  r43_roots8_ok=0
  if [ "$r43_rc" -eq 1 ] && diff -u "$tmp/r43.roots8_want" "$tmp/r43.roots_err" > "$tmp/r43.roots8_diff"; then
    r43_roots8_ok=1
  fi
  if [ "$r43_roots8_ok" -eq 0 ]; then
    printf 'FAIL: live selector path guard set -- root self-test #%s exited %s\n' "$r43_roots_n" "$r43_rc" >&2
    sed 's/^/    /' "$tmp/r43.roots_err" >&2
    if [ -s "$tmp/r43.roots8_diff" ]; then sed 's/^/    /' "$tmp/r43.roots8_diff" >&2; fi
    r43_roots_ok=0
  fi
  r43_roots_n=$((r43_roots_n + 1))
  {
    printf '%s\n' 'set -- compiler\'
    printf '%s\n' '#other'
    printf '%s\n' 'covered() {'
    printf '%s\n' '  case $1 in'
    printf '%s\n' '    compiler/query/*) return 0 ;;'
    printf '%s\n' '  esac'
    printf '%s\n' '  return 1'
    printf '%s\n' '}'
    printf '%s\n' '  expanded=0'
    printf '%s\n' '  case $f in'
    printf '%s\n' '    compiler/a.bd) pick "compiler/ok_tests.bd" ;;'
    printf '%s\n' '  esac'
  } > "$tmp/r43.roots$r43_roots_n"
  r43_rc=0
  LC_ALL=C awk "$r43_awk" "$tmp/r43.mini_tracked" "$tmp/r43.roots$r43_roots_n" > "$tmp/r43.roots_out" 2> "$tmp/r43.roots_err" || r43_rc=$?
  if [ "$r43_rc" -ne 1 ] || ! grep -Fq 'unsupported syntax in set -- root list' "$tmp/r43.roots_err"; then
    printf 'FAIL: live selector path guard set -- root self-test #%s exited %s\n' "$r43_roots_n" "$r43_rc" >&2
    sed 's/^/    /' "$tmp/r43.roots_err" >&2
    r43_roots_ok=0
  fi
  r43_roots_n=$((r43_roots_n + 1))
  {
    printf '%s\n' 'set -- compiler\'
    printf '%s\n' '\'
    printf '%s\n' '#other'
    printf '%s\n' 'covered() {'
    printf '%s\n' '  case $1 in'
    printf '%s\n' '    compiler/query/*) return 0 ;;'
    printf '%s\n' '  esac'
    printf '%s\n' '  return 1'
    printf '%s\n' '}'
    printf '%s\n' '  expanded=0'
    printf '%s\n' '  case $f in'
    printf '%s\n' '    compiler/a.bd) pick "compiler/ok_tests.bd" ;;'
    printf '%s\n' '  esac'
  } > "$tmp/r43.roots$r43_roots_n"
  r43_rc=0
  LC_ALL=C awk "$r43_awk" "$tmp/r43.mini_tracked" "$tmp/r43.roots$r43_roots_n" > "$tmp/r43.roots_out" 2> "$tmp/r43.roots_err" || r43_rc=$?
  if [ "$r43_rc" -ne 1 ] || ! grep -Fq 'unsupported syntax in set -- root list' "$tmp/r43.roots_err"; then
    printf 'FAIL: live selector path guard set -- root self-test #%s exited %s\n' "$r43_roots_n" "$r43_rc" >&2
    sed 's/^/    /' "$tmp/r43.roots_err" >&2
    r43_roots_ok=0
  fi
  r43_roots_n=$((r43_roots_n + 1))
  {
    printf '%s\n' 'set -- compiler \'
    printf '%s\n' '  other\'
    printf '%s\n' '# note'
    printf '%s\n' 'covered() {'
    printf '%s\n' '  case $1 in'
    printf '%s\n' '    compiler/query/*) return 0 ;;'
    printf '%s\n' '  esac'
    printf '%s\n' '  return 1'
    printf '%s\n' '}'
    printf '%s\n' '  expanded=0'
    printf '%s\n' '  case $f in'
    printf '%s\n' '    compiler/a.bd) pick "compiler/ok_tests.bd" ;;'
    printf '%s\n' '  esac'
  } > "$tmp/r43.roots$r43_roots_n"
  r43_rc=0
  LC_ALL=C awk "$r43_awk" "$tmp/r43.mini_tracked" "$tmp/r43.roots$r43_roots_n" > "$tmp/r43.roots_out" 2> "$tmp/r43.roots_err" || r43_rc=$?
  if [ "$r43_rc" -ne 1 ] || ! grep -Fq 'unsupported syntax in set -- root list' "$tmp/r43.roots_err"; then
    printf 'FAIL: live selector path guard set -- root self-test #%s exited %s\n' "$r43_roots_n" "$r43_rc" >&2
    sed 's/^/    /' "$tmp/r43.roots_err" >&2
    r43_roots_ok=0
  fi
  if [ "$r43_roots_ok" -eq 0 ]; then
    fail=$((fail + 1))
  else
    printf 'ok   live selector path guard self-test rejects malformed set -- root lists\n'
    pass=$((pass + 1))
  fi
fi

printf 'ci-select-compiler-tests-test: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" -eq 0 ]
