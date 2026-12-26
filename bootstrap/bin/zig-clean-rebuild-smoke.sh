#!/bin/sh
# zig-clean-rebuild-smoke.sh
#
# Proves on CI (never run locally; AGENTS.md) that the pinned Zig toolchain with
# the W8 canonical flags builds a small fixture byte-identically from two fully
# isolated caches and prefixes, and that the comparison step detects a changed
# binary. Also validates the exact `zig build` flags W8 uses against the pinned
# Zig release's CLI (`-Dtarget`, lowercase `-Doptimize`, `--seed`, `--cache-dir`,
# `--prefix`, and `ZIG_GLOBAL_CACHE_DIR`).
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

proj="$tmp/proj"
mkdir -p "$proj/src"
# Same std.Build shape as root build.zig (standardTargetOptions, standardOptimizeOption,
# createModule, addExecutable, addInstallArtifact) so flag compatibility is direct.
cat > "$proj/build.zig" <<'ZIG'
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    const exe = b.addExecutable(.{ .name = "smoke", .root_module = mod });
    const inst = b.addInstallArtifact(exe, .{});
    b.getInstallStep().dependOn(&inst.step);
}
ZIG
cat > "$proj/src/main.zig" <<'ZIG'
const table = [_]u8{ 0x42, 0x6c, 0x6f, 0x6f, 0x64, 0x79 };

pub fn main() u8 {
    var sum: u8 = 0;
    for (table) |b| sum +%= b;
    return sum;
}
ZIG

run_clean_build() {
  tag=$1
  mkdir -p "$tmp/l-$tag" "$tmp/g-$tag" "$tmp/p-$tag"
  (
    cd "$proj" || exit 1
    unset BDC_CC BDC_CPU BDC_LTO
    SOURCE_DATE_EPOCH=0 LC_ALL=C TZ=UTC ZIG_GLOBAL_CACHE_DIR="$tmp/g-$tag" \
      "$zig_bin" build -Dtarget=x86_64-linux -Doptimize=safe --seed 0 \
      --cache-dir "$tmp/l-$tag" --prefix "$tmp/p-$tag" --color off
  )
}

run_clean_build one
run_clean_build two

b1="$tmp/p-one/bin/smoke"
b2="$tmp/p-two/bin/smoke"
[ -f "$b1" ] || die "first clean build produced no binary at $b1"
[ -f "$b2" ] || die "second clean build produced no binary at $b2"
s1=$(sha256_of "$b1")
s2=$(sha256_of "$b2")
[ "$s1" = "$s2" ] || die "two clean builds differ: $s1 vs $s2 (stored-binary rebuild verification needs investigation)"
cmp -s "$b1" "$b2" || die "cmp reports two clean builds differ"

# Negative control: a one-line append must fail comparison.
cp "$b2" "$tmp/p-two/bin/smoke-tampered"
printf 'changed\n' >> "$tmp/p-two/bin/smoke-tampered"
if cmp -s "$b1" "$tmp/p-two/bin/smoke-tampered"; then
  die "negative control failed: tampered binary compared equal"
fi

echo "zig-clean-rebuild-smoke: OK: two isolated-cache zig 0.17.1 builds are byte-identical ($(wc -c < "$b1" | tr -d ' ') bytes, sha256=$s1); tamper detected"
