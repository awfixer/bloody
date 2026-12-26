#!/bin/sh
# Compiles hello/hello.bd with the spike, runs the executable, and checks its stdout and exit
# status against hello/expected.txt. Usage: sh bootstrap/spike/run-hello.sh <bdc0-spike> <out-dir>
set -eu

dir=$(cd "$(dirname "$0")" && pwd)
spike=${1:?usage: run-hello.sh <bdc0-spike> <out-dir>}
out=${2:?usage: run-hello.sh <bdc0-spike> <out-dir>}

mkdir -p "$out"
"$spike" "$dir/hello/hello.bd" "$out"

status=0
"$out/program" > "$out/stdout.txt" || status=$?
if [ "$status" -ne 0 ]; then
  echo "hello exited with status $status, expected 0" >&2
  exit 1
fi

cmp "$out/stdout.txt" "$dir/hello/expected.txt"
echo "spike hello: stdout matches hello/expected.txt and the exit status is 0"
