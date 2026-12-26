#!/bin/sh
# zig-fetch.sh <target> <dest-dir>
#
# Fetches the Zig toolchain that bootstrap/zig-toolchain.json pins for <target>,
# checks the archive's SHA-256 against the manifest before anything is unpacked,
# unpacks it under <dest-dir>, and prints the absolute path of the directory that
# holds the `zig` binary. The binary must report exactly the pinned version.
#
# A target whose status is not "gated" is refused unless BDC_ZIG_ALLOW_UNGATED=1.
# BDC_ZIG_MANIFEST overrides the manifest path; bootstrap/zig-fetch-test.sh uses
# it to serve a stand-in archive over file:// URLs.
set -eu

die() {
  echo "zig-fetch: $*" >&2
  exit 1
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

[ $# -eq 2 ] || die "usage: zig-fetch.sh <target> <dest-dir>"
target=$1
dest=$2
command -v jq >/dev/null 2>&1 || die "jq is required"
manifest=${BDC_ZIG_MANIFEST:-$(cd "$(dirname "$0")" && pwd)/zig-toolchain.json}
[ -f "$manifest" ] || die "manifest not found: $manifest"

version=$(jq -er '.version' "$manifest") || die "$manifest has no version"
status=$(jq -er --arg t "$target" '.targets[$t].status' "$manifest") ||
  die "$manifest has no target $target"
url=$(jq -er --arg t "$target" '.targets[$t].archive' "$manifest") ||
  die "$manifest has no archive for $target"
sha=$(jq -er --arg t "$target" '.targets[$t].sha256' "$manifest") ||
  die "$manifest has no sha256 for $target"
printf '%s' "$sha" | grep -Eq '^[0-9a-f]{64}$' || die "invalid sha256 for $target in $manifest"
if [ "$status" != gated ] && [ "${BDC_ZIG_ALLOW_UNGATED:-0}" != 1 ]; then
  die "$target is $status (D8); set BDC_ZIG_ALLOW_UNGATED=1 to fetch it anyway"
fi

archive=${url##*/}
case "$archive" in
  *.tar.xz) stem=${archive%.tar.xz} ;;
  *.zip) stem=${archive%.zip} ;;
  *) die "unsupported archive type: $archive" ;;
esac

mkdir -p "$dest"
dest=$(cd "$dest" && pwd)
cd "$dest"
rm -f "$archive"
curl -fsSL --retry 3 --retry-delay 2 -o "$archive" "$url" || die "download failed: $url"

actual=$(sha256_of "$archive")
if [ "$actual" != "$sha" ]; then
  rm -f "$archive"
  die "$archive has SHA-256 $actual, expected $sha"
fi
echo "zig-fetch: $archive SHA-256 OK" >&2

rm -rf -- "$stem"
case "$archive" in
  *.tar.xz) tar -xJf "$archive" ;;
  *.zip)
    command -v unzip >/dev/null 2>&1 || die "unzip is required for $archive"
    unzip -q "$archive"
    ;;
esac
[ -x "$stem/zig" ] || die "$archive did not unpack $stem/zig"
reported=$("$stem/zig" version)
[ "$reported" = "$version" ] || die "$stem/zig reports $reported, expected $version"
printf '%s\n' "$dest/$stem"
