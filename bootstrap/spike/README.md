# W3 spike (`bootstrap/spike`)

The end-to-end spike from `migration/PHASE-2-PLAN.md`, section 5, W3. It compiles
`hello/hello.bd` to a static x86-64 Linux executable and runs it. Zig 0.17.1 is the only
toolchain: no LLVM, no LLD, no C compiler, no libc (D19, R2, R9). `hello/hello.bd` is also
real Bloody syntax: `stage0.yml`'s `real-hello` job compiles and runs the byte-identical file
through `bdc-final`. Findings are in `migration/PHASE-2-SPIKE.md`.

## Pipeline

Each stage is one file in `src/` with its own Zig unit tests.

| Stage | File | Output |
|---|---|---|
| lex | `lex.zig` | tokens with line and column (including `fails` and `?`) |
| parse | `parse.zig` | AST for the subset below (`needs`, `fails`, `Expr.propagate`) |
| resolve and type check | `check.zig` | the checked `main`, its locals, and its result type |
| lower | `lower.zig` | flat ops over virtual registers (`write_stdout` carries `propagate`), plus interned strings |
| encode | `x86.zig` | x86-64 bytes, internal `rel32` jump patching, and ELF relocations |
| object | `elf.zig` | ELF64 relocatable object (`program.o`), and a reader for it |
| link | `link.zig` | static `ET_EXEC` (`program`) with entry `_start` |
| driver | `main.zig` | `bdc0-spike <input.bd> <out-dir>`, with per-stage timings on stderr |

## The subset

- One function, `pub fn main() -> u8 needs { std.sys.Stdio } fails { std.sys.IoError } { ... }`,
  with no parameters. Unit-return `main()` (no `-> u8`) with a unit or absent tail is also
  accepted. `fails` and `needs` may appear in either order once each, after `-> u8` if present.
- Failure rows: the parser accepts dotted names in `fails { ... }`; the checker accepts only
  `std.sys.IoError` there and rejects any other failure name at a line and column. Other
  `needs` names are still parsed and accepted without checking.
- Statements: untyped `let name = <integer expression>`, the call
  `std.sys.Stdio.write_out("<string literal>")?`, and an optional tail expression (`-> u8`
  needs an integer tail). A `;` is optional, so a newline ends a statement. Postfix `?` binds
  tighter than `*` and `+` and is parsed as `Expr.propagate`.
- `?` and failure rules (mirroring real Bloody's checker):
  - `std.sys.Stdio.write_out` needs `std.sys.Stdio` in `needs`, takes one string literal (a
    string literal passes to real `write_out(bytes: [u8])`), and fails `std.sys.IoError`.
  - `?` on `write_out` unwraps its unit success to unit and requires `std.sys.IoError` in
    `main`'s `fails` row, otherwise it is a checker error.
  - Bare `write_out(...)` without `?` is rejected with
    `write_out fails std.sys.IoError; propagate it with '?'`, matching real `bdc-final`'s
    rejection of an unhandled failable call outside a `try`/`catch`.
  - `?` on any expression other than `write_out` (names, integers, arithmetic, nested `?`, or
    non-call expressions) is rejected with a located checker error.
- Failure lowering for `?`: after `syscall` (`write`), codegen emits `test rax, rax` (`48 85 C0`)
  and `js rel32` (`0F 88 cd`). A negative return (`-errno`) jumps to a failure stub `mov eax, 1`
  (`B8 01 00 00 00`) that falls through to `main`'s shared `leave; ret` epilogue, so `_start`
  runs `exit_group(1)` and the process exits with status 1. Normal `.ret` ops jump (`E9 cd`)
  over the stub to that epilogue. All internal jumps are patched inside `.text` by
  `Asm.patchRel32` before the object is written: they add no ELF relocations and no symbols.
- String literals with the escapes `\n`, `\t`, `\\`, and `\"`. `//` comments.

Anything else is a diagnostic at a line and column, never a silent skip.

## Build and check

CI runs these in `.depot/workflows/stage0.yml`:

- `zig-toolchain`: checksum-verified pinned Zig 0.17.1 and fetch-script self-test.
- `spike` (`needs: zig-toolchain`): `zig build test-spike`, `zig test bootstrap/spike/src/main.zig`,
  `zig build spike`, `sh bootstrap/spike/run-hello.sh zig-out/bin/bdc0-spike "$RUNNER_TEMP/spike-out"`,
  ELF `readelf`/`objdump` inspection, and a run of `program` with stdout fd 1 closed that
  requires exit status 1.
- `real-hello` (independent, on `depot-ubuntu-24.04-4`): builds `bdc-final` via
  `./.depot/actions/build-bdc-final`, installs clang-23/lld-23, copies `hello/hello.bd`
  byte-identically (verified by `sha256sum` and `cmp`) to `app/src/main.bd` in a staged
  workspace alongside a copy of `std/`, then with real `bdc-final` and `BDC_STD_STORE=0` runs
  `load --stage-only .`, `--frozen check`, and `--frozen build --dev main -o ...` on entry
  `main` (the file has no `namespace` header, so its bound name is `main`, matching
  `entry: "main"` in `app/package.bd`). It then runs the produced binary, requires exit 0 and
  stdout equal to `hello/expected.txt`, and runs it with fd 1 closed, requiring a non-zero exit.

`run-hello.sh <bdc0-spike> <out-dir>` keeps its original interface: it compiles `hello/hello.bd`,
runs `program`, and requires exit status 0 and stdout equal to `hello/expected.txt`. Locally,
`zig test bootstrap/spike/src/main.zig` runs the 21 unit tests in seconds (per `AGENTS.md`,
stage builds, `run-hello.sh`, and `bdc` runs are CI-only locally).

## Not in the spike

The spike has its own parser. It does not use `compiler/syntax/`, because stage-0 cannot run
Bloody source yet. Its effect and failure model is limited to `std.sys.Stdio` and
`std.sys.IoError`, `?` only on `write_out`, integer arithmetic without width or overflow
checks, no `namespace` or imports, and no unwinding or partial-write retry. The report lists
each place it bypasses or special-cases the front end, as input to the dialect spec (W5).
