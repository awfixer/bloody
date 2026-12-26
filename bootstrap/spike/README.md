# W3 spike (`bootstrap/spike`)

The end-to-end spike from `migration/PHASE-2-PLAN.md`, section 5, W3. It compiles
`hello/hello.bd` to a static x86-64 Linux executable and runs it. Zig 0.17.1 is the only
toolchain: no LLVM, no LLD, no C compiler, no libc (D19, R2, R9). Findings are in
`migration/PHASE-2-SPIKE.md`.

## Pipeline

Each stage is one file in `src/` with its own Zig unit tests.

| Stage | File | Output |
|---|---|---|
| lex | `lex.zig` | tokens with line and column |
| parse | `parse.zig` | AST for the subset below |
| resolve and type check | `check.zig` | the checked `main`, its locals, and its result type |
| lower | `lower.zig` | flat ops over virtual registers, plus the interned strings |
| encode | `x86.zig` | x86-64 bytes and relocations |
| object | `elf.zig` | ELF64 relocatable object (`program.o`), and a reader for it |
| link | `link.zig` | static `ET_EXEC` (`program`) with entry `_start` |
| driver | `main.zig` | `bdc0-spike <input.bd> <out-dir>`, with per-stage timings on stderr |

## The subset

- One function, `pub fn main() -> u8 needs { std.sys.Stdio } { ... }`, with no parameters.
- Statements: `let name = <integer expression>`, the call
  `std.sys.Stdio.write_out("<string literal>")`, and an optional tail expression.
- Expressions: `i64` integer literals, names, `+`, `-`, `*`, parentheses, and that one call.
- String literals with the escapes `\n`, `\t`, `\\`, and `\"`. `//` comments.

Anything else is a diagnostic at a line and column, never a silent skip.

## Build and check

CI runs these in `.depot/workflows/stage0.yml` (job `spike`):

```sh
zig build test-spike
zig build spike
sh bootstrap/spike/run-hello.sh zig-out/bin/bdc0-spike "$RUNNER_TEMP/spike-out"
```

`run-hello.sh` compiles `hello/hello.bd`, runs `program`, and requires exit status 0 and
stdout equal to `hello/expected.txt`. Locally, `zig test bootstrap/spike/src/main.zig`
runs the unit tests in seconds.

## Not in the spike

The spike has its own parser. It does not use `compiler/syntax/`, because stage-0 cannot run
Bloody source yet. It does not model effects beyond `std.sys.Stdio`, `fails` clauses,
integer widths, generics, modules, or the runtime. The report lists each place it bypasses
or special-cases the front end, as input to the dialect spec (W5).
