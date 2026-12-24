#!/usr/bin/env bash
# Builds the standalone LLM gateway binary from a Bloody repository checkout.
# Usage: ./build.sh [output-path]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
out=${1:-"$here/llm-gateway"}
case "$out" in
    /*) ;;
    *) out="$(pwd)/$out" ;;
esac
bdc=${BLOOD:-bdc}
case "$bdc" in
    /*) ;;
    */*) bdc="$(pwd)/$bdc" ;;
esac
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -R "$repo/std" "$work/std"
cp -R "$repo/pkg" "$work/pkg"
mkdir -p "$work/examples/llm-gateway"
cp "$here/package.bd" "$work/examples/llm-gateway/"
cp -R "$here/src" "$work/examples/llm-gateway/src"
printf 'Workspace { members: ["std", "pkg/**", "examples/llm-gateway"] }\n' > "$work/workspace.bd"
(cd "$work" && BLOOD_STD_STORE=0 "$bdc" load --stage-only . && BLOOD_STD_STORE=0 "$bdc" --frozen build --release llm_gateway.main -o "$out")
