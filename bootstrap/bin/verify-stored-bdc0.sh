#!/bin/sh
# verify-stored-bdc0.sh [--root <repo-dir>]
#
# W8 (D16, plan section 5): verifies the stored bdc0 binary, its provenance JSON,
# the W0 stage-0 source correspondence, and a clean rebuild with the pinned Zig
# toolchain. Reads policy from bootstrap/bin/policy.json and the toolchain pin
# from bootstrap/zig-toolchain.json.
#
# Pre-Phase-3 behaviour (G2 criterion 9): when neither bootstrap/bin/bdc0-x86_64-linux
# nor provenance nor any stage0/**/*.zig source exists, validates policy.json and
# exits 0 with a notice. Once stage0/**/*.zig exists, the stored binary and its
# provenance are mandatory and must match a clean rebuild byte for byte.
#
# ZIG_BIN overrides the zig executable (default: zig on PATH). CI installs the
# pinned toolchain through .depot/actions/setup-zig, which puts that zig on PATH.
set -eu

die() {
  echo "verify-stored-bdc0: $*" >&2
  exit 1
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

size_of() {
  if stat -c %s "$1" >/dev/null 2>&1; then
    stat -c %s "$1"
  else
    stat -f %z "$1"
  fi
}

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
while [ $# -gt 0 ]; do
  case "$1" in
    --root)
      [ $# -ge 2 ] || die "usage: verify-stored-bdc0.sh [--root <repo-dir>]"
      root=$(cd "$2" && pwd) || die "cannot cd to --root $2"
      shift 2
      ;;
    *) die "unknown argument: $1 (usage: verify-stored-bdc0.sh [--root <repo-dir>])" ;;
  esac
done

command -v jq >/dev/null 2>&1 || die "jq is required"
command -v git >/dev/null 2>&1 || die "git is required"

policy="$root/bootstrap/bin/policy.json"
manifest="$root/bootstrap/zig-toolchain.json"
[ -f "$policy" ] || die "policy missing: $policy"
[ -f "$manifest" ] || die "toolchain manifest missing: $manifest"

bin_rel=$(jq -er '.binary | strings' "$policy") || die "policy.binary missing"
prov_rel=$(jq -er '.provenance | strings' "$policy") || die "policy.provenance missing"
target=$(jq -er '.target | strings' "$policy") || die "policy.target missing"
stage0_dir=$(jq -er '.stage0_dir | strings' "$policy") || die "policy.stage0_dir missing"
max_bytes=$(jq -er '.max_binary_bytes | numbers' "$policy") || die "policy.max_binary_bytes missing"
opt_mode=$(jq -er '.optimize | strings' "$policy") || die "policy.optimize missing"

[ "$bin_rel" = "bootstrap/bin/bdc0-x86_64-linux" ] || die "policy.binary must be bootstrap/bin/bdc0-x86_64-linux"
[ "$prov_rel" = "bootstrap/bin/bdc0-x86_64-linux.provenance.json" ] || die "policy.provenance must be bootstrap/bin/bdc0-x86_64-linux.provenance.json"
[ "$target" = "x86_64-linux" ] || die "policy.target must be x86_64-linux (D8)"
[ "$stage0_dir" = "stage0" ] || die "policy.stage0_dir must be stage0 (Q1)"
case "$max_bytes" in
  ''|*[!0-9]*) die "policy.max_binary_bytes must be a non-negative integer" ;;
esac
[ "$max_bytes" -gt 0 ] || die "policy.max_binary_bytes must be > 0"

jq -e '.schema_version == 1' "$policy" >/dev/null || die "policy.schema_version must be 1"
jq -e '(.build_args | type == "array") and (.build_args | length > 0) and all(.build_args[]; (type == "string") and test("^[A-Za-z0-9_.=/-]+$"))' \
  "$policy" >/dev/null || die "policy.build_args must be a non-empty array of safe tokens"

expected_cmd=$(jq -r '"zig " + (.build_args | join(" "))' "$policy")
first_arg=$(jq -er '.build_args[0]' "$policy")
[ "$first_arg" = "build" ] || die "policy.build_args[0] must be 'build' (install default step)"
has_opt=0
while IFS= read -r a; do
  [ "$a" = "-Doptimize=$opt_mode" ] && has_opt=1
done <<EOF
$(jq -r '.build_args[]' "$policy")
EOF
[ "$has_opt" = 1 ] || die "policy.build_args must contain -Doptimize=$opt_mode"

bin_file="$root/$bin_rel"
prov_file="$root/$prov_rel"
stage0_path="$root/$stage0_dir"

has_bin=0; [ -f "$bin_file" ] && has_bin=1
has_prov=0; [ -f "$prov_file" ] && has_prov=1
has_stage0_src=0
if [ -d "$stage0_path" ] && find "$stage0_path" -type f -name '*.zig' | grep -q .; then
  has_stage0_src=1
fi

if [ "$has_bin" = 0 ] && [ "$has_prov" = 0 ] && [ "$has_stage0_src" = 0 ]; then
  echo "verify-stored-bdc0: pre-Phase-3 mode (no stage0 Zig sources and no stored binary); policy OK, max_binary_bytes=$max_bytes, command='$expected_cmd'"
  exit 0
fi

[ "$has_bin" = 1 ] || die "stage0 sources or provenance exist, but $bin_rel is missing"
[ "$prov_rel" != "" ] || die "unreachable"
[ "$has_prov" = 1 ] || die "stored binary exists without provenance $prov_rel"
[ "$has_stage0_src" = 1 ] || die "stored binary exists without any stage0/**/*.zig sources"

# Strict provenance schema and value validation (unknown keys are rejected).
jq -e --arg bin "$bin_rel" --arg target "$target" --arg cmd "$expected_cmd" --argjson maxb "$max_bytes" '
  def hex40: (type == "string") and test("^[0-9a-f]{40}$");
  def hex64: (type == "string") and test("^[0-9a-f]{64}$");
  (type == "object") and
  ((keys | sort) == ([
    "binary", "binary_bytes", "binary_sha256", "build_command", "build_zig_blob",
    "build_zon_blob", "ci_run_id", "ci_workflow", "schema_version", "source_commit",
    "stage0_tree", "target", "toolchain"
  ] | sort)) and
  (.schema_version == 1) and
  (.binary == $bin) and
  (.target == $target) and
  ((.source_commit | hex40)) and
  ((.stage0_tree | hex40)) and
  ((.build_zig_blob | hex40)) and
  ((.build_zon_blob | hex40)) and
  ((.binary_sha256 | hex64)) and
  ((.binary_bytes | type == "number" and floor == . and . > 0 and . <= $maxb)) and
  ((.ci_run_id | type == "string" and test("^[A-Za-z0-9_]+$"))) and
  ((.ci_workflow | type == "string" and length > 0 and (startswith("/") | not) and (contains("..") | not))) and
  (.build_command == $cmd) and
  ((.toolchain | (type == "object") and
    ((keys | sort) == (["archive_sha256", "manifest_sha256", "zig_version"] | sort)) and
    (.zig_version | type == "string" and length > 0) and
    ((.manifest_sha256 | hex64)) and
    ((.archive_sha256 | hex64))))
' "$prov_file" >/dev/null || die "$prov_rel failed strict schema or value validation (size budget max $max_bytes bytes)"

p_size=$(jq -er '.binary_bytes' "$prov_file")
p_sha=$(jq -er '.binary_sha256' "$prov_file")
p_src_commit=$(jq -er '.source_commit' "$prov_file")
p_stage0_tree=$(jq -er '.stage0_tree' "$prov_file")
p_bz_blob=$(jq -er '.build_zig_blob' "$prov_file")
p_zon_blob=$(jq -er '.build_zon_blob' "$prov_file")
p_zig_ver=$(jq -er '.toolchain.zig_version' "$prov_file")
p_manifest_sha=$(jq -er '.toolchain.manifest_sha256' "$prov_file")
p_archive_sha=$(jq -er '.toolchain.archive_sha256' "$prov_file")

actual_size=$(size_of "$bin_file")
actual_sha=$(sha256_of "$bin_file")
[ "$actual_size" = "$p_size" ] || die "stored binary size $actual_size != provenance binary_bytes $p_size"
[ "$actual_size" -le "$max_bytes" ] || die "stored binary is $actual_size bytes, over budget $max_bytes"
[ "$actual_sha" = "$p_sha" ] || die "stored binary sha256 $actual_sha != provenance $p_sha"

# Toolchain pin correspondence: version, archive digest, and manifest file digest.
m_ver=$(jq -er '.version' "$manifest") || die "manifest .version missing"
m_status=$(jq -er '.targets["x86_64-linux"].status' "$manifest") || die "manifest target status missing"
m_archive_sha=$(jq -er '.targets["x86_64-linux"].sha256' "$manifest") || die "manifest archive sha missing"
[ "$m_status" = "gated" ] || die "target x86_64-linux must be gated in zig-toolchain.json"
[ "$p_zig_ver" = "$m_ver" ] || die "provenance zig_version $p_zig_ver != manifest $m_ver"
[ "$p_archive_sha" = "$m_archive_sha" ] || die "provenance archive_sha256 != manifest sha256 for x86_64-linux"
m_file_sha=$(sha256_of "$manifest")
[ "$p_manifest_sha" = "$m_file_sha" ] || die "provenance toolchain.manifest_sha256 != sha256 of bootstrap/zig-toolchain.json"

# Git source correspondence: recorded commit must exist, be an ancestor of HEAD,
# and its stage0 tree and build files must match HEAD's exactly.
git -C "$root" cat-file -e "$p_src_commit^{commit}" 2>/dev/null ||
  die "source_commit $p_src_commit not found (CI must checkout with fetch-depth: 0)"
[ "$(git -C "$root" cat-file -t "$p_src_commit")" = "commit" ] || die "source_commit is not a commit"
git -C "$root" merge-base --is-ancestor "$p_src_commit" HEAD ||
  die "source_commit $p_src_commit is not an ancestor of HEAD (fetch full history)"

head_stage0_tree=$(git -C "$root" rev-parse --verify "HEAD:$stage0_dir") || die "cannot resolve HEAD:$stage0_dir"
src_stage0_tree=$(git -C "$root" rev-parse --verify "$p_src_commit:$stage0_dir") || die "cannot resolve $p_src_commit:$stage0_dir"
[ "$head_stage0_tree" = "$p_stage0_tree" ] || die "HEAD $stage0_dir tree $head_stage0_tree != provenance $p_stage0_tree (rebuild and update stored binary)"
[ "$src_stage0_tree" = "$p_stage0_tree" ] || die "source_commit $stage0_dir tree $src_stage0_tree != provenance $p_stage0_tree"

head_bz=$(git -C "$root" rev-parse --verify "HEAD:build.zig") || die "cannot resolve HEAD:build.zig"
src_bz=$(git -C "$root" rev-parse --verify "$p_src_commit:build.zig") || die "cannot resolve $p_src_commit:build.zig"
[ "$head_bz" = "$p_bz_blob" ] || die "HEAD build.zig blob != provenance build_zig_blob"
[ "$src_bz" = "$p_bz_blob" ] || die "source_commit build.zig blob != provenance build_zig_blob"

head_zon=$(git -C "$root" rev-parse --verify "HEAD:build.zig.zon") || die "cannot resolve HEAD:build.zig.zon"
src_zon=$(git -C "$root" rev-parse --verify "$p_src_commit:build.zig.zon") || die "cannot resolve $p_src_commit:build.zig.zon"
[ "$head_zon" = "$p_zon_blob" ] || die "HEAD build.zig.zon blob != provenance build_zon_blob"
[ "$src_zon" = "$p_zon_blob" ] || die "source_commit build.zig.zon blob != provenance build_zon_blob"

# Worktree correspondence: no uncommitted or untracked stage-0 source/build inputs,
# so the clean rebuild compiles exactly the trees verified above.
porcelain=$(git -C "$root" status --porcelain --untracked-files=all -- "$stage0_dir" build.zig build.zig.zon)
[ -z "$porcelain" ] || die "uncommitted or untracked stage0/build inputs present:\n$porcelain"

# Clean rebuild with isolated caches and prefix, deterministic flags from policy.
zig_bin=${ZIG_BIN:-zig}
[ -x "$zig_bin" ] || command -v "$zig_bin" >/dev/null 2>&1 || die "zig executable not found: $zig_bin"
reported_ver=$("$zig_bin" version)
[ "$reported_ver" = "$p_zig_ver" ] || die "zig on PATH reports $reported_ver, expected pinned $p_zig_ver"

work=$(mktemp -d "${TMPDIR:-/tmp}/verify-bdc0.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/prefix" "$work/local-cache" "$work/global-cache"

args_file="$work/build-args.txt"
jq -r '.build_args[]' "$policy" > "$args_file"
set --
while IFS= read -r a; do
  [ -n "$a" ] && set -- "$@" "$a"
done < "$args_file"

unset BDC_CC BDC_CPU BDC_LTO
if ! (
  cd "$root" || exit 1
  SOURCE_DATE_EPOCH=0 LC_ALL=C TZ=UTC ZIG_GLOBAL_CACHE_DIR="$work/global-cache" \
    "$zig_bin" "$@" --cache-dir "$work/local-cache" --prefix "$work/prefix"
); then
  die "clean rebuild failed: zig $expected_cmd"
fi

rebuilt="$work/prefix/bin/bdc0"
[ -f "$rebuilt" ] || die "clean rebuild did not install $rebuilt (build.zig must install artifact named bdc0)"
rebuilt_size=$(size_of "$rebuilt")
rebuilt_sha=$(sha256_of "$rebuilt")
[ "$rebuilt_sha" = "$p_sha" ] || die "clean rebuild sha256 $rebuilt_sha != provenance/stored $p_sha (stored binary is stale or build is non-deterministic)"
[ "$rebuilt_size" = "$actual_size" ] || die "clean rebuild size $rebuilt_size != stored size $actual_size"
cmp -s "$bin_file" "$rebuilt" || die "cmp reports stored binary and clean rebuild differ"

echo "verify-stored-bdc0: OK: $rebuilt_size bytes sha256=$rebuilt_sha matches clean rebuild (seed=0, fresh caches)"
