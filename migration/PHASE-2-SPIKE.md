# Phase 2 spike report (W3)

This is the W3 report from [`PHASE-2-PLAN.md`](PHASE-2-PLAN.md), section 5. The code is in
[`bootstrap/spike/`](../bootstrap/spike/README.md). The backend is fixed by D19, R1, R2,
and R9. Owner: iResolved (O2, unassigned packages).

Status: checkpoints 1 to 3 are reached. CI run `ps_059flj1750` (commit `4fb15fb6`) confirms
checkpoint 3 on `x86_64-linux`. That run is the authoritative record, and section 10 has it.

## 1. Result

| Checkpoint (plan Q7) | Result | Evidence |
|---|---|---|
| 1. The source parses, resolves, and type-checks to a typed form | Met | `check` stage; the parser and checker unit tests; the `spike: check` timing line |
| 2. An object file is emitted and linked | Met | `program.o` (ELF64 `ET_REL`, 928 bytes locally) and `program` (ELF64 `ET_EXEC`, 8,206 bytes locally), both accepted by `readelf` and `objdump` |
| 3. The executable prints the expected line and exits 0 | Met in CI (run `ps_059flj1750`, section 10) | CI hello step: stdout equals `hello/expected.txt`, exit status 0. The same result locally |

No checkpoint overran its scope. The spike stopped at checkpoint 3 with the scope as
written. The places where the written scope had to change are in section 8.

## 2. Backend and why

The stage-0 backend is a Zig-native x86-64 emitter (`x86.zig`), a Zig-native ELF writer
(`elf.zig`), and a Zig-native static linker (`link.zig`). No LLVM, no LLD, no C compiler,
and no libc is in the path. The trusted base is Zig 0.17.1 alone.

Why this path:

- D19 and R1 choose it. R1 option (a), emit LLVM IR and call Clang, was withdrawn.
- R1 option (b), emit C and compile it with `zig cc`, was the lean of Q4. R1 reopened Q4,
  and D19 chose the native path, because a C compiler would still generate the code.
- R2 requires the Zig-native linker, and R9 requires a static executable with raw
  syscalls.

This spike shows that the path works for hello world. It says nothing yet about code
quality, performance (R4), or coverage of the closure; those belong to W10 and to the
Phase 3 slices.

## 3. What was built

The pipeline has one Zig file per stage, and each stage has unit tests. The table is in
[`bootstrap/spike/README.md`](../bootstrap/spike/README.md). The subset is one
`pub fn main() -> u8 needs { std.sys.Stdio }`, `let` bindings of integer expressions,
`std.sys.Stdio.write_out("<string literal>")`, and a tail expression. Everything else is a
located diagnostic.

The input is `bootstrap/spike/hello/hello.bd`. Its output must equal
`bootstrap/spike/hello/expected.txt` (`hello, bloody` and a newline), with exit status 0.

## 4. How it was checked

- `zig test bootstrap/spike/src/main.zig`, Zig 0.17.1, on the local machine: 14 of 14
  tests passed. The same tests run in CI as `zig build test-spike`.
- One local `zig build-exe` (Debug) of the driver, followed by one run of the hello
  input: the stdout matched `expected.txt` and the exit status was 0. This happened before
  the AGENTS.md rule that makes stage-0 builds CI-only was written. From now on, the CI run
  is the check of record.
- `objdump -d program` decodes every instruction as intended. The relocations in
  `objdump -dr program.o` point at `main` (addend -4) and at `.rodata` (addend -4). The
  `imul` encoding, which hello does not use, decodes as `imul %rcx,%rax`.
- `readelf -h`, `-l`, `-S`, and `-r` report `ET_EXEC` with entry `0x401000`, two `PT_LOAD`
  segments (`0x400000` read-execute, `0x402000` read-only), and an object with `.text`,
  `.rodata`, `.symtab`, and `.rela.text`, carrying two relocations.

## 5. Time per stage

Local run, Debug build, one run:

| Stage | Local (Debug, one run) | CI (run `ps_059flj1750`, Debug, `depot-ubuntu-24.04`) |
|---|---|---|
| parse | 192,347 ns | 67,040 ns |
| check | 50,904 ns | 34,860 ns |
| lower | 24,388 ns | 10,700 ns |
| codegen | 63,100 ns | 19,940 ns |
| link | 38,678 ns | 14,170 ns |
| write | 202,849 ns | 64,370 ns |

These times measure a one-function input. They are not a proxy for the closure, which the
plan counts at 1,529 files and about 935,000 lines. The Phase 3 estimate must come from the
W1 inventory, not from these numbers. The effort measure that does carry over is the size
of the spike: about 1,600 lines of Zig, tests included, written in one session with no
overrun.

## 6. Encoder coverage (`x86.zig`, R5)

| Instruction | Encoding | Used by hello |
|---|---|---|
| `push rbp` | `55` | yes |
| `mov rbp, rsp` | `48 89 E5` | yes |
| `sub rsp, imm32` | `48 81 EC id` | yes |
| `xor ebp, ebp` | `31 ED` | yes |
| `mov edi, eax` | `89 C7` | yes |
| `mov eax, imm32` | `B8 id` | yes |
| `mov edi, imm32` | `BF id` | yes |
| `mov edx, imm32` | `BA id` | yes |
| `mov rax, imm64` | `48 B8 io` | yes |
| `mov r64, [rbp+disp32]` (rax, rcx) | `48 8B /r` | yes |
| `mov [rbp+disp32], rax` | `48 89 /r` | yes |
| `add rax, rcx` | `48 01 C8` | yes |
| `sub rax, rcx` | `48 29 C8` | yes |
| `imul rax, rcx` | `48 0F AF C1` | no: unit test and objdump only |
| `lea rsi, [rip+disp32]` | `48 8D 35 disp32` | yes (`PC32` relocation) |
| `call rel32` | `E8 cd` | yes (`PLT32` relocation) |
| `leave` | `C9` | yes |
| `ret` | `C3` | yes |
| `syscall` | `0F 05` | yes |

The encoder has 19 methods, and hello uses 18. Registers: rax, rcx, rsi, rbp, and rsp, and
edi and edx as 32-bit immediates. There is no SIB addressing, no 8- or 16-bit forms, no
r8 to r15 (no REX.R or REX.B), no SSE, and no branch other than `call`. Codegen emits no
other form, and nothing falls back to another encoding.

## 7. ELF object writer and static linker coverage

Writer (`elf.zig`). It emits the null section, `.text` (`PROGBITS`, `AX`, align 16),
`.rodata` (`PROGBITS`, `A`), `.symtab`, `.strtab`, `.rela.text`, and `.shstrtab`. The symbol
table has two local section symbols and two global function symbols, `_start` and `main`,
with size 0. The relocations are `R_X86_64_PC32` and `R_X86_64_PLT32`. Not written: `.data`,
`.bss`, `.note.GNU-stack`, debug sections, local labels, symbol sizes, GOT and PLT entries,
TLS, COMDAT, and `R_X86_64_64`.

Reader. It accepts only the classes and sections the writer emits, and it rejects
everything else with `BadObject`. It never skips an unknown section.

Linker (`link.zig`). It writes two `PT_LOAD` segments: read-execute at `0x400000` with the
headers and `.text`, and read-only at `0x402000` with `.rodata`. It patches `PC32` and
`PLT32` as `S + A - P`, range-checked to 32 bits, and it sets the entry to `_start`.

Not produced: section headers (`e_shnum` is 0), `PT_GNU_STACK`, `PT_INTERP`, `PT_DYNAMIC`,
and TLS. A real stage-0 linker must emit `PT_GNU_STACK` with explicit flags. This spike does
not rely on any kernel default for a missing header.

## 8. Deviations from the W3 text and from the closure's lowering

Deviations from the plan's W3 text:

1. The plan says "one `println`-equivalent through the C standard output path". R9 (no
   libc) supersedes the C path, so the spike writes with a raw `write` syscall on fd 1.
2. The closure has no `println`. Its stdout function is `std.sys.Stdio.write_out(bytes)`
   (`std/sys/host.bd`, line 174), and it adds no newline. The spike uses that name and
   takes a string literal, and the literal must contain its own `\n`. The `eprintln` in the
   same trait (line 184) is stderr only.
3. The plan says to "use the smallest syntax the parser already accepts". The spike has its
   own Zig parser, because stage-0 cannot yet run `compiler/syntax/`. The spike's syntax is
   taken from `docs/guide/examples.bd`, and the real parser has not checked it. See section 11.

Deviations from the closure's lowering model, which `compiler/llvm/` serves as a reference:

- **Entry.** The closure's process entry is the C-ABI `define i32 @main(i32 %argc, ptr
  %argv, ptr %envp)` (`compiler/llvm/llvm_unit_entry.bd`, line 829), and it also emits
  `@__main_argc_argv` (line 1015). The spike's `_start` calls a `main` with no arguments
  and exits with `exit_group(eax)`.
- **Values.** Each virtual register is one 64-bit frame slot. There is no SSA form and no
  register allocation.
- **Integers.** All integers are 64-bit `i64`. The kernel keeps only the low 8 bits of the
  exit status, so the `u8` result is never range-checked. Overflow and width rules are not
  modelled.
- **Output.** Each `write_out` is one `write` syscall. Partial writes are not retried, and
  `EINTR` is not handled. The real runtime must loop.
- **Failure.** There is no unwinding, no trap sites, no `BodyGap` path, and no stack-probe
  or stack-overflow handling.

## 9. How the closure's entry and runtime would link

- The closure's entry takes `argc`, `argv`, and `envp`. The spike does not build them. A
  real stage-0 runtime must read them from the initial stack (`[rsp]`, then the `argv` and
  `envp` arrays) and pass them to the program's entry. The spike ignores them.
- The spike exits with `exit_group`. The real runtime must flush its own buffers before
  exit. That is a runtime design item.
- The spike's syscall set is `{write (1), exit_group (231)}`. `std/rt/` and `std/sys/`
  reference a much larger set, including raw `syscall(N)` call sites and named calls for
  io_uring, epoll, pidfd, and futex. This report does not list that set. Deriving it is
  part of Phase 3 slice 7.
- The spike does not align the stack beyond the kernel's entry state, and it calls only its
  own functions. SSE code will need 16-byte alignment at each call, which is the real
  runtime's obligation.
- The closure uses the symbol `__bloody_rt_tls` in about 140 places. Whether that names a
  TLS segment or an ordinary global needs a check in slice 7. The spike has no TLS.
- The real linker must emit `PT_GNU_STACK` (section 7).

## 10. CI record

Two runs of `stage0.yml` on `migration/phase-2-execute`. The `spike` job runs
`zig build test-spike`, `zig build spike`, and `sh bootstrap/spike/run-hello.sh`, in that
order, on `depot-ubuntu-24.04`.

| Run | Commit | Result |
|---|---|---|
| `ps_xp65r3h8x0` | `891e23f1` | `zig-toolchain` succeeded. `spike` failed in the hello step with `zig-out/bin/bdc0-spike: not found` (exit 127). The two steps before it had passed, so all 14 unit tests passed in CI, and the compile succeeded. The cause was the build graph: the spike step depended on the compile step, not on the install step, so the binary was never installed to `zig-out/bin`. The fix is `4fb15fb6`. |
| `ps_059flj1750` | `4fb15fb6` | Passed. `zig-toolchain` succeeded. `spike` succeeded (attempt 1, 06:08:02 to 06:09:19 UTC, 77 s). The hello step printed `spike hello: stdout matches hello/expected.txt and the exit status is 0`. |

`build-bdc-final` also succeeded in `ps_059flj1750` (2 min 18 s, `depot-ubuntu-24.04-4`).

The CI log lists the `link` and `write` timing lines after the script's own line. The
runner captures the two output streams separately, so the order in the log does not show
the order of execution.

Process finding. `zig build --help` compiles `build.zig`, but it cannot catch a step that
never installs its artifact. The local check passed, and CI caught the error. Stage-0 build
wiring needs a CI run before it is trusted, and the AGENTS.md rule already says so.

## 11. Gaps the spike does not close

- **The real parser has not accepted the hello input.** The plan asks for the smallest
  syntax the parser already accepts. The input has not been checked by `bdc-final`'s
  parser. That check is a follow-up before W5 relies on the syntax.
- **`write_out` declares `fails { std.sys.IoError }`** (`std/sys/host.bd`, line 174). The
  hello input calls it without handling that failure, so the real checker would reject it
  as written. The exact rule belongs to W5 and to slice 5, and the spike does not check it.
- **Argument type.** The closure's `write_out` takes `[u8]`. The spike takes a `str` literal.
- **Executable shape.** No `PT_GNU_STACK`, no section headers, no partial-write loop, and
  no `EINTR` handling.
- **Targets.** `aarch64-macos` and `x86_64-windows` are not built. D8 places them after
  Linux x86-64.

## 12. Front-end surfaces the spike bypasses or special-cases (input to W5)

- **Parser.** The spike has its own lexer and parser in Zig. It does not use
  `compiler/syntax/`, and it does not load manifests or workspaces.
- **Names.** One flat scope, with no namespaces, imports, or shadowing rules.
  `std.sys.Stdio.write_out` is recognised by its full path only.
- **Effects.** Only `std.sys.Stdio` is checked. Other `needs` names are parsed and
  accepted without checking, and `fails` clauses are not parsed.
- **Types.** `int` (`i64`, no width), `str` (literals only), and `unit`. `main` may return
  `u8` or unit, and the `u8` value is not range-checked.
- **Expressions.** Only `+`, `-`, `*`, parentheses, names, literals, and the one call. No
  division, remainder, comparisons, boolean operators, `if`, `match`, closures, or field
  access.
- **Statements.** `let` takes no type annotation and no `mut`. An expression statement must
  have type unit. The `;` is optional, so a newline ends a statement, and the real rule is
  unchecked.
- **Lexical.** Only `//` comments. String escapes are `\n`, `\t`, `\\`, and `\"`. Interpolation
  with `$` is rejected. Numeric literals are decimal only: no hex, no separators, and no
  suffixes.
- **Module.** One `pub fn main` with no parameters. No `namespace` and no imports.
- **Diagnostics.** The first error only, with no recovery.

## 13. Findings the plan requires

- Backend and why: section 2.
- How the closure's entry and runtime would link: section 9.
- Time per stage and what it implies for Phase 3: section 5.
- Parser and checker surfaces the spike bypasses or special-cases: section 12.
- Encoder coverage: section 6. ELF writer and linker coverage: section 7.
- Deviations from the closure's lowering model: section 8.
- Each section above has content, and none is left empty.
