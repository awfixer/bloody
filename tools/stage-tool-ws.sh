#!/bin/sh
# tools/stage-tool-ws.sh <dst> <app> [root]: stage the workspace one tool release builds from into
# <dst>: std, every package under pkg/ (the members the tool builds named `pkg/**` before the
# rename), and apps/<app>. The copy goes through tools/stage-bootstrap-ws.sh, so <dst> is the
# legacy .blood view the pinned seed loads, and the checkout is not touched. The release build
# jobs call this: .github/release/build.sh and the Windows IR emit step in
# .github/workflows/tool-windows-release.yml.
set -eu
LC_ALL=C; export LC_ALL

usage() {
    printf 'usage: %s <dst> <app> [root]\n' "$0" >&2
    exit 2
}
die() {
    printf 'stage-tool-ws.sh: %s\n' "$*" >&2
    exit 1
}

[ $# -ge 2 ] && [ $# -le 3 ] || usage
dst=$1 app=$2
case $app in
    '' | *[!a-z0-9-]*) die "app must be a lowercase tool name: $app" ;;
esac
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
root=${3:-$here/..}
[ -f "$root/apps/$app/package.bd" ] || die "no such app: $root/apps/$app/package.bd"

members=$(mktemp "${TMPDIR:-/tmp}/stage-tool-ws.XXXXXX") || die "cannot create a members file"
trap 'rm -f -- "$members"' EXIT HUP INT TERM
{
    printf 'std\n'
    (cd "$root" && find pkg -name package.bd -exec dirname {} \; | sort)
    printf 'apps/%s\n' "$app"
} > "$members"
decl=$(awk 'BEGIN { printf "Workspace { members: [" }
    { printf "%s\"%s\"", (NR > 1 ? ", " : ""), $0 }
    END { printf "] }" }' "$members")
sh "$here/stage-bootstrap-ws.sh" "$dst" "$root" "$members" "$decl"
