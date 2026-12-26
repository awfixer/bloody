# Phase 2 spike report (W3)

This is the W3 report from [`PHASE-2-PLAN.md`](PHASE-2-PLAN.md), section 5. The code is in
[`bootstrap/spike/`](../bootstrap/spike/README.md). The backend is fixed by D19, R1, R2,
and R9. Owner: iResolved (O2, unassigned packages).

Status: checkpoints 1 to 3 are reached, and `bootstrap/spike/hello/hello.bd` is now also
accepted, built, and run by the real compiler (`bdc-final`). Both the Zig-native spike and
`bdc-final` print `hello, bloody` and a newline and exit 0 on `hello.bd`, and both exit 1
when stdout is closed. CI run `4ptzswv7zq` (`workflow_dispatch`, commit `7ec54907`, the
commit that introduced this report text) confirms this on `x86_64-linux` across
`zig-toolchain` (attempt `sz99qqqtns`), `spike` (attempt `fctdzr73g1`), and `real-hello`
(attempt `vdg7p7k0tw`); its code is byte-identical to `63cb483a` (verified by an empty
`git diff` over `bootstrap/`, `build.zig`, and `stage0.yml`). Earlier green runs on the same
code are `dqfl7c79p7` (commit `63cb483a`, `spike` attempt `21274mkms7`, `real-hello` attempt
`nf1bxbx3xc`) and PR #10's `pull_request` run `vx0mbnvdbs` (same commit `63cb483a`). PR #10
also passes `ci.yml` `check` and `migration-audit` on `7ec54907` (run `w34p1bgrm5`).
Section 10 has the full record.

## 1. Result

| Checkpoint (plan Q7) | Result | Evidence |
|---|---|---|
| 1. The source parses, resolves, and type-checks to a typed form | Met | `check` stage; 21 unit tests (parse and checker tests included); the `spike: check` timing line; real `bdc-final --frozen check app/src/main.bd` and `check main` both report `ok: check` on the byte-identical `hello.bd` (run `dqfl7c79p7`, `real-hello` step) |
| 2. An object file is emitted and linked | Met | `program.o` (ELF64 `ET_REL`, 944 bytes in CI) and `program` (ELF64 `ET_EXEC`, 8,206 bytes in CI), both accepted by `readelf` and `objdump` |
| 3. The executable prints the expected line and exits 0 | Met in CI (runs `dqfl7c79p7` and `vx0mbnvdbs`, section 10) | `spike` job: `spike hello: stdout matches hello/expected.txt and the exit status is 0`. `real-hello` job: real `bdc-final --frozen build --dev main` binary runs with exit status 0 and `cmp`/`diff -u` match against `expected.txt` (`real hello: stdout matches expected.txt and the exit status is 0`) |

Three section-11 gaps from the first W3 report are now closed (details in section 11):
real parser/checker acceptance, `write_out`'s `fails { std.sys.IoError }` handling with `?`,
and the `[u8]` argument-type question. No checkpoint overran its scope. The places where
the written scope had to change are in section 8.

## 2. Backend and why

The stage-0 backend is a Zig-native x86-64 emitter (`x86.zig`), a Zig-native ELF writer
(`elf.zig`), and a Zig-native static linker (`link.zig`). No LLVM, no LLD, no C compiler,
and no libc is in the spike's backend path. The trusted base for `bdc0-spike` is Zig 0.17.1
alone. (`real-hello` additionally builds and runs the real compiler `bdc-final` to check
that the input is valid real Bloody; that does not put LLVM into `bdc0-spike`.)

Why this path:

- D19 and R1 choose it. R1 option (a), emit LLVM IR and call Clang, was withdrawn.
- R1 option (b), emit C and compile it with `zig cc`, was the lean of Q4. R1 reopened Q4,
  and D19 chose the native path, because a C compiler would still generate the code.
- R2 requires the Zig-native linker, and R9 requires a static executable with raw
  syscalls.

This spike shows that the path works for hello world, including one failure-aware call.
It says nothing yet about code quality, performance (R4), or coverage of the closure;
those belong to W10 and to the Phase 3 slices.

## 3. What was built

The pipeline has one Zig file per stage, and each stage's tests run from `main.zig`. The
table is in [`bootstrap/spike/README.md`](../bootstrap/spike/README.md). The subset is:

- One function `pub fn main() -> u8 needs { std.sys.Stdio } fails { std.sys.IoError }` with
  no parameters. Unit-return `main()` (no `-> u8`) with a unit or absent tail is also
  accepted. `fails` and `needs` may appear in either order, at most once each.
- Untyped `let` bindings of integer expressions (`+`, `-`, `*`, parentheses, integer
  literals, names) and an optional tail expression (`-> u8` requires an integer tail).
- `std.sys.Stdio.write_out("<string literal>")?` with postfix `?` and optional `;` (or
  newline statement end). Postfix `?` binds tighter than `*` and `+`.

Checker rules for failure (mirroring real Bloody's model in this subset):

- `fails` entries must be `std.sys.IoError`; any other failure name is a located
  `CheckFailed` error.
- `write_out` requires `std.sys.Stdio` in `needs`, takes one string literal, fails with
  `std.sys.IoError`, and returns unit on success. `write_out(...) ?` unwraps that unit
  success to unit and requires `std.sys.IoError` in `main`'s `fails` row (else a located
  `CheckFailed` error).
- Bare `write_out(...)` without `?` is rejected with
  `write_out fails std.sys.IoError; propagate it with '?'`. This matches real `bdc-final`'s
  `call_finish_raised` (`compiler/check/call/args.bd:346`), which rejects a call with a
  non-empty failure row in `FailureMode.Plain` with `UnhandledFailure` even when the
  caller declares `fails` (callers may only forward failures via `?` or `fail`).
- `?` is parsed into `Expr.propagate` on any primary, and the checker restricts it to a
  direct `write_out` call: `?` on names, integer expressions, or a second `?` is a located
  `CheckFailed` error.

Failure lowering for `?` on `write_out`: after the `write` syscall, codegen emits
`test rax, rax` (`48 85 C0`) and `js rel32` (`0F 88 cd`). A negative return (`rax < 0`,
i.e. `-errno`) branches to a failure stub `mov eax, 1` (`B8 01 00 00 00`) that falls
through to `main`'s shared `leave; ret` epilogue. `_start` then runs `exit_group(eax)` with
`eax = 1`, so the process exits with status 1. Normal `.ret` ops jump (`E9 cd`) over the
stub to that same epilogue. All internal jumps are resolved inside `.text` by
`Asm.patchRel32` before the ELF object is built, so they add no ELF relocations and no
symbols.

The input `bootstrap/spike/hello/hello.bd` is byte-for-byte this file (also accepted
unmodified by `bdc-final`):

```bloody
// W3 spike input: real Bloody syntax accepted by both bdc0-spike and bdc-final.
// write_out takes [u8] and fails with std.sys.IoError; expected.txt holds the expected stdout.
pub fn main() -> u8 needs { std.sys.Stdio } fails { std.sys.IoError } {
    std.sys.Stdio.write_out("hello, bloody\n")?
    let answer = 40 + 2
    answer - 42
}
```

Its stdout must equal `bootstrap/spike/hello/expected.txt` (`hello, bloody` and a newline)
with exit status 0. On write failure (`rax < 0` in the spike, `IoError` in `bdc-final`),
both binaries exit 1 (verified with stdout fd 1 closed in CI).

## 4. How it was checked

- `zig test bootstrap/spike/src/main.zig` (Zig 0.17.1):
  - Local machine (allowed by `AGENTS.md`): 21 of 21 tests passed (`All 21 tests passed.`).
    No local stage build, `run-hello.sh`, or `bdc` invocation was run for this revision.
  - CI (`spike` job, runs `dqfl7c79p7` attempt `21274mkms7` and `vx0mbnvdbs` attempt
    `qnj4cnddsq`): `zig build test-spike` passed, and the explicit
    `zig test bootstrap/spike/src/main.zig` line printed `All 21 tests passed.`.
  - Historical note: the first W3 revision ran one local Debug `zig build-exe` before
    `AGENTS.md` made stage-0 builds CI-only. All runs since then are CI runs.
- Spike executable (`run-hello.sh`, `spike` job in `dqfl7c79p7` and `vx0mbnvdbs`): exit
  status 0 and `cmp` stdout equal to `expected.txt`
  (`spike hello: stdout matches hello/expected.txt and the exit status is 0`).
- Spike closed-stdout test (`spike` job step `Closed stdout makes the spike binary exit
  non-zero`): running `program` in a subshell with `( exec 1>&-; exec "$prog" )` gave exit
  status **1** (`spike program with stdout closed exited with status 1 (expected 1)`).
- Real `bdc-final` verification (`real-hello` job; run `dqfl7c79p7` attempt `nf1bxbx3xc`
  and PR run `vx0mbnvdbs` attempt `h7qd91nlhr`):
  - Compiler built remotely by `./.depot/actions/build-bdc-final` (pinned seed bridge
    building `blood.drive.main`), version `bdc 0.0.21 (#12ef2890, store vintage
    #b3c8c409)`, SHA-256
    `d65853410dda425e1f338a1c1279c71625a5aad0cdc680c0b2455a350a81a1d1`. Linker toolchain:
    `clang-23 lld-23 libclang-rt-23-dev` via `install-clang-23` (`clang-23` is
    `Ubuntu clang version 23.1.8`).
  - Staging: a fresh workspace in `$RUNNER_TEMP/real-hello-ws` with `cp -R std "$ws/std"`,
    `workspace.bd` = `Workspace { members: ["std", "app"] }`, `app/package.bd` =
    `Package { name: "spike_hello", src: "src", entry: "main" }`, and `app/src/main.bd`
    copied from `bootstrap/spike/hello/hello.bd`. Byte identity was proved by `cmp` and
    equal SHA-256 `a7264f66cb5d5e4d4c2b9b7d94b0be85a6fc39a79c20836dde83bf5631662bef` for
    both the committed file and the staged copy.
  - Why entry `main` and no `namespace` edit: `hello.bd` has no `namespace` header and
    package `default_ns` is unset, so `unit_default_ns` (`compiler/resolve/names.bd`)
    gives `""` and `main` binds in the root namespace (`home == "main"`).
    `provide_entry_name("main")` is true (`compiler/check/provide/policy.bd`), and
    `pkg.entry` is `"main"`, satisfying `provide_primary_root` (`pkg.entry == env.home`)
    and `is_root` (`entries[i] != ""`). `app/package.bd` omits `caps`, so Model B derives
    authority from `needs` (`pkg_derived_caps()`), letting `needs { std.sys.Stdio }`
    auto-wire `std.sys.SystemStdio`.
  - Commands (cwd `$ws`, env `BDC_STD_STORE=0 BDC_OBJ_CACHE=0`, following `ci.yml`'s
    `everyday-ws` pattern of local `std/` without a sealed std-store):
    - `bdc-final load --stage-only .` → `ok: load` (`--stage-only` stages the workspace
      into the store without an eager full-workspace recheck, matching `ci.yml`).
    - `bdc-final --frozen check app/src/main.bd` → `ok: check`.
    - `bdc-final --frozen check main` → `ok: check`.
    - `bdc-final --frozen build --dev main -o "$RUNNER_TEMP/real-hello-bin"` →
      `ok: built main -> .../real-hello-bin`.
  - Run of real binary: exited **0**, and `cmp` and `diff -u` both matched
    `bootstrap/spike/hello/expected.txt` (`real hello: stdout matches expected.txt and
    the exit status is 0`; printed `hello, bloody`).
  - Run of real binary with stdout closed (`( exec 1>&-; exec "$real_bin" )`): exited **1**
    and reported `bloody failure: { kind: Other { code: 9 }, path: <stdout> }`. `code: 9` is
    `EBADF` on the closed fd 1, reported as `std.sys.IoError`, propagated out of fallible
    `main` by `?`, and turned into exit 1 by the closure's uncaught-failure exit path.
- `objdump` and `readelf` facts (`spike` job, attempt `21274mkms7`):
  - `program` is `ET_EXEC` with entry `0x401000`, `e_shnum = 0` (no section headers), and
    two `PT_LOAD` segments: read-execute at `0x400000` with file size `0x10b2` (4,274
    bytes = headers plus 178-byte `.text`), and read-only at `0x402000` with file size
    `0xe` (14 bytes, `.rodata`).
  - `objdump -d program` prints only the file-format header because `ET_EXEC` has no
    section headers (`e_shnum = 0`). The disassembly below is from `objdump -dr program.o`
    (or `objdump -D`), which decodes every `.text` instruction as intended.
  - Relocations in `objdump -dr program.o` and `readelf -r`: exactly two, at `.text`
    offset `0x3` `R_X86_64_PLT32` `main` (addend -4) and `0x28` `R_X86_64_PC32` `.rodata`
    (addend -4). Internal `js` and `jmp` carry no relocations.
  - `readelf -S -s -r program.o`: 7 sections (`.text` size `0xb2` = 178 bytes, `.rodata`
    `0xe` = 14 bytes, `.symtab` `0x78` = 120 bytes, `.rela.text` `0x30` = 48 bytes),
    symbol table 5 entries (null, two `SECTION` locals for `.text` and `.rodata`, global
    `FUNC` `_start` at value `0x0` size 0, global `FUNC` `main` at value `0x10` size 0),
    and 2 relocations. `imul` does not appear in hello; its byte form `48 0F AF C1` is
    checked by the `x86.zig` encoder unit test.

## 5. Time per stage

Spike stage timings are the driver's own `Stages.mark` stderr lines
(`spike: <stage> <ns> ns`). All runs below are Debug builds on `depot-ubuntu-24.04`:

| Stage | Run `4ptzswv7zq` on commit `7ec54907` (attempt `fctdzr73g1`, ns) | CI run `dqfl7c79p7` (attempt `21274mkms7`, ns) | CI PR run `vx0mbnvdbs` (attempt `qnj4cnddsq`, ns) | Earlier run `ps_059flj1750` (ns) |
|---|---|---|---|---|
| parse | 66,000 | 75,530 | 67,050 | 67,040 |
| check | 28,530 | 34,650 | 29,250 | 34,860 |
| lower | 9,060 | 10,760 | 9,020 | 10,700 |
| codegen | 21,960 | 24,020 | 22,050 | 19,940 |
| link | 12,840 | 14,140 | 12,600 | 14,170 |
| write | 45,800 | 54,330 | 46,070 | 64,370 |

These times measure a one-function input. They are not a proxy for the closure, which the
plan counts at 1,529 files and about 935,000 lines. The Phase 3 estimate must come from the
W1 inventory, not from these numbers.

Other measured times (from `depot ci steps` and CI log timestamps, not local builds):

- Local `zig test bootstrap/spike/src/main.zig`: 21/21 pass (a few seconds with warm cache;
  explicitly allowed locally by `AGENTS.md`).
- `dqfl7c79p7` `spike` unit test step (`zig build test-spike` plus `zig test`, cold test
  compilation included): 58.243 s; `Build the spike` step after it: 0.457 s.
- `dqfl7c79p7` `real-hello` `Build bdc-final` seed-bridge step: 113.898 s (`vx0mbnvdbs`
  PR attempt: 127.346 s; `4ptzswv7zq` final dispatch: 121.279 s). Whole `real-hello` step
  running `load`, both `check`s, `build`, both binary runs, and size/summary logging:
  24.922 s in `dqfl7c79p7` (26.952 s in `4ptzswv7zq`).
- Real `bdc-final` per-command log-timestamp intervals in `dqfl7c79p7` `real-hello` (log
  timestamps bracket each command's completion, so these are wall intervals including
  process startup and output, not internal compiler stage timers): `load --stage-only .`
  about 4.5 s, `--frozen check app/src/main.bd` about 4.2 s, `--frozen check main` about
  7.0 s, `--frozen build --dev main` about 9.2 s.
- The CI log lists the `link` and `write` timing lines after the script's own line. The
  runner captures the two output streams separately, so the order in the log does not show
  the order of execution.

The effort measure that carries over is the size of the spike: 1,889 lines of Zig in
`bootstrap/spike/src/*.zig` (tests included), up from about 1,600 lines.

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
| `imul rax, rcx` | `48 0F AF C1` | no: unit test only |
| `lea rsi, [rip+disp32]` | `48 8D 35 disp32` | yes (`PC32` relocation) |
| `call rel32` | `E8 cd` | yes (`PLT32` relocation) |
| `test rax, rax` | `48 85 C0` | yes (`?` on `write_out`, after `write` syscall) |
| `js rel32` | `0F 88 cd` | yes (jumps to exit-1 stub on negative `rax`; patched in `.text`, no ELF relocation) |
| `jmp rel32` | `E9 cd` | yes (normal `.ret` jumps over failure stub to shared epilogue; patched in `.text`, no ELF relocation) |
| `leave` | `C9` | yes |
| `ret` | `C3` | yes |
| `syscall` | `0F 05` | yes |

The encoder has **22 instruction forms** (22 instruction-emitting `pub fn` methods on
`Asm`; `x86.zig` has 24 `pub fn` methods total including `here` and the internal fixup
helper `patchRel32`, plus `jsRel32`/`jmpRel32` returning their displacement field offset
for patching). Hello uses **21 of the 22** instruction forms; `imul rax, rcx` is the only
form hello does not use (`40 + 2` lowers to `add`, `answer - 42` to `sub`).

Registers: rax, rcx, rsi, rbp, and rsp, and edi and edx as 32-bit immediates/forms.
There is no SIB addressing, no 8- or 16-bit forms, no r8 to r15 (no REX.R or REX.B), no
SSE, and branches are direct near `call`, `js`, and `jmp` only (no indirect branches).
`js` and `jmp` displacements are resolved by `patchRel32` inside `.text` before
`elf.writeObject` runs (`disp32 = target - (field + 4)`), so they emit no `Reloc` entries
and need no local label symbols. Codegen emits no other form, and nothing falls back to
another encoding.

Verified `objdump -dr program.o` excerpt from CI run `dqfl7c79p7` (attempt `21274mkms7`)
showing the `?` check, branch targets, and shared epilogue:

```text
  31:	0f 05                	syscall
  33:	48 85 c0             	test   %rax,%rax
  36:	0f 88 6f 00 00 00    	js     ab <main+0x9b>
...
  a6:	e9 05 00 00 00       	jmp    b0 <main+0xa0>
  ab:	b8 01 00 00 00       	mov    $0x1,%eax
  b0:	c9                   	leave
  b1:	c3                   	ret
```

Check by hand: `js` at `0x36` has displacement `0x6f` (111) and next instruction at
`0x3c`, so target is `0x3c + 111 = 0xab` (the `mov eax, 1` stub). `jmp` at `0xa6` has
displacement 5 and next instruction at `0xab`, so target is `0xab + 5 = 0xb0` (`leave`).
The linked `program` has `.text` size 178 bytes (`0xb2`): `.text` spans offsets `0x0`
through `0xb2` exclusive, and `main` at `0x10` spans `0x10` to `0xb2` (162 bytes).

## 7. ELF object writer and static linker coverage

Writer (`elf.zig`). It emits the null section, `.text` (`PROGBITS`, `AX`, align 16),
`.rodata` (`PROGBITS`, `A`), `.symtab`, `.strtab`, `.rela.text`, and `.shstrtab`. The symbol
table has two local section symbols and two global function symbols, `_start` and `main`,
with size 0 (5 `.symtab` entries including the null symbol). The relocations are
`R_X86_64_PC32` and `R_X86_64_PLT32`. Not written: `.data`, `.bss`, `.note.GNU-stack`,
debug sections, local labels, symbol sizes, GOT and PLT entries, TLS, COMDAT, and
`R_X86_64_64`.

Measured object and executable layout from CI run `dqfl7c79p7` (identical sizes and
SHA-256 hashes reproduced byte-for-byte in `4ptzswv7zq` and in PR run `vx0mbnvdbs`):

- `program.o` (`ET_REL`): **944 bytes** (SHA-256
  `9c11e7c88db0f521158808d58d66b1dd30310b06a59615ac03e88b89543274ed`), 7 section headers,
  `.text` 178 bytes (`0xb2`, align 16), `.rodata` 14 bytes, `.symtab` 5 entries (120
  bytes), `.rela.text` 2 entries (48 bytes): offset `0x3` `R_X86_64_PLT32` `main` addend
  -4 and offset `0x28` `R_X86_64_PC32` `.rodata` addend -4.
- `program` (`ET_EXEC`): **8,206 bytes** (SHA-256
  `98534ccf165c7a03c76e44227396a5b0414843a8fdc143cc11deeeb07ed19b18`), entry `0x401000`
  (`_start` is at `.text` offset 0), two `PT_LOAD` segments as in section 4. The new
  internal `js`/`jmp` branches add **no symbols and no relocations** compared with the
  pre-`?` spike: `readelf -s` still reports 5 symbol entries, `readelf -r` 2 relocations,
  and `readelf -l` 2 program headers. Only `.text` grew (by 19 bytes, from 159 to 178),
  which still fits before the `0x2000` page-aligned `.rodata`, so the linked `ET_EXEC`
  size stays 8,206 bytes.

Reader. It accepts only the classes and sections the writer emits, and it rejects
everything else with `BadObject`. It never skips an unknown section.

Linker (`link.zig`). It writes two `PT_LOAD` segments: read-execute at `0x400000` with the
headers and `.text`, and read-only at `0x402000` with `.rodata`. It patches `PC32` and
`PLT32` as `S + A - P`, range-checked to 32 bits, and it sets the entry to `_start`.

Not produced: section headers (`e_shnum` is 0 in `ET_EXEC`), `PT_GNU_STACK`, `PT_INTERP`,
`PT_DYNAMIC`, and TLS. A real stage-0 linker must emit `PT_GNU_STACK` with explicit flags.
This spike does not rely on any kernel default for a missing header.

For size comparison (measured in the same `dqfl7c79p7` run): the spike's static freestanding
`program` is **8,206 bytes**, while the real `bdc-final` `--dev` executable built from the
same `hello.bd` (with libc, the Bloody runtime, LLVM lowering, and its failure-report
path) is **183,496 bytes** (`stat -c '%s'` in `real-hello` log; `program.o` for the spike
alone is 944 bytes). They serve different contracts; the numbers are recorded here as
input to the W4 backend ADR, not as a like-for-like benchmark.

## 8. Deviations from the W3 text and from the closure's lowering

Deviations from the plan's W3 text:

1. The plan says "one `println`-equivalent through the C standard output path". R9 (no
   libc) supersedes the C path, so the spike writes with a raw `write` syscall on fd 1.
2. The closure has no `println`. Its stdout function is `std.sys.Stdio.write_out(bytes)`
   (`std/sys/host.bd`, line 174), and it adds no newline. The spike uses that name and
   takes a string literal, and the literal must contain its own `\n`. The `eprintln` in the
   same trait (line 184) is stderr only. In real `bdc-final`, the string literal coerces
   to the `[u8]` parameter (verified by `check` and `build` in `real-hello`); in the spike
   checker the literal has spike type `.str` and its raw bytes are passed to `write`.
3. The plan says to "use the smallest syntax the parser already accepts". The spike still
   has its own Zig parser, because stage-0 cannot yet run `compiler/syntax/`. However, the
   input `hello.bd` is now syntax the real parser already accepts: the `real-hello` job
   runs the byte-identical file through `bdc-final`'s parser and checker (`check` and
   `build` both pass). The spike's own parser accepts the subset described in section 3
   (including `fails` and postfix `?`), not all of `compiler/syntax/`.

Deviations from the closure's lowering model, which `compiler/llvm/` serves as a reference:

- **Entry.** The closure's process entry is the C-ABI `define i32 @main(i32 %argc, ptr
  %argv, ptr %envp)` (`compiler/llvm/llvm_unit_entry.bd`, line 829), and it also emits
  `@__main_argc_argv` (line 1015). For a fallible `main() -> u8 fails { ... }`, the
  closure's entry shim uses `EntryProgramRet.Fallible` with `EntryReturn.ExitCode`
  (`compiler/emit/entry.bd` and `compiler/llvm/llvm_unit.bd` `entry_program_fallible_labeled`,
  which accepts `()` or `u8` as `ok_ty`). The spike's `_start` calls a `main` with no
  arguments and exits with `exit_group(eax)`.
- **Values.** Each virtual register is one 64-bit frame slot. There is no SSA form and no
  register allocation.
- **Integers.** Inside the spike all integer values are 64-bit `i64` slots. The kernel
  keeps only the low 8 bits of the exit status, and the spike never range-checks a `u8`
  result or models width and overflow rules. (In real `bdc-final`, `hello.bd`'s
  `let answer = 40 + 2` and tail `answer - 42` infer as `u8` through bidirectional literal
  inference — the same mechanism as `let x = 0; x + 1u32` tested in
  `compiler/check/obligations_tests.bd:280` — verified by real `check`/`build` passing.)
- **Output.** Each `write_out` is one `write` syscall. Partial writes are not retried, and
  `EINTR` is not handled. The real `SystemStdio.write_out` loops and retries `EINTR`
  (`write_stdio` and `write_posix_all` under `std/sys/host.bd` and `std/os/fd.bd`). A real
  runtime must loop.
- **Failure and `?` model.** In the spike, `?` lowers to `test rax, rax` + `js rel32` on
  the raw `write` syscall return and a branch to an exit-status-1 stub sharing `main`'s
  `leave; ret` epilogue. It does not construct a `Result` value, carry or print an
  `IoError` payload, unwind, or run drop glue, and it maps every negative syscall return
  to exit code 1 regardless of `errno`. Partial writes (`0 <= rax < len`) are non-negative
  and therefore treated as success by the spike's `js` branch. In real `bdc-final`,
  `write_out(...) ?` propagates a typed `std.sys.IoError` `Result` payload out of
  fallible `main` to the `EntryProgramRet.Fallible` entry shim, whose fail-exit path
  (`push_fail_exit` / `__bloody_fail_report`) prints `bloody failure: ...` (observed:
  `{ kind: Other { code: 9 }, path: <stdout> }`) and exits via `_exit(1)`. Both exit 1 on
  closed stdout, but by different mechanisms. There is also no trap-site table,
  `BodyGap` path, or stack-probe/stack-overflow handling in the spike.

## 9. How the closure's entry and runtime would link

- The closure's entry takes `argc`, `argv`, and `envp`. The spike does not build them. A
  real stage-0 runtime must read them from the initial stack (`[rsp]`, then the `argv` and
  `envp` arrays) and pass them to the program's entry. The spike ignores them.
- The spike exits with `exit_group` without flushing any runtime buffers (it has none; it
  writes straight to fd 1). The closure's entry tail and fail-exit path call `fflush`
  (`push_entry_main_tail` and `push_fail_exit`). The real runtime must flush its own
  buffers before exit. That is a runtime design item.
- The spike's syscall set is `{write (1), exit_group (231)}`. `std/rt/` and `std/sys/`
  reference a much larger set, including raw `syscall(N)` call sites and named calls for
  io_uring, epoll, pidfd, and futex. This report does not list that set. Deriving it is
  part of Phase 3 slice 7.
- The spike does not align the stack beyond the kernel's entry state, and it calls only
  its own functions (`_start` calls `main` from the kernel's initial stack pointer). SSE
  code will need 16-byte alignment at each call, which is the real runtime's obligation.
- The closure uses the symbol `__bloody_rt_tls` in about 140 places. Whether that names a
  TLS segment or an ordinary global needs a check in slice 7. The spike has no TLS.
- The real linker must emit `PT_GNU_STACK` (section 7).

## 10. CI record

Historical `stage0.yml` runs on `migration/phase-2-execute` (before `fails` and `?` were
added). `spike` then ran `zig build test-spike`, `zig build spike`, and `run-hello.sh`:

| Run | Commit | Result |
|---|---|---|
| `ps_xp65r3h8x0` | `891e23f1` | `zig-toolchain` succeeded. `spike` failed in the hello step with `zig-out/bin/bdc0-spike: not found` (exit 127). The two steps before it had passed, so all 14 unit tests passed in CI, and the compile succeeded. The cause was the build graph: the spike step depended on the compile step, not on the install step, so the binary was never installed to `zig-out/bin`. The fix is `4fb15fb6`. |
| `ps_059flj1750` | `4fb15fb6` | Passed. `zig-toolchain` succeeded. `spike` succeeded (attempt 1, 06:08:02 to 06:09:19 UTC, 77 s). The hello step printed `spike hello: stdout matches hello/expected.txt and the exit status is 0`. `build-bdc-final` also succeeded in `ps_059flj1750` (2 min 18 s, `depot-ubuntu-24.04-4`). |

Current `stage0.yml` runs on branch `phase2/w3-real-hello` (PR #10). `spike` runs
`zig build test-spike`, `zig test bootstrap/spike/src/main.zig`, `zig build spike`,
`run-hello.sh`, `readelf`/`objdump` inspection, and the closed-stdout exit-1 check on
`depot-ubuntu-24.04`. `real-hello` builds `bdc-final` via `build-bdc-final`, installs
clang-23/lld-23, and runs `load --stage-only`, `check`, `build --dev`, and both binary runs
on the byte-identical `hello.bd` on `depot-ubuntu-24.04-4`. Durations below are from
`depot ci steps` (first `Set up job` start to `Complete job` end) unless marked as
`gh pr checks` durations.

| Run | Event | Commit | `zig-toolchain` | `spike` | `real-hello` |
|---|---|---|---|---|---|
| `dqfl7c79p7` | `workflow_dispatch` | `63cb483a` (full `63cb483a5079a77879745c012f0e86dda072d02d`) | success, attempt `zgtw8dkzb2`, 13:05:54.338–13:06:31.494 UTC (37.2 s) | success, attempt `21274mkms7`, 13:06:37.035–13:08:08.160 UTC (91.1 s); 21/21 tests; hello stdout/exit 0; closed stdout exit 1 | success, attempt `nf1bxbx3xc`, 13:05:54.334–13:08:36.406 UTC (162.1 s, `build-bdc-final` step 113.898 s); `check`/`build` ok, real binary exit 0 and exact stdout, closed stdout exit 1 |
| `vx0mbnvdbs` | `pull_request` (PR #10, opened) | `63cb483a` (PR head `63cb483a5079a77879745c012f0e86dda072d02d`) | `stage0.yml` success, attempt `zccnvts6q7`, 13:05:55.089–13:06:38.014 UTC (42.9 s; `gh pr checks` 46 s) | `stage0.yml` success, attempt `qnj4cnddsq`, 13:06:43.270–13:08:11.320 UTC (88.1 s; `gh pr checks` 1m32s); 21/21 tests; closed stdout exit 1 | `stage0.yml` success, attempt `h7qd91nlhr`, 13:05:55.609–13:08:57.904 UTC (182.3 s; `gh pr checks` 3m5s); `build-bdc-final` step 127.346 s; real binary checks passed |
| `4ptzswv7zq` | `workflow_dispatch` (final run on report commit) | `7ec54907` (full `7ec54907e942c4659e25f4237b163aeffed7d859`; `bootstrap/`, `build.zig`, `stage0.yml` byte-identical to `63cb483a`) | success, attempt `sz99qqqtns`, 13:16:01.087–13:16:21.769 UTC (20.7 s; `gh pr checks` on `7ec54907` 23 s) | success, attempt `fctdzr73g1`, 13:16:26.975–13:17:33.315 UTC (66.3 s; `gh pr checks` 1m9s); 21/21 tests; same `program.o`/`program` SHA-256 as `dqfl7c79p7`; closed stdout exit 1 | success, attempt `vdg7p7k0tw`, 13:16:01.271–13:18:56.145 UTC (174.9 s, `build-bdc-final` step 121.279 s; `gh pr checks` 2m44s); same `bdc-final` SHA-256 `d6585341...`, real binary 183,496 bytes, exit 0 and exact stdout, closed stdout exit 1 |

PR #10 `ci.yml` checks on the docs commit `7ec54907` (run `w34p1bgrm5`): `ci.yml` `check`
passed (attempt `53bw3cp3kc`, 13:15:58.938–13:16:40.715 UTC, 41.8 s; `gh pr checks` 45 s),
`migration-audit` passed (attempt `796v3k43f6`, 13:16:00.176–13:16:36.831 UTC, 36.7 s;
`gh pr checks` 40 s), and `ci-merge-gate` passed (attempt `kwn16dk365`, `gh pr checks` 3 s).

PR #10 `ci.yml` and hygiene checks on `vx0mbnvdbs` (commit `63cb483a`):

| Check | Result | Attempt / evidence |
|---|---|---|
| `ci.yml` `scope` | pass (`gh pr checks` 4 s) | attempt `xpd6f2rqc0`; `compiler` scope output false, so `stage1-build`/`compiler-tests`/etc. skipped |
| `ci.yml` `check` (includes `tools/kaizen-check --strict`) | pass, 13:05:55.345–13:06:36.280 UTC (40.9 s; `gh pr checks` 44 s) | attempt `ksrptx3jvc` |
| `ci.yml` `migration-audit` (`audit 1a` and `audit 1b`) | pass, 13:05:55.402–13:06:56.555 UTC (61.2 s; `gh pr checks` 1m4s) | attempt `dcbfrw1r8d`; audit step itself 13:06:37.804–13:06:56.362 UTC |
| `ci.yml` `ci-merge-gate` | pass (`gh pr checks` 3 s) | attempt `5d36bl9639` |
| `kaizen-check.yml` `check` | pass (`gh pr checks` 21 s) | attempt `8624fw77lv` |
| Local pre-push hygiene | pass | `sh tools/kaizen-check --strict` exit 0, `zig run migration/bloody-migrate.zig -- audit 1a --root .` clean, `audit 1b --root .` clean, `zig fmt --check` clean, `zig test` 21/21 pass |

No `stage0.yml` run failed on `phase2/w3-real-hello`: the code push (`63cb483a`), its PR
run (`vx0mbnvdbs`), and the final dispatch run on the report commit (`4ptzswv7zq`, commit
`7ec54907`) all passed every job (`depot ci steps` `conclusion` verified `success` or
`skipped` for every step of every listed attempt). (Historical failure `ps_xp65r3h8x0`
from `migration/phase-2-execute` is retained above.)

Process finding. `zig build --help` compiles `build.zig`, but it cannot catch a step that
never installs its artifact. The local check passed, and CI caught the error. Stage-0 build
wiring needs a CI run before it is trusted, and the AGENTS.md rule already says so.

## 11. Gaps the spike does not close

Three gaps listed in the first W3 report are now closed (verified in `real-hello`, run
`dqfl7c79p7` attempt `nf1bxbx3xc` and PR run `vx0mbnvdbs` attempt `h7qd91nlhr`):

- **Real parser and checker acceptance — closed.** `hello.bd` is now parsed, checked, and
  compiled by real `bdc-final` (`load --stage-only .` → `ok: load`, `--frozen check
  app/src/main.bd` and `check main` → `ok: check`, `--frozen build --dev main` → `ok:
  built main`), and the produced executable runs with exit 0 and exact `expected.txt`
  stdout. The spike still uses its own Zig parser internally (it cannot run
  `compiler/syntax/` in stage-0 Zig), but the syntax is no longer unverified by the real
  parser.
- **`write_out` failure (`fails { std.sys.IoError }`) — closed.** Real `write_out`
  (`std/sys/host.bd:174`) declares `fails { std.sys.IoError }`. `hello.bd` propagates it
  with postfix `?` and declares `fails { std.sys.IoError }` on `main`, which real
  `bdc-final` accepts. Source and CI evidence on bare calls: real `call_finish_raised`
  rejects a bare failable call in `FailureMode.Plain` with `UnhandledFailure`
  (`compiler/check/call/args.bd:346`), even inside a `fails { ... }` function — failure
  must leave via `?` or be caught. The spike now enforces the same rule (`write_out`
  without `?` is a `CheckFailed` error, `?` requires `std.sys.IoError` in `fails`). On
  failure with fd 1 closed, the real binary propagates `IoError` out of `main` and exits
  1 (`bloody failure: { kind: Other { code: 9 }, path: <stdout> }`); the spike binary also
  exits 1.
- **Argument type (`[u8]` vs string literal) — closed.** Real `write_out` takes `bytes:
  [u8]`, and a Bloody string literal coerces to `[u8]` in call arguments. `bdc-final`
  accepted `std.sys.Stdio.write_out("hello, bloody\n")?` unmodified (matching
  `compiler/check/service_guess_tests.bd:7`, which already writes `std.sys.Stdio.write_out("")?`).
  The remaining difference is only inside the spike's own checker, which labels literals
  `.str` and passes their bytes straight to `write` (section 12).

Remaining gaps the spike does not close:

- **Executable shape.** No `PT_GNU_STACK`, no section headers in `ET_EXEC`, no
  partial-write loop (a short positive write `0 < rax < len` is treated as success, and
  `rax == 0` is also treated as success because `js` branches only on `rax < 0`), and no
  `EINTR` handling (`-EINTR` would exit 1 in the spike rather than retry).
- **Failure payloads and unwinding.** Spike `?` jumps to exit status 1 on a negative
  syscall return; it does not build, forward, or drop an `IoError` value, run unwinding or
  cleanup glue, or print a failure diagnostic. Only `write_out` supports `?`, and only
  `std.sys.IoError` is an accepted `fails` entry (no multi-error rows, `try`/`catch`,
  `fail`, or `??`).
- **Targets.** `aarch64-macos` and `x86_64-windows` are not built, by either `bdc0-spike`
  or the `real-hello` job. D8 places them after Linux x86-64.

## 12. Front-end surfaces the spike bypasses or special-cases (input to W5)

- **Parser.** The spike has its own lexer and parser in Zig. It does not use
  `compiler/syntax/`, and it does not load manifests or workspaces. It parses `fails` and
  postfix `?` into its own AST; `real-hello` separately verifies that `hello.bd` is also
  accepted by `compiler/syntax/` and real manifests/workspaces, but the spike binary does
  not run them.
- **Names.** One flat scope, with no namespaces, imports, or shadowing rules.
  `std.sys.Stdio.write_out` is recognised by its full path only, and `std.sys.IoError` in
  `fails` by its exact dotted string. (Real `bdc-final` binds `main` at root namespace
  `main` because `hello.bd` has no `namespace` header; the spike ignores namespace
  mechanics altogether.)
- **Effects.** `needs` is checked only to require `std.sys.Stdio` when `write_out` is
  called; other `needs` names are parsed and accepted without checking, and the spike
  never checks that a caller actually provides `Stdio` (real `main` auto-wires default
  layer `std.sys.SystemStdio`, which the spike's `_start` has no analogue for — the spike
  simply emits a raw `write` syscall). `fails` is now parsed and checked, but restricted
  to `std.sys.IoError` only: other failure names are rejected, and `?` on `write_out`
  requires `std.sys.IoError` in `fails`. No `provide`, `try`, `catch`, `fail`, `??`, open
  callback failure rows, or user error types. Bare `write_out` without `?` is rejected
  (matching real `FailureMode.Plain` rejection), whereas other effects on functions are
  not modelled.
- **Types.** Spike internal types are `int` (`i64`, no width), `str` (string literals
  only, passed as raw bytes to `write_out`), and `unit`. `main` may return `u8` (integer
  tail) or unit (unit or absent tail), and the spike never range-checks the `u8` result.
  Real `bdc-final` types `let answer` and `answer - 42` as `u8` via bidirectional
  inference and checks `u8` arithmetic rules itself. String literal to `[u8]` parameter
  coercion is verified on the real side, not modelled as a byte-slice type in the spike.
- **Expressions.** `+`, `-`, `*`, parentheses, names, integer and string literals,
  `write_out` calls (bare or `?`), and postfix `?` parsed generally as `Expr.propagate`.
  The checker accepts `?` only on a direct `std.sys.Stdio.write_out(...)` call whose
  result is unit; `?` on names, integers, arithmetic, string literals, or nested `?`
  parses and fails at the checker (`CheckFailed`), not at the parser. No division,
  remainder, comparisons, boolean operators, `if`, `match`, closures, field access,
  `??`, or `try`. Unsuffixed decimal literals only (`42u8` is not lexed by the spike).
- **Statements.** `let` takes no type annotation and no `mut`, and `let` initialisers
  must have type `int` (so `let _ = write_out(...)?` is rejected by the spike because
  `?` yields unit; real Bloody also has `let _ = ...?` discards, e.g.
  `let _ = std.sys.Stdio.read_all_bytes(0u64)?` in `compiler/check/service_guess_tests.bd:8`,
  whose unit-returning `?` also differs from the spike's integer-only `let`). An expression statement must have type unit,
  which in the spike means only `write_out(...) ?`. The `;` is optional, so a statement
  ends when the next token is not `;` and not part of the expression (including at `}`);
  the spike's next-token statement boundary rule is not a general implementation of real
  semicolon-free grammar rules, though `hello.bd` itself passes real `check`.
- **Lexical.** Only `//` comments. String escapes are `\n`, `\t`, `\\`, and `\"`.
  Interpolation with `$` is rejected. Numeric literals are decimal only: no hex, no
  separators (`_`), and no type suffixes (`u8`, `i64`, etc.).
- **Module.** One `fn main` named `main` (the parser accepts `fn main` with or without
  `pub`; `resolve` checks the name `main` and arity, and `hello.bd` writes `pub fn main`
  as real `main` requires). No parameters, no `namespace` header, and no imports.
- **Diagnostics.** The first error only, with no recovery, formatted
  `<path>:<line>:<col>: <message>` on stderr and driver exit status 1.

## 13. Findings the plan requires

- Backend and why: section 2.
- How the closure's entry and runtime would link: section 9.
- Time per stage and what it implies for Phase 3: section 5.
- Parser and checker surfaces the spike bypasses or special-cases: section 12.
- Encoder coverage: section 6. ELF writer and linker coverage: section 7.
- Deviations from the closure's lowering model: section 8.
- Each section above (sections 1 through 13) has content, and none is left empty.
