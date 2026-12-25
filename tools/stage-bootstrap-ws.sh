#!/bin/sh
# tools/stage-bootstrap-ws.sh <dst> [root [members-file [workspace-decl]]] — stage the
# minimal compiler bootstrap workspace listed in tools/bootstrap-members.txt into <dst>
# using real directory copies (never symlinks), leaving the git checkout untouched.
# Optional 3rd/4th arguments override the members file and the generated workspace
# declaration for trimmed workflows such as bench-receipts.
#
# The pinned seed only understands the legacy .blood names. A post-rename source
# tree (.bd sources, package.bd/workspace.bd manifests) is therefore staged as a
# legacy old-name view: .bd files are renamed to .blood, manifest path
# extensions are translated back to .blood, and the Phase 1b-renamed `bloody`
# realm names are translated back to `blood` (see below). Pre-rename trees are
# copied as-is. This translation is temporary migration scaffolding for Phase 1;
# remove it once the seed-free Zig bootstrap replaces the pinned seed in Phase 4.
set -eu
LC_ALL=C; export LC_ALL

usage() {
    printf 'usage: %s <dst> [root [members-file [workspace-decl]]]\n' "$0" >&2
    exit 2
}
die() {
    printf 'stage-bootstrap-ws.sh: %s\n' "$*" >&2
    exit 1
}

# Resolve an existing directory physically (`-P` so `symlink/..` is never
# collapsed lexically before chdir). Prefixes relative paths with `./` so
# a literal `-` directory never resolves to `$OLDPWD` or triggers CDPATH.
cd_phys() {
    [ -n "$1" ] || return 1
    case $1 in
        /*) _cp=$(cd -P -- "$1" && pwd -P && printf x) || return 1 ;;
        *)  _cp=$(cd -P -- "./$1" && pwd -P && printf x) || return 1 ;;
    esac
    _cp=${_cp%x}
    _cp=${_cp%?}
    case $_cp in
        *'
'*) return 1 ;;
    esac
    printf '%s
' "$_cp"
}

# Resolve a path (which may not exist yet) to a canonical physical path by
# resolving its nearest existing ancestor via `cd_phys`. Refuses `..` traversal
# inside the non-existent suffix so paths cannot silently escape.
resolve_abs() {
    raw=$1
    p=$raw
    while :; do
        case $p in
            /) break ;;
            */) p=${p%/} ;;
            *) break ;;
        esac
    done
    tail=''
    while [ ! -e "$p" ] && [ ! -L "$p" ]; do
        base=$(basename -- "$p")
        parent=$(dirname -- "$p")
        case $base in
            ..) die "refusing '..' through nonexistent path: $raw" ;;
            . | '') ;;
            *) tail="/$base$tail" ;;
        esac
        [ "$parent" = "$p" ] && break
        p=$parent
    done
    if [ -d "$p" ]; then
        base_abs=$(cd_phys "$p") || die "cannot resolve path: $raw"
    else
        parent=$(dirname -- "$p")
        base=$(basename -- "$p")
        parent_abs=$(cd_phys "$parent") || die "cannot resolve path: $raw"
        case $parent_abs in
            /) base_abs="/$base" ;;
            *) base_abs="$parent_abs/$base" ;;
        esac
    fi
    case $base_abs in
        /) printf '/%s\n' "${tail#/}" ;;
        *) printf '%s%s\n' "$base_abs" "$tail" ;;
    esac
}

check_dst_safe() {
    cand=$1
    [ "$cand" != "/" ] || die "refusing root destination: $dst_raw"
    case "$cand/" in
        "$root_abs/"*) die "destination must be outside source root: $dst_raw" ;;
    esac
    case "$root_abs/" in
        "$cand/"*) die "destination must not contain source root: $dst_raw" ;;
    esac
}

[ $# -ge 1 ] && [ $# -le 4 ] || usage
dst_raw=$1
case $dst_raw in
    '' | *'
'*) die "refusing destination: $dst_raw" ;;
esac
# Strip trailing slashes (preserving '/') so `rm -rf` never behaves differently
# on a symlinked directory with a trailing slash.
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

here=$(cd_phys "$(dirname -- "$0")") || die "cannot resolve script directory"
root=${2:-$(cd_phys "$here/..")}
members_file=${3:-$here/bootstrap-members.txt}
workspace_decl=${4:-'Workspace { members: ["std", "compiler", "pkg/*"] }'}
case $workspace_decl in
    *'
'*) die "workspace declaration must be a single line" ;;
esac

[ -d "$root" ] || die "source root is not a directory: $root"
if [ -f "$root/package.bd" ] && [ ! -L "$root/package.bd" ]; then
    if [ -e "$root/package.blood" ] || [ -L "$root/package.blood" ]; then
        die "ambiguous root manifests: both package.blood and package.bd exist in $root"
    fi
    source_ext=bd
    root_manifest=package.bd
elif [ -f "$root/package.blood" ] && [ ! -L "$root/package.blood" ]; then
    source_ext=blood
    root_manifest=package.blood
else
    die "missing or symlinked $root/package.blood or $root/package.bd"
fi
if [ "$source_ext" = bd ]; then
    member_manifest=package.bd
else
    member_manifest=package.blood
fi
[ -f "$members_file" ] && [ ! -L "$members_file" ] || die "missing or symlinked $members_file"

root_abs=$(cd_phys "$root") || die "cannot resolve source root: $root"
[ "$root_abs" != "/" ] || die "refusing root source directory: $root"

dst_abs=$(resolve_abs "$dst")
check_dst_safe "$dst_abs"
# If $dst itself is a symlink (e.g. a link inside $root pointing outside),
# also check the symlink entry's own location so `rm -rf` cannot remove it from $root.
if [ -L "$dst" ]; then
    dst_parent_abs=$(cd_phys "$(dirname -- "$dst")") || die "cannot resolve path: $dst_raw"
    dst_base=$(basename -- "$dst")
    case $dst_parent_abs in
        /) dst_link_abs="/$dst_base" ;;
        *) dst_link_abs="$dst_parent_abs/$dst_base" ;;
    esac
    check_dst_safe "$dst_link_abs"
fi

# Validate every member path (real directory physically inside $root_abs, no symlinks
# or duplicates) before removing an existing destination.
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
    member_abs=$(cd_phys "$root/$member") || die "cannot resolve member directory: $root/$member"
    [ "$member_abs" = "$root_abs/$member" ] || die "member directory traverses symlink outside layout: $root/$member"
    [ -f "$root/$member/$member_manifest" ] && [ ! -L "$root/$member/$member_manifest" ] || die "missing or symlinked $root/$member/$member_manifest"
    members="$members$member$nl"
    count=$((count + 1))
done < "$members_file"

[ "$count" -gt 0 ] || die "no members listed in $members_file"

rm -rf -- "$dst"
mkdir -p -- "$dst"

# Probe --reflink=auto (GNU/Linux) then -cp (BSD/macOS APFS clonefile) on the root
# manifest, falling back cleanly to portable cp -Rp without hiding real copy errors
# on member directories. The staged root manifest always uses the legacy name.
copy_mode=portable
if cp -a --reflink=auto -- "$root/$root_manifest" "$dst/package.blood" 2>/dev/null; then
    copy_mode=reflink
elif cp -cp -- "$root/$root_manifest" "$dst/package.blood" 2>/dev/null; then
    copy_mode=clone
else
    cp -p -- "$root/$root_manifest" "$dst/package.blood"
fi

while IFS= read -r member || [ -n "$member" ]; do
    [ -n "$member" ] || continue
    mkdir -p -- "$dst/$(dirname -- "$member")"
    if [ "$copy_mode" = reflink ]; then
        cp -a --reflink=auto -- "$root/$member" "$dst/$member"
    elif [ "$copy_mode" = clone ]; then
        cp -cRp -- "$root/$member" "$dst/$member"
    else
        cp -Rp -- "$root/$member" "$dst/$member"
    fi
done <<EOF
${members%"$nl"}
EOF

if [ "$source_ext" = bd ]; then
    # Translate staged .bd files and manifests into the legacy .blood view the
    # pinned seed loads. Rename first, then translate realm names, then rewrite
    # path literals in manifests.
    bd_list="$dst/.stage-bd-files.$$"
    find "$dst" -type f -name '*.bd' -print > "$bd_list" || die "cannot enumerate .bd files in $dst"
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        legacy=${f%.bd}.blood
        if [ -e "$legacy" ] || [ -L "$legacy" ]; then
            rm -f -- "$bd_list"
            die "cannot translate $f: legacy path $legacy already exists"
        fi
        mv -- "$f" "$legacy" || {
            rm -f -- "$bd_list"
            die "cannot rename $f to $legacy"
        }
    done < "$bd_list"

    # Translate the Phase 1b-renamed `bloody` realm names back to the legacy
    # `blood` names the pinned seed requires. The seed binds the compiler realm
    # (and, with it, the sealed std.rt runtime interface) to the source
    # namespace `blood`/`blood.*`, so namespace declarations, qualified
    # references, and the workspace entry must say `blood` again in the staged
    # view. The source translation below is token-aware: `bloody` tokens in
    # code (including code inside `${...}` string holes) and their word-final
    # migration repair (`ws_bloody.` -> `ws_blood.`, `w_norm_bloody` ->
    # `w_norm_blood`) become legacy `blood`, while string text, comments,
    # `bloody_*` identifiers, `bloody$` symbols, `BDC_*` env names, and `.bdc`
    # state names stay on the new spelling. That keeps the produced compiler's
    # embedded cold-prefix table, realm checks, diagnostics, schema names,
    # `source_filename`, and layout/symbol domains on the new tree spelling even
    # though the seed links the staged compiler itself against legacy names.
    # Manifests translate legacy names in strings too because package/entry
    # names are string fields. The tiny set of compile-time path/declared-use
    # strings in compiler/derive/map_ids.bd and compiler/eval/*.bd must name
    # the staged `blood.*` declarations while the seed expands derives, so they
    # are translated explicitly after the token scan.
    # $dst/package.blood (the root manifest, staged directly from package.bd)
    # is not in $bd_list, so it is translated explicitly alongside.
    { cat -- "$bd_list"; printf '%s\n' "$dst/package.blood"; } > "$bd_list.all.$$" ||
        die "cannot collect files for realm translation"
    realm_awk="$dst/.stage-realm-translate.awk.$$"
    cat > "$realm_awk" <<'STAGE_REALM_AWK'
BEGIN {
    sq = sprintf("%c", 39)
    dq = "\""
    sp = 1
    mode[1] = "N"
    depth[1] = 0
    aux[1] = 0
    pat_str = "\\\\|\\$|\"|" sq
    pat_code = "\"|" sq "|//|r#*\"" "|bloody"
    pat_hole = "\\{|\\}|\"|" sq "|//|r#*\"" "|bloody"
}
{
    line = $0
    n = length(line)
    if (mode[sp] == "N" && (line ~ /^[ \t]*\/\// || (index(line, "bloody") == 0 && index(line, dq) == 0 && index(line, sq) == 0))) {
        print line
        next
    }
    out = ""
    i = 1
    while (i <= n) {
        m = mode[sp]
        if (m == "S" || m == "B") {
            rest = substr(line, i)
            if (!match(rest, pat_str)) {
                out = out rest
                i = n + 1
                continue
            }
            abs = i + RSTART - 1
            out = out substr(rest, 1, RSTART - 1)
            c = substr(line, abs, 1)
            if (c == "\\") {
                if (abs + 1 <= n) out = out substr(line, abs, 2)
                else out = out "\\"
                i = abs + 2
            } else if (c == dq) {
                if (m == "B" && substr(line, abs, 3) == dq dq dq) {
                    out = out dq dq dq
                    sp--
                    i = abs + 3
                } else if (m == "S") {
                    out = out dq
                    sp--
                    i = abs + 1
                } else {
                    out = out dq
                    i = abs + 1
                }
            } else {
                nxt = (abs + 1 <= n ? substr(line, abs + 1, 1) : "")
                if (nxt == "$") {
                    out = out "$$"
                    i = abs + 2
                } else if (nxt == "{") {
                    out = out "${"
                    sp++
                    mode[sp] = "H"
                    depth[sp] = 1
                    aux[sp] = 0
                    i = abs + 2
                } else if (nxt ~ /[A-Za-z_]/) {
                    j = abs + 2
                    while (j <= n && substr(line, j, 1) ~ /[A-Za-z0-9_]/) j++
                    name = substr(line, abs + 1, j - (abs + 1))
                    delim = (j <= n ? substr(line, j, 1) : "")
                    if (name ~ /bloody$/ && (delim == "" || delim !~ /[A-Za-z0-9_$]/)) {
                        name = substr(name, 1, length(name) - 6) "blood"
                    }
                    out = out "$" name
                    i = j
                } else {
                    out = out "$"
                    i = abs + 1
                }
            }
        } else if (m == "R") {
            closer = dq
            for (k = 1; k <= aux[sp]; k++) closer = closer "#"
            rest = substr(line, i)
            p = index(rest, closer)
            if (p == 0) {
                out = out rest
                i = n + 1
            } else {
                out = out substr(rest, 1, p - 1 + length(closer))
                sp--
                i = i + p - 1 + length(closer)
            }
        } else {
            rest = substr(line, i)
            pat = (m == "H" ? pat_hole : pat_code)
            if (!match(rest, pat)) {
                out = out rest
                i = n + 1
                continue
            }
            abs = i + RSTART - 1
            out = out substr(rest, 1, RSTART - 1)
            tok = substr(line, abs, RLENGTH)
            if (tok == "//") {
                out = out substr(line, abs)
                i = n + 1
            } else if (tok == "bloody") {
                nxt = (abs + 6 <= n ? substr(line, abs + 6, 1) : "")
                if (nxt != "" && nxt ~ /[A-Za-z0-9_$]/) out = out "bloody"
                else out = out "blood"
                i = abs + 6
            } else if (tok == dq) {
                if (substr(line, abs, 3) == dq dq dq) {
                    out = out dq dq dq
                    sp++
                    mode[sp] = "B"
                    depth[sp] = 0
                    aux[sp] = 0
                    i = abs + 3
                } else {
                    out = out dq
                    sp++
                    mode[sp] = "S"
                    depth[sp] = 0
                    aux[sp] = 0
                    i = abs + 1
                }
            } else if (tok == sq) {
                j = abs + 1
                while (j <= n) {
                    c = substr(line, j, 1)
                    if (c == "\\") { j += 2; continue }
                    if (c == sq) { j += 1; break }
                    j += 1
                }
                if (j > n + 1) j = n + 1
                out = out substr(line, abs, j - abs)
                i = j
            } else if (m == "H" && tok == "{") {
                out = out "{"
                depth[sp]++
                i = abs + 1
            } else if (m == "H" && tok == "}") {
                out = out "}"
                depth[sp]--
                i = abs + 1
                if (depth[sp] <= 0) sp--
            } else if (substr(tok, 1, 1) == "r" && substr(tok, length(tok), 1) == dq) {
                prev = (abs > 1 ? substr(line, abs - 1, 1) : "")
                if (prev != "" && prev ~ /[A-Za-z0-9_]/) {
                    out = out "r"
                    i = abs + 1
                } else {
                    out = out tok
                    sp++
                    mode[sp] = "R"
                    depth[sp] = 0
                    aux[sp] = length(tok) - 2
                    i = abs + RLENGTH
                }
            } else {
                out = out tok
                i = abs + RLENGTH
            }
        }
    }
    if (realm_file ~ /\/compiler\/derive\/map_ids\.blood$/) gsub(/"bloody\.LocalId"/, "\"blood.LocalId\"", out)
    if (realm_file ~ /\/compiler\/eval\/[^\/]*\.blood$/) gsub(/"bloody\.eval\./, "\"blood.eval.", out)
    print out
}
STAGE_REALM_AWK

    while IFS= read -r f; do
        [ -n "$f" ] || continue
        # $f is the pre-rename .bd path recorded above; the file now lives at
        # the .blood name it was renamed to. The root manifest line already
        # names its staged .blood path.
        case $f in
            *.bd) f=${f%.bd}.blood ;;
        esac
        tmp="$f.stage-tmp.$$"
        # The pinned seed's codegen links against its old built-in runtime symbols
        # (`blood_rt_*`, `__blood_*`), so staged std sources must use those legacy names
        # too. Everything else keeps string text on the new spelling and translates
        # only code tokens (with the two compile-time path exceptions above).
        case $f in
            */package.blood|*/workspace.blood)
                if ! sed -e 's/bloody\([^A-Za-z0-9_$]\)/blood\1/g' -e 's/bloody$/blood/' -- "$f" > "$tmp"; then
                    rm -f -- "$tmp" "$realm_awk" "$bd_list" "$bd_list.all.$$"
                    die "cannot translate realm names in $f"
                fi
                ;;
            "$dst"/std/*)
                if ! sed -e 's/bloody_/blood_/g' -e 's/@bloody\$\$/@blood$$/g' -- "$f" > "$tmp"; then
                    rm -f -- "$tmp" "$realm_awk" "$bd_list" "$bd_list.all.$$"
                    die "cannot translate runtime names in $f"
                fi
                ;;
            *)
                if ! awk -v realm_file="$f" -f "$realm_awk" < "$f" > "$tmp"; then
                    rm -f -- "$tmp" "$realm_awk" "$bd_list" "$bd_list.all.$$"
                    die "cannot translate realm names in $f"
                fi
                ;;
        esac
        cat -- "$tmp" > "$f" || {
            rm -f -- "$tmp" "$realm_awk" "$bd_list" "$bd_list.all.$$"
            die "cannot replace $f"
        }
        rm -f -- "$tmp"
    done < "$bd_list.all.$$"
    rm -f -- "$bd_list.all.$$" "$bd_list" "$realm_awk"

    # Translate staged manifests into the legacy .blood view the pinned seed
    # loads. Rename first, then rewrite path literals in manifests.
    manifest_list="$dst/.stage-manifests.$$"
    find "$dst" -type f -name 'package.blood' -print > "$manifest_list" ||
        die "cannot enumerate staged manifests in $dst"
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        tmp="$f.stage-tmp.$$"
        # Path literals in manifests end in .bd followed by a quote, delimiter or
        # line end; .bdc/.bdx identifiers are left alone by the delimiter check.
        if ! sed -e 's/\.bd\([^A-Za-z0-9_]\)/\.blood\1/g' -e 's/\.bd$/.blood/' -- "$f" > "$tmp"; then
            rm -f -- "$tmp" "$manifest_list"
            die "cannot translate manifest $f"
        fi
        cat -- "$tmp" > "$f" || {
            rm -f -- "$tmp" "$manifest_list"
            die "cannot replace manifest $f"
        }
        rm -f -- "$tmp"
    done < "$manifest_list"
    rm -f -- "$manifest_list"
fi

printf '%s\n' "$workspace_decl" > "$dst/workspace.blood"
