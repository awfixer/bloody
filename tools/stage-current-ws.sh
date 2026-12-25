#!/bin/sh
# tools/stage-current-ws.sh <dst> [root [members-file]] — stage the minimal post-1b compiler
# bootstrap workspace into <dst> using real directory copies. This is the current-name (.bd /
# package.bd) view for compilers built from this tree. The pinned v0.0.21 seed still needs the
# legacy .blood / blood.* view produced by tools/stage-bootstrap-ws.sh.
set -eu
LC_ALL=C; export LC_ALL

usage() {
    printf 'usage: %s <dst> [root [members-file]]\n' "$0" >&2
    exit 2
}
die() {
    printf 'stage-current-ws.sh: %s\n' "$*" >&2
    exit 1
}

[ $# -ge 1 ] && [ $# -le 3 ] || usage
dst_raw=$1
case $dst_raw in
    '' | *'
'*) die "refusing destination: $dst_raw" ;;
esac
dst=$dst_raw
while :; do
    case $dst in
        /) break ;;
        */) dst=${dst%/} ;;
        *) break ;;
    esac
done
case $dst in
    / | . | .. | */. | */..) die "refusing destination: $dst_raw" ;;
esac

here=$(CDPATH='' cd -P -- "$(dirname -- "$0")" && pwd -P) || die "cannot resolve script directory"
root=${2:-$(CDPATH='' cd -P -- "$here/.." && pwd -P)}
members_file=${3:-$here/bootstrap-members.txt}

[ -d "$root" ] || die "source root is not a directory: $root"
[ -f "$root/package.bd" ] && [ ! -L "$root/package.bd" ] || die "missing or symlinked $root/package.bd"
[ -f "$members_file" ] && [ ! -L "$members_file" ] || die "missing or symlinked $members_file"
root=$(CDPATH='' cd -P -- "$root" && pwd -P) || die "cannot resolve source root: $root"
[ "$root" != "/" ] || die "refusing root source directory: $root"

# Validate every member path before removing an existing destination.
nl='
'
members=''
count=0
while IFS= read -r member || [ -n "$member" ]; do
    trimmed=${member#"${member%%[! 	]*}"}
    case $trimmed in
        '' | '#'*) continue ;;
    esac
    case $member in
        /* | */ | *//* | -* | . | ./* | */. | */./* | .. | ../* | */.. | */../* | *[!A-Za-z0-9._/-]*) die "invalid member path: $member" ;;
    esac
    case "$nl$members" in
        *"$nl$member$nl"*) die "duplicate member path: $member" ;;
    esac
    [ -d "$root/$member" ] && [ ! -L "$root/$member" ] || die "missing or symlinked member directory: $root/$member"
    member_abs=$(CDPATH='' cd -P -- "$root/$member" && pwd -P) || die "cannot resolve member directory: $root/$member"
    [ "$member_abs" = "$root/$member" ] || die "member directory traverses symlink outside layout: $root/$member"
    [ -f "$root/$member/package.bd" ] && [ ! -L "$root/$member/package.bd" ] || die "missing or symlinked $root/$member/package.bd"
    members="$members$member$nl"
    count=$((count + 1))
done < "$members_file"
[ "$count" -gt 0 ] || die "no members listed in $members_file"

rm -rf -- "$dst"
mkdir -p -- "$dst"
cp -Rp -- "$root/package.bd" "$dst/package.bd"

while IFS= read -r member || [ -n "$member" ]; do
    [ -n "$member" ] || continue
    mkdir -p -- "$dst/$(dirname -- "$member")"
    cp -Rp -- "$root/$member" "$dst/$member"
done <<EOF
${members%"$nl"}
EOF

# Write the exact current-name workspace declaration for the staged members.
{
    printf 'Workspace { members: ['
    first=1
    while IFS= read -r member || [ -n "$member" ]; do
        [ -n "$member" ] || continue
        if [ "$first" = 1 ]; then
            first=0
        else
            printf ', '
        fi
        printf '"%s"' "$member"
    done <<EOF
${members%"$nl"}
EOF
    printf '] }\n'
} > "$dst/workspace.bd"
