#!/bin/sh
# zig-fetch-test.sh: checks bootstrap/zig-fetch.sh without network access.
#
# A stand-in archive (a shell script named zig that reports the pinned version) is
# served over file:// URLs. The test checks that a matching SHA-256 unpacks and
# prints the binary directory, that a mismatched SHA-256 is refused before anything
# is unpacked, that an unknown target and an ungated target are refused, and that
# the real manifest is well formed.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
fetch="$here/zig-fetch.sh"
manifest="$here/zig-toolchain.json"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/zig-fetch-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "zig-fetch-test: FAIL: $*" >&2
  exit 1
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

version=$(jq -er '.version' "$manifest")
stem="zig-x86_64-linux-$version"

mkdir -p "$tmp/src/$stem"
printf '#!/bin/sh\n[ "$1" = version ] && echo %s\n' "$version" > "$tmp/src/$stem/zig"
chmod +x "$tmp/src/$stem/zig"
(cd "$tmp/src" && tar -cJf "$tmp/$stem.tar.xz" "$stem")
good_sha=$(sha256_of "$tmp/$stem.tar.xz")
url="file://$tmp/$stem.tar.xz"

jq --arg url "$url" --arg sha "$good_sha" \
  '.targets["x86_64-linux"].archive = $url | .targets["x86_64-linux"].sha256 = $sha' \
  "$manifest" > "$tmp/good.json"
jq --arg url "$url" --arg sha "$(printf '%064d' 0)" \
  '.targets["x86_64-linux"].archive = $url | .targets["x86_64-linux"].sha256 = $sha' \
  "$manifest" > "$tmp/bad.json"

got=$(BDC_ZIG_MANIFEST="$tmp/good.json" sh "$fetch" x86_64-linux "$tmp/ok") ||
  fail "a matching checksum was refused"
[ "${got##*/}" = "$stem" ] || fail "unexpected directory: $got"
[ "$("$got/zig" version)" = "$version" ] || fail "the unpacked zig reports the wrong version"
echo "zig-fetch-test: matching checksum unpacks and reports $version"

if BDC_ZIG_MANIFEST="$tmp/bad.json" sh "$fetch" x86_64-linux "$tmp/bad" >/dev/null 2>&1; then
  fail "a mismatched checksum was accepted"
fi
[ ! -e "$tmp/bad/$stem" ] || fail "a mismatched checksum still unpacked the archive"
echo "zig-fetch-test: mismatched checksum refused before unpacking"

if BDC_ZIG_MANIFEST="$manifest" sh "$fetch" riscv64-plan9 "$tmp/none" >/dev/null 2>&1; then
  fail "an unknown target was accepted"
fi
echo "zig-fetch-test: unknown target refused"

if BDC_ZIG_MANIFEST="$manifest" sh "$fetch" aarch64-macos "$tmp/none" >/dev/null 2>&1; then
  fail "an ungated target was fetched without BDC_ZIG_ALLOW_UNGATED"
fi
echo "zig-fetch-test: ungated target refused without BDC_ZIG_ALLOW_UNGATED"

jq -e --arg v "$version" '
  (.version == "0.17.1") and
  (.targets["x86_64-linux"].status == "gated") and
  ([.targets[] | .sha256 | test("^[0-9a-f]{64}$")] | all) and
  ([.targets[] | .archive | contains("-" + $v + ".")] | all)
' "$manifest" >/dev/null || fail "the pinned manifest is malformed"
echo "zig-fetch-test: pinned manifest is well formed"

echo "zig-fetch-test: PASS"
