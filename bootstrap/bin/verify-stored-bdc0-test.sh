#!/bin/sh
# verify-stored-bdc0-test.sh: offline unit tests for verify-stored-bdc0.sh.
#
# Uses a stand-in ZIG_BIN shell stub so no Zig compiler or bdc runs are needed.
# Exercises pre-Phase-3 pass, Phase 3 happy path, tampered binary, wrong provenance
# digest, size budget, stale stage0 tree, stale build.zig blob, non-deterministic
# rebuild, build_command mismatch, extra keys, missing binary/provenance, and
# toolchain version mismatch.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
verify="$here/verify-stored-bdc0.sh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/verify-bdc0-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "verify-stored-bdc0-test: FAIL: $*" >&2
  exit 1
}

command -v jq >/dev/null 2>&1 || fail "jq is required"

# Stub zig: answers `version` and copies FAKE_BDC0_SRC to <prefix>/bin/bdc0 on
# `build`. Asserts the verifier passed the pinned deterministic flags.
mkdir -p "$tmp/bin"
cat > "$tmp/bin/fake-zig" <<'STUB'
#!/bin/sh
set -eu
if [ "${1:-}" = "version" ]; then
  printf '%s\n' "${FAKE_ZIG_VERSION:-0.17.1}"
  exit 0
fi
[ "${1:-}" = "build" ] || { echo "fake-zig: expected build subcommand, got $*" >&2; exit 1; }
prefix=""
seen_opt=0
seen_seed=0
seen_target=0
seen_strip=0
for a in "$@"; do
  case "$a" in
    -Doptimize=safe) seen_opt=1 ;;
    --seed=0) seen_seed=1 ;;
    --seed) echo "fake-zig: space-separated --seed rejected; use --seed=0" >&2; exit 1 ;;
    -Dtarget=x86_64-linux) seen_target=1 ;;
    -Dstrip=true) seen_strip=1 ;;
  esac
done
while [ $# -gt 0 ]; do
  if [ "$1" = "--prefix" ]; then
    shift
    [ $# -gt 0 ] || { echo "fake-zig: missing --prefix value" >&2; exit 1; }
    prefix=$1
  fi
  shift
done
[ -n "$prefix" ] || { echo "fake-zig: --prefix not passed" >&2; exit 1; }
[ "$seen_opt" = 1 ] && [ "$seen_seed" = 1 ] && [ "$seen_target" = 1 ] && [ "$seen_strip" = 1 ] || {
  echo "fake-zig: verifier omitted canonical optimize/target/strip/--seed=0 flags" >&2
  exit 1
}
mkdir -p "$prefix/bin"
cp "$FAKE_BDC0_SRC" "$prefix/bin/bdc0"
if [ "${FAKE_ZIG_TAMPER:-0}" = "1" ]; then
  printf 'tamper-from-fake-zig\n' >> "$prefix/bin/bdc0"
fi
STUB
chmod +x "$tmp/bin/fake-zig"

git_init_repo() {
  # $1 = repo dir
  mkdir -p "$1"
  git -C "$1" init -q
  git -C "$1" config user.name "W8 Test"
  git -C "$1" config user.email "w8-test@localhost"
  git -C "$1" config commit.gpgsign false
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

write_prov() {
  # $1 = repo dir, $2 = source_commit, $3 = binary file
  repo=$1
  src=$2
  binf=$3
  bin_rel="bootstrap/bin/bdc0-x86_64-linux"
  tree=$(git -C "$repo" rev-parse "$src:stage0")
  bz=$(git -C "$repo" rev-parse "$src:build.zig")
  zon=$(git -C "$repo" rev-parse "$src:build.zig.zon")
  bsha=$(sha256_of "$binf")
  bsize=$(wc -c < "$binf" | tr -d ' ')
  msha=$(sha256_of "$repo/bootstrap/zig-toolchain.json")
  asha=$(jq -er '.targets["x86_64-linux"].sha256' "$repo/bootstrap/zig-toolchain.json")
  cmd=$(jq -r '"zig " + (.build_args | join(" "))' "$repo/bootstrap/bin/policy.json")
  jq -n \
    --arg bin "$bin_rel" \
    --arg src "$src" \
    --arg tree "$tree" \
    --arg bz "$bz" \
    --arg zon "$zon" \
    --arg msha "$msha" \
    --arg asha "$asha" \
    --arg bsha "$bsha" \
    --argjson bsize "$bsize" \
    --arg cmd "$cmd" \
    '{
      schema_version: 1,
      binary: $bin,
      target: "x86_64-linux",
      source_commit: $src,
      stage0_tree: $tree,
      build_zig_blob: $bz,
      build_zon_blob: $zon,
      toolchain: { zig_version: "0.17.1", manifest_sha256: $msha, archive_sha256: $asha },
      build_command: $cmd,
      binary_sha256: $bsha,
      binary_bytes: $bsize,
      ci_run_id: "test_run_1",
      ci_workflow: ".depot/workflows/stored-binary.yml"
    }' > "$repo/$bin_rel.provenance.json"
}

make_stage3_repo() {
  # $1 = repo dir -> creates C1 (sources), fixture binary, provenance, C2 (stored)
  repo=$1
  git_init_repo "$repo"
  mkdir -p "$repo/bootstrap/bin" "$repo/stage0/src"
  cp "$here/policy.json" "$repo/bootstrap/bin/policy.json"
  cp "$here/../zig-toolchain.json" "$repo/bootstrap/zig-toolchain.json"
  printf 'const std = @import("std");\npub fn main() u8 { return 0; }\n' > "$repo/stage0/src/main.zig"
  printf 'pub fn build(b: anytype) void { _ = b; }\n' > "$repo/build.zig"
  printf '.{ .name = .test }\n' > "$repo/build.zig.zon"
  git -C "$repo" add .
  git -C "$repo" commit -qm "source C1"
  src_commit=$(git -C "$repo" rev-parse HEAD)
  fixture="$tmp/payload-$src_commit.bin"
  printf 'deterministic-bdc0-binary-payload\n' > "$fixture"
  cp "$fixture" "$repo/bootstrap/bin/bdc0-x86_64-linux"
  write_prov "$repo" "$src_commit" "$fixture"
  git -C "$repo" add bootstrap/bin
  git -C "$repo" commit -qm "stored binary C2"
  echo "$fixture" > "$repo/.fixture-path"
}

run_expect() {
  # $1 = expected rc (0 or nonzero marker "fail"), $2 = label, $3 = grep pattern or "", then env via caller
  exp=$1
  label=$2
  pat=$3
  log="$tmp/case.log"
  set +e
  ZIG_BIN="$tmp/bin/fake-zig" FAKE_BDC0_SRC="$cur_fixture" sh "$verify" --root "$cur_repo" > "$log" 2>&1
  rc=$?
  set -e
  if [ "$exp" = 0 ]; then
    [ "$rc" -eq 0 ] || { cat "$log" >&2; fail "$label: expected pass, got rc=$rc"; }
  else
    [ "$rc" -ne 0 ] || { cat "$log" >&2; fail "$label: expected failure, got rc=0"; }
    if [ -n "$pat" ]; then
      grep -Eq "$pat" "$log" || { cat "$log" >&2; fail "$label: log missing '$pat'"; }
    fi
  fi
  echo "ok: $label"
}

# Case 1: pre-Phase-3 policy-only mode (no stage0/*.zig, no binary, no provenance).
c1="$tmp/pre"
git_init_repo "$c1"
mkdir -p "$c1/bootstrap/bin"
cp "$here/policy.json" "$c1/bootstrap/bin/policy.json"
cp "$here/../zig-toolchain.json" "$c1/bootstrap/zig-toolchain.json"
printf 'pub fn build(b: anytype) void { _ = b; }\n' > "$c1/build.zig"
printf '.{ .name = .test }\n' > "$c1/build.zig.zon"
git -C "$c1" add .
git -C "$c1" commit -qm "pre-phase3"
cur_repo=$c1
cur_fixture=/dev/null
run_expect 0 "pre-Phase-3 policy-only mode passes" ""

# Case 2: happy path.
c2="$tmp/happy"
make_stage3_repo "$c2"
cur_repo=$c2
cur_fixture=$(cat "$c2/.fixture-path")
run_expect 0 "stage-3 happy path with clean rebuild passes" ""

# Case 3: tampered stored binary.
c3="$tmp/tampered"
make_stage3_repo "$c3"
cur_repo=$c3
cur_fixture=$(cat "$c3/.fixture-path")
printf 'x' >> "$c3/bootstrap/bin/bdc0-x86_64-linux"
run_expect 1 "tampered stored binary fails" "size|sha256"

# Case 4: wrong provenance binary_sha256.
c4="$tmp/badsha"
make_stage3_repo "$c4"
cur_repo=$c4
cur_fixture=$(cat "$c4/.fixture-path")
zeros=$(printf '%064d' 0)
jq --arg z "$zeros" '.binary_sha256 = $z' "$c4/bootstrap/bin/bdc0-x86_64-linux.provenance.json" > "$tmp/p4.json" &&
  mv "$tmp/p4.json" "$c4/bootstrap/bin/bdc0-x86_64-linux.provenance.json"
run_expect 1 "mismatched provenance binary_sha256 fails" "sha256"

# Case 5: size budget exceeded (tighten policy max to 4 bytes).
c5="$tmp/budget"
make_stage3_repo "$c5"
cur_repo=$c5
cur_fixture=$(cat "$c5/.fixture-path")
jq '.max_binary_bytes = 4' "$c5/bootstrap/bin/policy.json" > "$tmp/p5.json" &&
  mv "$tmp/p5.json" "$c5/bootstrap/bin/policy.json"
run_expect 1 "binary above size budget fails" "schema|budget|max"

# Case 6: stage0 source edited after binary stored.
c6="$tmp/staletree"
make_stage3_repo "$c6"
cur_repo=$c6
cur_fixture=$(cat "$c6/.fixture-path")
printf '// changed after storing\n' >> "$c6/stage0/src/main.zig"
git -C "$c6" add stage0/src/main.zig
git -C "$c6" commit -qm "unrecorded stage0 edit"
run_expect 1 "stage0 edit without binary update fails" "tree"

# Case 7: build.zig edited after binary stored.
c7="$tmp/stalebz"
make_stage3_repo "$c7"
cur_repo=$c7
cur_fixture=$(cat "$c7/.fixture-path")
printf '// changed build recipe\n' >> "$c7/build.zig"
git -C "$c7" add build.zig
git -C "$c7" commit -qm "unrecorded build.zig edit"
run_expect 1 "build.zig edit without binary update fails" "build.zig"

# Case 8: clean rebuild yields different bytes.
c8="$tmp/nondet"
make_stage3_repo "$c8"
cur_repo=$c8
cur_fixture=$(cat "$c8/.fixture-path")
FAKE_ZIG_TAMPER=1
export FAKE_ZIG_TAMPER
run_expect 1 "non-deterministic clean rebuild fails" "rebuild|sha256"
unset FAKE_ZIG_TAMPER

# Case 9: build_command mismatch.
c9="$tmp/badcmd"
make_stage3_repo "$c9"
cur_repo=$c9
cur_fixture=$(cat "$c9/.fixture-path")
jq '.build_command = "zig build -Doptimize=fast"' "$c9/bootstrap/bin/bdc0-x86_64-linux.provenance.json" > "$tmp/p9.json" &&
  mv "$tmp/p9.json" "$c9/bootstrap/bin/bdc0-x86_64-linux.provenance.json"
run_expect 1 "wrong build_command fails" "build_command|schema"

# Case 10: unknown extra provenance key rejected.
c10="$tmp/extrakey"
make_stage3_repo "$c10"
cur_repo=$c10
cur_fixture=$(cat "$c10/.fixture-path")
jq '.extra_note = "unreviewed"' "$c10/bootstrap/bin/bdc0-x86_64-linux.provenance.json" > "$tmp/p10.json" &&
  mv "$tmp/p10.json" "$c10/bootstrap/bin/bdc0-x86_64-linux.provenance.json"
run_expect 1 "unknown provenance key fails strict schema" "schema"

# Case 11: provenance missing next to binary.
c11="$tmp/noprov"
make_stage3_repo "$c11"
cur_repo=$c11
cur_fixture=$(cat "$c11/.fixture-path")
rm "$c11/bootstrap/bin/bdc0-x86_64-linux.provenance.json"
run_expect 1 "missing provenance fails" "without provenance"

# Case 12: stage0 sources exist without stored binary.
c12="$tmp/nobin"
make_stage3_repo "$c12"
cur_repo=$c12
cur_fixture=$(cat "$c12/.fixture-path")
rm "$c12/bootstrap/bin/bdc0-x86_64-linux" "$c12/bootstrap/bin/bdc0-x86_64-linux.provenance.json"
run_expect 1 "stage0 sources without stored binary fails" "is missing"

# Case 13: wrong zig version from ZIG_BIN.
c13="$tmp/zigver"
make_stage3_repo "$c13"
cur_repo=$c13
cur_fixture=$(cat "$c13/.fixture-path")
FAKE_ZIG_VERSION=0.17.2
export FAKE_ZIG_VERSION
run_expect 1 "wrong zig version on PATH fails" "expected pinned"
unset FAKE_ZIG_VERSION

# Case 14: untracked stage0 .zig file present in worktree.
c14="$tmp/untracked"
make_stage3_repo "$c14"
cur_repo=$c14
cur_fixture=$(cat "$c14/.fixture-path")
printf 'pub fn extra() void {}\n' > "$c14/stage0/src/untracked.zig"
run_expect 1 "untracked stage0 source in worktree fails" "untracked"

echo "verify-stored-bdc0-test: 14 of 14 tests passed"
