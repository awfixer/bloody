#!/bin/sh
# zig-clean-rebuild-smoke.sh
#
# Runs on CI only (never locally; AGENTS.md). Proves on the pinned Zig 0.17.1 toolchain
# that the W8 canonical flags (with `-Dstrip=true` and `--seed=0`) produce a byte-identical
# binary from:
#   - two completely different absolute build-root directories,
#   - two fresh, separate local and global caches,
#   - two separate install prefixes.
# Also runs a small non-stripped diagnostic matrix and prints its SHA-256 values so the
# exact cause of non-stripped path dependence (and parallel-order effects, if any) is
# recorded in CI logs for W7 stage equality. Fails if canonical builds differ or if a
# one-byte tamper is not detected by `cmp`.
set -eu

die() {
  echo "zig-clean-rebuild-smoke: $*" >&2
  exit 1
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

here=$(cd "$(dirname "$0")" && pwd)
manifest="$here/../zig-toolchain.json"
pinned_ver=$(jq -er '.version' "$manifest") || die "cannot read version from manifest"
zig_bin=${ZIG_BIN:-zig}
actual_ver=$("$zig_bin" version)
[ "$actual_ver" = "$pinned_ver" ] || die "zig version $actual_ver != pinned $pinned_ver"

tmp=$(mktemp -d "${TMPDIR:-/tmp}/zig-rebuild-smoke.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

make_proj() {
  p=$1
  mkdir -p "$p/src"
  # Same std.Build shape as root build.zig, plus a standard `b.option(bool, "strip", ...)`
  # option passed to createModule's `.strip` field (verified present in Module.zig).
  cat > "$p/build.zig" <<'ZIG'
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const strip = b.option(bool, "strip", "Omit debug symbols") orelse false;
    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .strip = strip,
    });
    const exe = b.addExecutable(.{ .name = "smoke", .root_module = mod });
    const inst = b.addInstallArtifact(exe, .{});
    b.getInstallStep().dependOn(&inst.step);
}
ZIG
  cat > "$p/src/main.zig" <<'ZIG'
const table = [_]u8{ 0x42, 0x6c, 0x6f, 0x6f, 0x64, 0x79 };

pub fn main() u8 {
    var sum: u8 = 0;
    for (table) |b| sum +%= b;
    return sum;
}
ZIG
}

build_one() {
  # $1 = label, $2 = proj dir, $3 = strip (true|false), $4 = extra flags or ""
  label=$1
  p=$2
  st=$3
  extra=$4
  mkdir -p "$tmp/l-$label" "$tmp/g-$label" "$tmp/out-$label"
  (
    cd "$p" || exit 1
    unset BDC_CC BDC_CPU BDC_LTO
    if [ -n "$extra" ]; then
      SOURCE_DATE_EPOCH=0 LC_ALL=C TZ=UTC ZIG_GLOBAL_CACHE_DIR="$tmp/g-$label" \
        "$zig_bin" build -Dtarget=x86_64-linux -Doptimize=safe -Dstrip="$st" --seed=0 $extra \
        --cache-dir "$tmp/l-$label" --prefix "$tmp/out-$label" --color off
    else
      SOURCE_DATE_EPOCH=0 LC_ALL=C TZ=UTC ZIG_GLOBAL_CACHE_DIR="$tmp/g-$label" \
        "$zig_bin" build -Dtarget=x86_64-linux -Doptimize=safe -Dstrip="$st" --seed=0 \
        --cache-dir "$tmp/l-$label" --prefix "$tmp/out-$label" --color off
    fi
  ) || die "build $label failed"
  f="$tmp/out-$label/bin/smoke"
  [ -f "$f" ] || die "build $label produced no binary"
  printf '%s\n' "$(sha256_of "$f")"
}

proj_a="$tmp/projA"
proj_b="$tmp/projB"
make_proj "$proj_a"
make_proj "$proj_b"

echo "zig-clean-rebuild-smoke: running canonical stripped builds across distinct build roots and fresh caches..."
p1=$(build_one p1 "$proj_a" true "")
p2=$(build_one p2 "$proj_b" true "")

echo "zig-clean-rebuild-smoke: running non-stripped diagnostic matrix (informational root-cause data)..."
n_cross_a=$(build_one n_cross_a "$proj_a" false "")
n_cross_b=$(build_one n_cross_b "$proj_b" false "")
# Reuse exact cache/prefix directory PATHS as n_cross_a after removing their contents (cold caches, same strings).
rm -rf "$tmp/l-n_cross_a" "$tmp/g-n_cross_a" "$tmp/out-n_cross_a"
n_same_a=$(build_one n_cross_a "$proj_a" false "")

echo "zig-clean-rebuild-smoke: sha256 summary"
echo "  canonical strip p1 (projA, fresh caches): $p1"
echo "  canonical strip p2 (projB, fresh caches): $p2"
echo "  non-strip cross-a  (projA):               $n_cross_a"
echo "  non-strip cross-b  (projB):               $n_cross_b"
echo "  non-strip same-a   (projA, same paths):   $n_same_a"

if [ "$n_cross_a" = "$n_same_a" ] && [ "$n_cross_a" != "$n_cross_b" ]; then
  echo "zig-clean-rebuild-smoke: diagnosis: non-stripped differences are path-embedded (same paths match, different paths differ)."
elif [ "$n_cross_a" != "$n_same_a" ]; then
  echo "zig-clean-rebuild-smoke: diagnosis: non-stripped builds differ even at identical paths with cold caches (compiler RNG or parallel ordering)."
else
  echo "zig-clean-rebuild-smoke: diagnosis: non-stripped cross-path builds happened to match this run."
fi

[ "$p1" = "$p2" ] || die "canonical -Dstrip=true builds are NOT byte-identical across build roots and fresh caches ($p1 vs $p2)"

p1_bin="$tmp/out-p1/bin/smoke"
cp "$p1_bin" "$tmp/tampered"
printf 'tamper\n' >> "$tmp/tampered"
if cmp -s "$p1_bin" "$tmp/tampered"; then
  die "negative control failed: tampered binary compared equal"
fi

echo "zig-clean-rebuild-smoke: OK: canonical stripped builds byte-identical across distinct build roots and fresh caches ($(wc -c < "$p1_bin" | tr -d ' ') bytes, sha256=$p1); tamper detected"
