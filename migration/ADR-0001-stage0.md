# ADR-0001: Stage-0 bootstrap architecture, native backend, and compiler ownership

- **Status:** Proposed for G2 approval (design complete; G2 sign-off not yet granted).
- **Date:** 2026-12-26.
- **Decision owner / named G2 approver:** `iResolved` (maintainer; GitHub `awfixer`, the
  repository owner named in `ROADMAP.md` and O2). Approval is recorded by the maintainer's
  G2 decision in the G2 package (`migration/PHASE-2-REPORT.md`), not by this file alone.
- **Package owner (implementation and upkeep):** `iResolved` (O2 assigns unassigned Phase 2
  packages to `iResolved`; D16 ownership is recorded in section 7 below).
- **Sources:** `ROADMAP.md` D4, D7–D9, D12–D20 and gates G2–G4;
  [`PHASE-2-PLAN.md`](PHASE-2-PLAN.md) W2–W10 and section 9 R1–R10, O1–O10;
  [`PHASE-2-SPIKE.md`](PHASE-2-SPIKE.md); [`../bootstrap/TRUST.md`](../bootstrap/TRUST.md);
  [`../bootstrap/zig-toolchain.json`](../bootstrap/zig-toolchain.json).

---

## 1. Decision in one sentence

Build stage-0 (`bdc0`) as a Zig-written, closure-complete-only compiler of the bootstrap
dialect on Linux x86-64 that uses its own Zig-native x86-64 emitter and Zig-native static
linker (no LLVM, LLD, C compiler, or libc in its codegen path) solely to produce the
Bloody-written production compiler `bdc1`, whose long-term backend is the Bloody-written
native x86-64 backend ("the Zig backend", R7) with `bdc2 == bdc3` as the self-host fixed
point, while `bdc` remains the single production compiler.

## 2. Architecture: Option A (`bdc0`) chosen, Option B (full Zig rewrite) not committed

### Chosen: Option A — Zig stage-0 compiler `bdc0` (D7, O9, Q1, O10)

- `bdc0` is written in **Zig 0.17.1** (exact pin O9, SHA-256 checksums per host in
  `bootstrap/zig-toolchain.json`, exact-version refusal in `build.zig` and
  `minimum_zig_version` in `build.zig.zon`).
- `bdc0` implements only the **bootstrap dialect** (D8): the language subset exercised by
  the non-test production closure (`compiler/`, `std/`, `pkg/core`, `pkg/binfmt`,
  `pkg/diff`, `pkg/verify` — exact file set fixed by W1 inventory, not by line greps).
- `bdc0` compiles the closure on **Linux x86-64 first** (D8) to produce `bdc1`. Other
  targets (`linux-arm64`, `macos-arm64`, `windows-x86_64`) follow D8's ordering and enter
  stage-0 scope only per the Phase 3 target slices with their pinned checksums and CI lanes.
- Stage-0 Zig source lives in `stage0/` and non-source bootstrap material (dialect,
  inventory, verification, backend ledger, trust/pin policy) lives in `bootstrap/` (Q1).
  The W3 spike prototype stays in `bootstrap/spike/` (O10).

### Why Option B (a full Zig compiler rewrite) is not committed (D7)

1. **Ownership and single production compiler:** rewriting the whole compiler in Zig
   would create a second full implementation competing with `bdc` in every subsystem
   (generics, traits, ownership, effects, comptime, package tooling, LSP, incremental
   query store). D7 explicitly rejects accidentally building two full compilers.
2. **Divergence from language evolution:** the language is still moving (W5 dialect and
   W6 reductions show how much surface closure code exercises). Bloody's compiler source
   is the executable specification of the language; porting all of it to Zig would fork
   that specification immediately and require double maintenance of every language fix.
3. **Bootstrap goal is narrow:** the goal is to replace the pinned `v0.0.21` binary seed
   bridge with a source-and-binary-pinned, auditable bootstrap chain that reaches a
   self-hosting Bloody compiler without a pre-existing compiler binary (D7, D16, D17).
   Only a closure dialect compiler is needed for that — not product features (D9).
4. **A staged path A → B is neither promised nor forbidden:** D7 permits evaluating a
   staged move toward more Zig only if measurements later show a benefit. No stage-0
   module, interface, or directory layout may assume a future full Zig rewrite. Any such
   proposal requires its own maintainer ADR after G5.

## 3. Feature cut: closure-complete only (D9)

`bdc0` implements every semantic feature exercised by the closure and listed in
`bootstrap/dialect/MATRIX.tsv` (W5), subject to W6 closure-reduction decisions
(pre-expansion or source rewrite). It deliberately does **not** implement product
features (D9):

- LSP, lint, and editor integrations;
- incremental query store / K2 caching as a product feature (stage-0 may use simple
  in-memory maps for one compilation; no persistent incremental query database);
- package manager CLI (`bdc add`, `update`, registry, publish, install); stage-0 only
  **reads** `workspace.bd` and `package.bd` manifests (members, batches/globs, package
  roots, `deps`/`test_deps` as needed by the dialect) to resolve the closure graph;
- rich human diagnostic rendering (codes, colors, snippets as product UX); stage-0 emits
  deterministic line-oriented diagnostics to stderr sufficient to drive backlogs;
- test runner (`test` blocks are outside the production closure scope until slice 9 per
  Q8 — production closure first, tests join at slice 9);
- sanitizers, DWARF debug info / `--symbols` bundles, profile/PGO tooling, `--emit-ir`
  LLVM export, emit-C, and multi-target backend optimization for non-bootstrap targets.

## 4. Backend choice and evidence (D19, R1, R2, R5, R9; W3 spike)

### Options and trade-offs

R1 (plan section 9) reopened Q4 and withdrew the earlier emit-C lean. The three candidate
backends for stage-0 were:

| Option | Codegen path | Trusted base (D15 narrowed by D19) | Pros | Cons / decision |
|---|---|---|---|---|
| (a) Emit LLVM IR, call Clang | BIR/AST → `.ll` text → `clang` / `libLLVM` → `.o` → `ld.lld` | LLVM + Clang + LLD + C sysroot/libc | Reuses closure's existing lowering model conceptually; strong optimizer | **Withdrawn / rejected (R1, D19).** Maintainer does not want an LLVM-backed stage-0; keeps large opaque toolchain and non-determinism/dependency surface in the bootstrap path. |
| (b) Emit C, compile with `zig cc` | AST/typed → C → Zig's bundled Clang → `lld` | Zig 0.17.1 archive (which bundles Clang/lld/libc) + linker | Smallest *code* to write (Q4's original lean); no LLVM in Zig source | **Rejected (R1, D19).** A C compiler (Clang) still performs code generation and linking, so bootstrap correctness and stage equality depend on Clang's IR passes, flags, and libc headers; R9 static raw-syscall output is harder to guarantee cleanly. |
| (c) Zig-native x86-64 emitter + Zig-native ELF writer + Zig-native static linker | Source → typed form → x86-64 machine code → ELF `ET_REL` → ELF link → static `ET_EXEC` | **Zig 0.17.1 alone** (`bootstrap/TRUST.md`) | No LLVM, no LLD, no Clang, no C compiler, no libc anywhere in codegen or link; directly auditable machine code; deterministic by construction; satisfies R9 raw syscalls and R5 native instruction encoding | **CHOSEN (D19, R1, R2).** Largest implementation effort (encoder breadth, ELF sections/relocations, TLS, stack alignment, calling convention). Mitigated by D9 closure-only scope, W6 reductions, existing `compiler/asm` native lowering as reference, and W10 ledger discipline. |

Emit-LLVM-IR and emit-C options are rejected for stage-0 (D19). Stage-0 also rejects any
call to `zig cc`, `zig build-obj` for closure codegen, or Zig's own LLVM backend: those
would smuggle LLVM/Clang back into codegen (D19's "Zig-native" means machine code emitted
by `bdc0` itself, written in Zig). Zig itself is the compiler that builds `bdc0`'s own Zig
source — that is Zig 0.17.1 as the sole stage-0 trusted base (`TRUST.md`), not codegen for
closure programs.

### W3 spike evidence (measured)

Source: [`PHASE-2-SPIKE.md`](PHASE-2-SPIKE.md), sections 1–10, and CI run `ps_059flj1750`
(commit `4fb15fb6`, authoritative green run of `zig build test-spike`, `zig build spike`,
and `run-hello.sh` on `depot-ubuntu-24.04`; earlier run `ps_xp65r3h8x0` caught an install
dependency wiring bug in `build.zig`, fixed in `4fb15fb6`).

Measured results:

- **Checkpoints 1–3 all reached** within the W3 scope-based timebox (Q7): parse, resolve,
  type-check → x86-64 machine code → ELF `ET_REL` → Zig-native static ELF link → running
  static executable printing `hello, bloody\n` and exiting 0 on `x86_64-linux`.
- **Zero external tools in compile path:** `readelf` and `objdump` were used only by the
  agent/report to inspect outputs, never by the spike driver. Output ELF had no
  `PT_INTERP` and no dynamic dependencies (`ET_EXEC`, entry `0x401000`, two `PT_LOAD`
  segments: `0x400000` RX, `0x402000` RO).
- **Sizes and unit tests (original W3 hello):** `program.o` = 928 bytes, linked `program` =
  8,206 bytes locally; 14/14 Zig unit tests passing locally and in CI (`zig build
  test-spike`); ~1,600 lines of Zig including tests, written in one session with no
  timebox overrun.
- **Per-stage timings** (nanoseconds, one-function input — explicitly *not* closure
  throughput estimates):

  | Stage | Local Debug (1 run) | CI `ps_059flj1750` Debug (`depot-ubuntu-24.04`) |
  |---|---|---|
  | parse | 192,347 | 67,040 |
  | check | 50,904 | 34,860 |
  | lower | 24,388 | 10,700 |
  | codegen | 63,100 | 19,940 |
  | link | 38,678 | 14,170 |
  | write | 202,849 | 64,370 |

- **Encoder and linker coverage at original W3:** 19 encoder methods (rax, rcx, rsi, rbp,
  rsp, plus edi/edx immediates; no SIB, no r8–r15, no SSE, no conditional branches beyond
  `call`), `R_X86_64_PC32` and `R_X86_64_PLT32` relocations patched as `S + A - P` checked
  to 32 bits, entry `_start`, syscalls `{write (1), exit_group (231)}`.
- **Phase 3 estimate implication (plan W3 finding):** spike timings measure a single tiny
  function and are not extrapolated to closure scale. Effort implications come from (i) the
  measured size of a working end-to-end slice (~1.6k Zig lines for the original 19 encoder
  forms; W3 real-hello extension on PR #10 uses 22 forms with `test rax, rax`, `js rel32`,
  `jmp rel32`), (ii) W1's now-committed parser-measured construct weights
  (`bootstrap/inventory/summary.md`, PR #11 head `3558da47`), and (iii) W6's reduction
  targets — informing Q12 slice effort ranges (S/M/L) in the G2 report.
- **W1 parser-based closure inventory measured and CI-verified (PR #11, head `3558da47`,
  2026-12-26):** `closure-inventory` green on push run `ps_qs7f0lpfjt` (attempt
  `d4mv33x9fm`) and PR run `ptcrtk9nm3` (attempt `djtqkf8697`), each passing a two-run
  `diff -r` determinism gate and committed-baseline `diff -u` gate on all 7 generated files
  in `bootstrap/inventory/`, with 0 parse errors, 0 lex errors, and 0 internal cross-check
  errors. The filename scope is **1,529 files** = **1,523 non-manifest modules**
  (`bloody.parse`, `row_kind = module`) + **6 `package.bd` manifests**
  (`bloody.parse_data_expr`, `row_kind = manifest`), including the 2 `*_spec.bd` files.
  `LoadPurpose.Ordinary` production module graph is **1,520 modules** — exact set bridge:
  1,523 filename modules − 4 `.Test`-batch modules (`compiler/bind_spec.bd`,
  `compiler/resolve/resolve_spec.bd`, `compiler/syntax/tests.bd`,
  `pkg/verify/verify_walks.bd`) + 1 `compiler/eval/interp_test.bd` (ends `_test.bd` so the
  filename filter omits it, yet claimed by `eval` batch under `Ordinary` because explicit
  batches do not run implicit test-file splitting) = 1,520. All 20 `test_items` on the
  1,523-module filename scope sit in 3 of those 4 `.Test` files; `Ordinary` has **0**
  `test_items`. ROADMAP's earlier `1,527 / 935,062` baseline bridge is also exact in
  `summary.md` (`1,527` `_spec`-excluded files + `2` `_spec.bd` files = `1,529`; lines
  bridge exactly with the 4 named post-snapshot edits and 47 no-trailing-newline files).
- **Extended spike input verified by both `bdc0-spike` and real `bdc-final` (2026-12-26,
  PR #10 / `PHASE-2-SPIKE.md`):** the maintainer approved closing section 11's parser,
  `fails`, and argument-coercion gaps. `hello.bd` is now the exact real Bloody input
  (sha256 `a7264f66cb5d5e4d4c2b9b7d94b0be85a6fc39a79c20836dde83bf5631662bef`):
  `pub fn main() -> u8 needs { std.sys.Stdio } fails { std.sys.IoError }` with
  `std.sys.Stdio.write_out("hello, bloody\n")?` and integer `let`/tail arithmetic.
  Both `bdc0-spike` and real `bdc-final` (`bdc 0.0.21 (#12ef2890)`, sha256
  `d65853410dda425e1f338a1c1279c71625a5aad0cdc680c0b2455a350a81a1d1`) parse, check,
  compile, link, and run it to byte-identical `hello, bloody\n` stdout and exit status 0.
  - CI: `stage0.yml` run `4ptzswv7zq` (all three jobs green: `spike` attempt `fctdzr73g1`,
    `real-hello` attempt `vdg7p7k0tw`) and pull-request run `gs5n81g5dt` on PR #10 final head
    `d174fb45` (code paths byte-identical to tested commits); PR `check` and
    `migration-audit` green.
  - Unit tests: **21** (up from 14; +7 covering `fails`/`?` lex, parse, check, codegen,
    encoder). Zig `test` passes locally (`zig test`, AGENTS.md-allowed) and CI
    (`zig build test-spike` + explicit `zig test`).
  - Encoder: **22 instruction forms** (`hello` uses **21**, only `imul` test-only). Three
    forms added: `test rax, rax` (`48 85 C0`), `js rel32` (`0F 88 cd`), and `jmp rel32`
    (`E9 cd`), with internal `.text` relative jumps patched by `Asm.patchRel32` (no new
    ELF relocations or symbols).
  - Sizes (extended build): spike `program.o` = **944 bytes**, linked spike `program` =
    **8,206 bytes** (`.text` = 178 bytes), real `bdc-final --dev` binary = **183,496 bytes**
    (`sha256` reproduced byte-for-byte across runs). Report section 5 has updated CI
    per-stage timings; order-of-magnitude conclusion (single tiny function, not closure
    throughput) is unchanged.
  - Failure propagation proof: with stdout fd 1 closed, **both** executables exit with
    status **1** — the spike checks negative `rax` (`-EBADF`) after `write` and branches
    to `mov eax, 1` in the shared epilogue (`_start` runs `exit_group(1)`), and the real
    runtime reports uncaught `std.sys.IoError` (`kind: Other { code: 9 }`, `EBADF`) and
    exits 1. The string literal also coerces cleanly to `write_out`'s `[u8]` parameter.

### Remaining backend gaps between spike and slice 7/8 (carried into W5 and W7)

Recorded honestly from `PHASE-2-SPIKE.md` sections 7–9 and 11 (and W5 inputs):

- **Executable format:** spike writes no section headers (`e_shnum = 0`) and omits
  `PT_GNU_STACK` (real stage-0 linker must emit `PT_GNU_STACK` with explicit flags, and
  stage-0 must not rely on kernel defaults), `PT_GNU_RELRO`/`.bss`/`.data` handling for
  closure globals, GOT/PLT entries, `R_X86_64_64`, symbol sizes, TLS sections.
- **Calling convention and values:** real closure functions need System V AMD64 C ABI
  parameter/return classification (shared concepts with `compiler/codegen/abi.bd` and
  `compiler/codegen/cabi.bd`, implemented in Zig for `bdc0`), stack 16-byte alignment at
  every call (for SSE spills and closure calls), `argc`/`argv`/`envp` read from the
  initial process stack and passed to entry, and buffer flushing / exit semantics.
- **Integers and values:** spike uses 64-bit slots with no width/overflow model and no SSA
  or register allocation; closure requires all integer widths, signed/unsigned overflow
  rules, float/SIMD paths used by closure, and layout-exact structs/enums/slices matching
  `compiler/bir/layout_hash.bd` (slice 4 oracle). In the extended spike `hello` values
  (`u8` return and literals) are still held in 64-bit slots without width range checks.
- **Syscall/runtime breadth:** spike syscall set is only `{write, exit_group}`. The real
  runtime (`std/rt/`, `std/sys/`) uses a much larger syscall surface (io_uring/epoll/
  pidfd/futex etc.) and `__bloody_rt_tls` (~140 references — whether TLS segment or
  ordinary global and initial-exec model must be settled in slice 7; W5 runtime rows
  specify stage-0 runtime subset).
- **Inline asm (R5):** a native encoder for the closure's used instruction subset, with
  out-of-subset instructions reported as findings, never silent fallback to LLVM asm. W1
  inventory measures source-level asm usage (notably: Bloody source has no `asm` keyword
  block; native machine instruction needs come from closure lowering of intrinsics,
  `black_box`/barriers, atomic/fence operations, SIMD, and C FFI/ABI glue — see W5 `SPEC.md`
  intrinsics and inline-asm rows and `bootstrap/inventory/summary.md` for the measured
  mapping). Existing native encoder code in `compiler/asm/x64.bd`, `compiler/asm/native/`,
  and `compiler/asm/lower_x64.bd` (written in Bloody) serves as reference and as R7 reuse
  base.

## 5. Production backend direction (D20, R1b, R3, R4, R6, R7, R8)

This ADR decides stage-0 (`bdc0`). It also records how production (`bdc1`, `bdc`) relates
to that choice so stage-0 does not paint production into a corner:

1. **Two backend contexts, named distinctly:**
   - **Stage-0 backend (in `bdc0`, written in Zig):** native x86-64 emitter + native ELF
     writer/linker, Zig-native (D19). It never calls LLVM, LLD, Clang, or `zig cc`.
   - **Production "Zig backend" (in `bdc1`/`bdc`, written in Bloody — R7, D20):** despite
     its name, R7 defines this explicitly as "the native x86-64 backend with no LLVM and
     no LLD, written in Bloody. It is not a call to Zig's own toolchain". Production code
     must **not** satisfy R7 by invoking `zig cc`, `zig build-obj`, Zig's bundled LLVM, or
     libLLVM.
2. **Reuse boundary between them:** stage-0's Zig emitter/linker code in `stage0/` cannot
   be linked into Bloody `bdc` (D12 requires Bloody implementation code for production).
   Reuse happens at the **design and encoding level** (instruction encodings, relocation
   formulas, ELF layout rules, stack-alignment and ABI rules proven in `stage0/` and in
   `PHASE-2-SPIKE.md`) and through **porting to Bloody**, building on the Bloody native
   lowering and object writers that already exist in the closure:
   `compiler/asm/native*.bd`, `compiler/asm/lower_x64.bd`, `compiler/asm/x64.bd`,
   `compiler/asm/obj_elf64.bd`, `compiler/dev_x64/elf.bd` (`standalone_elf_with_consts`),
   `compiler/dev_x64/elf_dyn.bd` (`dynamic_elf`), and the AArch64 counterparts for arm64
   lanes (details, file-level reuse map, and remaining gaps are in W10's
   `bootstrap/backend/DESIGN.md`).
3. **LLVM and LLD in production are temporary and ledgered (D20):** production `bdc1` and
   `bdc` retain LLVM IR emission, Clang, libLLVM, and LLD only where needed until all four
   R3 exit bars hold. Every LLVM or LLD use is listed with its owning slice and exit
   condition in `bootstrap/backend/LEDGER.tsv`, checked in CI against the tree.
4. **The four R3 exit bars (all must hold before LLVM/LLD removal):**
   - Stage equality holds with the Zig backend (`bdc2 == bdc3` per R8, or W7 named
     semantic fallback where byte equality is proven impossible).
   - The full core `compiler-tests` suite passes on it (no skipped closure tests without
     an approved exception row in `bootstrap/oracle/DIFFS.md`). Core scope excludes the
     C-source-compiling fixture tests that the maintainer's 2026-12-26 foreign-C decision
     places in opt-in external-tool test lanes outside core/default graphs (explicit
     policy scope, not silent waivers — see C-source policy bullet in section 11).
   - Runtime performance is within **10% of LLVM** (`T_zig <= 1.10 × T_llvm`) on the R10
     benchmark set (everyday benchmarks), measured under the W7 pinned environment by
     the W10 performance harness (`bootstrap/backend/DESIGN.md` and machine-checked
     `bootstrap/backend/perf-harness.tsv` specify the three offline deterministic
     Bloody driver workloads on `etl`, `todobackend`, and `webhook-hub` and the `bbench`
     ABBA protocol: parity clean, median ratio `R <= 1.10` AND one-sided 95% bootstrap
     upper bound `R_hi95 <= 1.10`, native runtime/std Phase B on both arms, and unequal
     binary hashes, because today's `everyday-bench` CI job builds and tests three apps
     without timing them).
   - Every target in the release matrix has a green Zig-backend lane (compiler release
     matrix targets and their triples are enumerated in `bootstrap/backend/DESIGN.md`;
     x86-64-only emission is slice 7's start, not the R3 end state — arm64 lanes require
     AArch64 native lowering reuse).
   Owners for each R3 exit bar and each ledger exit condition are named in
   `bootstrap/backend/DESIGN.md` (W10 acceptance).

Maintainer rulings on 2026-12-26 further settle the W10 target, unwind, and selector scope
(recorded verbatim in `PHASE-2-PLAN.md` section 9, "Maintainer rulings recorded
2026-12-26 (second decision batch)"):

- **`O-W10-1` confirmed:** x86-64 first implementation order (D8) with AArch64 native
  lowering required for R3 bar 4 — R7's "x86-64" names first target order, not an arm64
  exclusion.
- **`O-W10-2` decided ("4 targets + wasm native by R3"):** in addition to the 4
  release-matrix native lanes, wasm32 exits LLVM by R3/cutover and requires a **native
  wasm32 object writer implemented before cutover** (a 5th native object format on the
  cutover critical path; W10's `E7-R3-BARS` gate conjunction includes its green native
  lane and removal of wasm LLVM codegen). Non-release cross targets (`macos-x86_64`,
  `Aarch64Windows`, mobile) stay outside R3 bars and follow post-R3 on native paths with
  transition-only LLVM cross fallback.
- **`O-W10-3` confirmed:** production native backend emits native DWARF `.eh_frame` CFI
  on ELF (Mach-O unwind sections on arm64) from shared frame layout plus a compact
  signal-safe frame-chain walker on an alternate stack (distinct from stage-0 `bdc1`'s
  deterministic trap-code exit helpers in W5's runtime plan).
- **`O-W10-8` confirmed:** backend selector is `BDC_BACKEND=llvm|native` and
  `--backend=llvm|native` — no silent fallback to LLVM on explicit `native` request;
  default `llvm` during transition until R3 then `native`; `BDC_DEV_BACKEND` stays a
  dev-provider debug knob retired after `E7`. W7 and R4 pin both comparison arms
  explicitly (`llvm` vs `native`) and pin the identical selector value for `bdc2` and
  `bdc3` fixed-point builds (alongside `SOURCE_DATE_EPOCH=0`, `BDC_OBJ_CACHE=0`,
  `BDC_CPU=x86-64`, `BDC_LTO=off`, comptime mode pin, and the chosen L-B/L-A link profile
  and sysroot pin). Stage-0 `bdc0` takes no `--backend` flag.

With those eight rulings, every G2-gated policy item is decided. Only W10's two
R3-review items remain open for R3: `O-W10-4` (non-default developer sanitizer lane)
and `O-W10-7` (optional diagnostic LLVM tool exceptions), neither of which affects
codegen, linking, or self-host equality.

## 6. Stage naming, stage chain, and self-host fixed point (D4, D7, R6, R8)

Names follow D4:

| Name | Meaning |
|---|---|
| `bdc0` | Zig stage-0 compiler (this ADR). Not a release binary; bootstrap-only. |
| `bdc1` | Bloody-written compiler built by `bdc0`. Bootstrap-only (`bdc1` is not part of byte equality, R8). |
| `bdc2` | Bloody compiler built by `bdc1` using the Bloody-written native ("Zig") backend. |
| `bdc3` | Bloody compiler built by `bdc2` using the same Bloody-written native backend. |
| `bdc-b` | Bootstrap-profile build (D4, Phase 3 slice 9): reproducible bootstrap profile output produced alongside the self-host proof. |
| `bdc` | Complete release compiler (Bloody). Sole production compiler. |
| `bdc-dev` | Complete development compiler (Bloody), shipped alongside `bdc` in release archives where applicable. |

### Exact build chain and why `bdc2 == bdc3` (R6, R8)

- `bdc0` (Zig backend written in Zig) builds `bdc1`.
- `bdc1` builds `bdc2` with **the Bloody-written Zig backend** (R6), not with LLVM. For
  that to be possible, `bdc1` (which is compiled from the closure by `bdc0` at slice 8)
  must already contain the Bloody native backend code in the closure source. Hence the
  Bloody native backend must exist in `compiler/` before slice 8 compiles the closure —
  this moves part of W10's implementation scope into Phase 3 *before* slice 8, as noted
  in plan section 10's risk bullet ("moves a W10 deliverable into the Phase 3 critical
  path"). W10's `DESIGN.md` and ledger `slice` column record which native-backend modules
  must be closure-ready by slice 8.
- `bdc2` builds `bdc3` with the **same** Bloody-written native backend and **identical
  backend/comptime build knobs**. `bdc2 == bdc3` therefore compares a Bloody compiler
  against itself across two generations, eliminating the backend difference from the
  comparison (R6 rationale).
- `ROADMAP.md` text written before R8 (`bdc1` builds `bdc2`; `bdc1`–`bdc2` equality) is
  superseded by R8; `ROADMAP.md` D7, Phase 2 item 1, Phase 3 slice 9, and G4 are aligned
  with R8 in this change so G4 and D20 no longer disagree.

## 7. Two full compilers ownership rule and lifecycle (D7, D16, O2)

- **Sole production compiler:** `bdc` (the Bloody-written self-hosted compiler) remains
  the production compiler. All language evolution, semantic changes, optimizations,
  release targets, product features, and tooling belong to `bdc` and its Bloody source.
- **`bdc0` is bootstrap-only and minimal by design:** `bdc0` exists to build `bdc1` (and
  slice smoke programs on the way there) and to provide the `check` diagnostics needed
  to close the slice-8 diagnostic backlog. `bdc0` never grows product features to match
  `bdc` (D9). After cutover (Phase 4), `bdc0` changes only when the language's bootstrap
  dialect, the Zig pin, or stage-0 reproducibility requires it — never as a venue for new
  compiler features.
- **Dialect containment rule (D16, roadmap Phase 2 item 3):** compiler and `std` source
  stay inside the bootstrap dialect specified by `bootstrap/dialect/SPEC.md` and
  `bootstrap/dialect/MATRIX.tsv` (W5). Any change to closure source or std that uses a
  construct outside the matrix (or violates a matrix `exclude` row) fails the dialect
  CI check until the spec, matrix, and stage-0 implementation are updated together in
  the same change, with owner review.
- **Recorded ownership:**
  - Stage-0 Zig source (`stage0/`), dialect spec and matrix (`bootstrap/dialect/`),
    toolchain pin (`bootstrap/zig-toolchain.json`, `UPGRADE.md`), and stored binary
    updates (`bootstrap/bin/`): **`iResolved`** (package owner per O2), with G2/G3/G4
    approvals by the maintainer (`iResolved` / `awfixer`).
  - Production compiler `bdc` (Bloody source in `compiler/`, `std/`): maintainer
    (`iResolved` / `awfixer`, repo owner in `ROADMAP.md`).
  - Phase 4 seed retirement: pinned `v0.0.21` seed bridge is removed after cutover per
    D11 and D17. D17's test-only differential oracle window after cutover is **one
    release** (O1, 2026-12-25, recorded in D17). In Phase 2 there is **no seed oracle**
    (Q9): Phase 3 oracles compare against `bdc-final` built from the same commit in CI
    (W7), never against the seed. (The seed bridge itself still builds `bdc-final` until
    Phase 3 slice 9 replaces the seed path with `bdc0`; that is build glue, not an oracle
    comparison.)

## 8. Language policy applied to stage-0 (D12)

D12 says: "Bloody first, otherwise Zig; no other outside implementation languages" and
endorses "Zig micro toolchains as much as practical (small Zig tools for build/release/
migration/checks...)" with platform formats (workflow YAML, metadata, docs, fixtures)
exempt.

Application in this architecture:

1. **Stage-0 compiler (`stage0/`, `build.zig`):** written entirely in **Zig 0.17.1**. This
   is explicitly fixed by D7/D19 (stage-0 written in Zig), so D12's "otherwise Zig" branch
   governs stage-0. No C, C++, Rust, Go, Python, or TypeScript implementation code is
   permitted in stage-0, its tests, or its build scripts. Stage-0 unit tests are Zig
   `test` blocks run via `zig build test` / `zig build test-spike` in CI; `.bd` test
   inputs and expected `.txt` outputs are fixtures (D12 fixture exemption).
2. **Production backend and closure code:** written in **Bloody** (D12, R7). The
   production "Zig backend" is a native machine-code backend written in Bloody, not Zig
   code linked into `bdc` and not a call to Zig's compiler.
3. **Phase 2 support tools:**
   - W1 closure inventory (`tools/closure-inventory/`): **Bloody**, built with `bdc-final`
     in CI, reusing `compiler/syntax/` (D12 Bloody-first and plan W1 explicit rule).
   - W1a oracle exports (`tools/oracle-export/`): **Bloody**, built with `bdc-final` in
     CI (plan W1a).
   - Small build/policy/ledger checks where parser reuse is not required: **Zig micro
     tools** (e.g. `migration/bloody-migrate.zig` precedent — `zig run` / `zig test` with
     pinned Zig 0.17.1 in CI), permitted explicitly by D12. Where a Zig check script is
     used instead of Bloody, the reason is stated (no `compiler/` dependency needed,
     instant CI startup on 2-vCPU runners) and its logic is small and unit-tested.
   - CI orchestration and platform glue: workflow YAML (platform format exemption);
     existing shell glue in `.depot` is Phase 1/4 surface governed by D12's phased
     migration, and stage-0's codegen/link path never invokes shell compilers.
4. **C toolchain (`BDC_CC`):** stage-0 neither reads `BDC_CC` nor invokes a C compiler
   (`bootstrap/TRUST.md`). `BDC_CC` remains a knob of the production LLVM compiler
   (`bdc1`/`bdc` before LLVM exit), tracked in W10's ledger.

## 9. Toolchain pin and trusted base (D15 narrowed by D19, O9)

- Pin: **exactly Zig 0.17.1** (O9), `minimum_zig_version = "0.17.1"` in `build.zig.zon`,
  `comptime` exact-version check in `build.zig`, and archive URLs + SHA-256 + byte sizes
  in `bootstrap/zig-toolchain.json` sourced from `https://ziglang.org/download/index.json`
  (index date 2026-11-02). `x86_64-linux` is `gated`; `aarch64-macos` and `x86_64-windows`
  carry checksums marked `not yet gated` (D8).
- Fetch path: `bootstrap/zig-fetch.sh` verifies archive SHA-256 *before* unpacking,
  refuses ungated targets unless explicitly requested for non-CI experiments (CI never
  sets `BDC_ZIG_ALLOW_UNGATED`), and checks `zig version` after unpacking. CI installs via
  `.depot/actions/setup-zig`. `bootstrap/zig-fetch-test.sh` tests checksum mismatch and
  ungated refusal offline, and the `stage0.yml` `zig-toolchain` job verifies the real
  archive and `zig version` in CI (`ps_059flj1750` green; W9 requires mismatched checksum
  failure test in CI too).
- Trusted base: **Zig 0.17.1 alone** for stage-0 (`bootstrap/TRUST.md`). D15's bundled
  Clang/lld/libc are excluded from stage-0's codegen and link path by D19. Zig's own
  standard library (used by `stage0/` Zig code) and the host kernel (running `bdc0` and
  the executables it emits) are part of the execution environment; `stage0` output
  targets static ELF with raw syscalls (R9).
- Zig upgrade procedure: `bootstrap/UPGRADE.md` (checksums, pin fields, fetch tests,
  W1 re-run and reconciliation, stage tests and spike, W7 stage equality, W8 stored
  binary + provenance rebuild, ADR backend assumption review, and history log with CI
  run IDs).

## 10. Stored-binary policy (D16 → W8)

Full text in [`../bootstrap/TRUST.md`](../bootstrap/TRUST.md) under "Stored binary policy
and provenance (W8)", machine-readable policy in
[`../bootstrap/bin/policy.json`](../bootstrap/bin/policy.json), verifier in
`bootstrap/bin/verify-stored-bdc0.sh`, and rebuild gate `.depot/workflows/stored-binary.yml`.

Summary of binding policy:
- Stored at `bootstrap/bin/bdc0-x86_64-linux` with
  `bootstrap/bin/bdc0-x86_64-linux.provenance.json` (Q2); plain git blobs, **no Git LFS**
  (Q3); marked `binary` in `.gitattributes`.
- Committed **only** when `stage0/` git tree or `build.zig`/`build.zig.zon` changes from
  the last stored binary — never on every CI run and never pushed by CI (`contents: read`).
- Size budget **32 MiB (33,554,432 bytes)** uncompressed (O5, set after spike), enforced
  in CI.
- Provenance (`schema_version: 1`) records source commit, `stage0_tree` and build-file
  blob OIDs (checked at both `source_commit` and `HEAD`, with `source_commit` an ancestor
  of `HEAD` and a clean worktree for stage-0 inputs), Zig version, manifest SHA-256,
  archive SHA-256, canonical build command, binary SHA-256 and byte size, CI run ID, and
  producing workflow.
- Canonical deterministic build: `zig build -Dtarget=x86_64-linux -Doptimize=safe -Dstrip=true --seed=0`
  (Zig 0.17.1 uses lowercase optimize names and `--seed` defaults to `random`; W8 pins
  `--seed=0`), cold rebuild in fresh local/global caches and fresh prefix with
  `SOURCE_DATE_EPOCH=0`, `BDC_CC` unset, compared byte-for-byte against the stored binary
  in CI on every `stage0/` change and on `main`.
- Before Phase 3 slice 1 adds `stage0/` Zig files, the job verifies policy, runs 14 offline
  provenance unit tests plus a real-Zig two-cache determinism smoke test, and passes
  without a binary (G2 criterion 9). Once `stage0/` Zig files exist, stored binary +
  matching rebuild are mandatory.

## 11. `bdc0` CLI contract and special-handling scope (ROADMAP Phase 2 item 5)

### Minimal CLI surface (slices 1–9)

| Command | Behavior | Exit status |
|---|---|---|
| `bdc0 --help` | Prints usage to stdout and exits without loading manifests | `0` |
| `bdc0 build <entry> -o <out> [--workspace <dir>]` | Loads `<dir>` (default `.`) `workspace.bd` and member `package.bd` files, resolves `<entry>` (dotted def name, e.g. `bloody.drive.main`) in the workspace member graph, compiles and links a static executable to `<out>`. `-o` is required for `build`. | `0` on success; `1` on compile/link diagnostics; `2` on usage/manifest I/O error |
| `bdc0 check <entry> [--workspace <dir>]` | Parses, resolves, type/layout/ownership/effect checks the module closure of `<entry>` without codegen or link. Used to report the slice-8 diagnostic backlog without needing link completion first. | `0` if zero diagnostics; `1` if any diagnostics; `2` on usage/manifest I/O error |

Output contract (machine-checked in W7):
- Diagnostics go to **stderr**, one per line in deterministic sorted order by
  `(file, byte_offset, code)`: `<relative-path>:<line>:<col>: <code>: <message>`.
- `build` and `check` print nothing to stdout on success. Stage timings, when requested
  with `--timings`, go to **stderr** (`timing <stage> <ns> ns`) so stdout stays clean.
- No `--emit-ir` or emit-C mode on `bdc0` (D19). No LSP/lint/package verbs (D9).
- Other flags (e.g. `-D` options, cache/store paths) are **not** part of the `bdc0`
  contract: `bdc0` builds in one process from clean memory state each invocation, which
  keeps stage builds deterministic and removes cache-invalidation bugs from bootstrap.

### Special handling required for closure (cross-reference to W5 and slice 7)

- **Intrinsics:** closure declarations of the form `fn ... = @intrinsic("name")` are
  measured by W1 (`bootstrap/inventory/intrinsics.tsv` and `intrinsic_decls` in
  `closure.tsv`): **874** declarations across **153** distinct names (**851** in `std/`,
  **23** in `compiler/`; all 153 names belong to the 169-variant `IntrinsicId` registry;
  `= @intrinsic` sets `SurfaceItem.intrinsic` with `Sig` item kind and 0 `attrs` entries).
  `bdc0` implements every intrinsic name present in the matrix's implement rows directly
  in Zig codegen (lowering to native instructions, layout queries, or direct native
  runtime helpers — no libc `memcpy` calls under R9); any intrinsic without native
  lowering is a dialect-matrix finding, never an LLVM fallback. `@target_feature`
  attributes have **0** non-test closure uses (`attr_target_feature` = 0 in W1), so
  `@target_feature` is an `exclude` row proven by W1's 0 count in W5's matrix.
- **Derive and comptime expansion (maintainer-confirmed hybrid strategy, 2026-12-26):**
  W1 measured **4,231** `derive` path attributes (**4,095** call-form `@derive(...)` plus
  **136** empty stub attributes on `DerivedImpl` items), **6,699** positional family args
  plus **136** stub targets = **6,835** family references across **33** raw written
  spellings mapping to **24** canonical families in W1's `derive-families.tsv`
  (`canonical_family` column). `Copy` alone is **3,253** family references and is a
  structural ownership marker (sets `DeclOwnership.Copy` in resolve; emits no impl).
  Per maintainer decision 2026-12-26, stage-0 uses the **hybrid native + pre-expand**
  strategy: (a) `Copy` = native ownership flag in `bdc0` (no VM, no generated impl);
  (b) simple structural families (`Eq`, `Hash`, `Ord`, `Show`, `Default`, `BitFlags`) =
  native Zig structural generators in Phase 3 slice 6, checked against `bdc-final`
  expansion dumps from W1a (`bootstrap/oracle/exports/`); (c) complex, `quote`/`std.meta`,
  and multi-output families (`Tokens`, `BirIds`, `Pack`, `Json`, `Canon`, `MapIds`,
  `SoA`, `Reflect`, `MetaCatalog`, etc.) = `pre-expand` into closure source in Phase 3
  slice 6. Consequently `bdc0` needs **no BIR/`std.meta` interpreter** for derive
  expansion. Quote/splice grammar itself is still `implement` in parser (slice 2) and
  `quote` lowers to ordinary runtime meta-value construction in codegen (slice 7) so
  deriver functions in closure source compile into `bdc1` for `bdc1`'s own use. Absent
  comptime constructs are proven absent by W1: no `comptime` keyword/block (0 AST blocks;
  compile-time surfaces are `const` initializers — 7,474 `Const` items — `@derive`/
  `@deriver` — 30 `@deriver` trait headers — and `quote`/`$` splice).
- **Inline asm / native instruction subset (R5):** native encoder in `stage0/` covers the
  closure's used subset enumerated by W1 and fixed in W5's matrix. Instructions outside
  that subset fail compilation with a named unsupported-instruction diagnostic (finding,
  not silent fallback). `black_box` (`BirOp.BlackBox`) is an optimizer barrier that maps
  to register-preserving data movement, not inline asm text.
- **C symbols, C FFI, and the R9 no-libc path (maintainer decision 2026-12-26):**
  `extern service` declarations bind symbols via `SurfaceItem.extern_binding`
  (`SurfaceSymbol` name, `variadic_from`, `ptr_params`). W1 measured **132** `extern service`
  declarations (**102** shareable, **30** nonshareable) and **702** extern operations in
  `ffi-kinds.tsv` (**603** plain, **80** indirect, **19** `c_symbol`, **0** ObjC; **39**
  variadic, **0** `@ptr` param ops; parser folds binding attrs into `SurfaceSymbol`, which
  is why `ffi-kinds.tsv` and not raw `attributes.tsv` proves these counts). R9 static
  no-libc output of `bdc0` (i.e. **`bdc1`**, the executable `bdc0` emits) is now settled by
  maintainer decision 2026-12-26 (**"Rewrite syscall seams in source"**): in Phase 3
  (before/at slice 7, after G2 lifts the W0 freeze) the C extern syscall seams in `std/rt`
  and `std/os` are rewritten in closure source to a dedicated **syscall intrinsic** and a
  **native thread-spawn abstraction** (replacing libc `pthread_create` and variadic C
  `"syscall"` imports as well as libc allocation/file/clock/errno imports), so `bdc1`
  links static with raw syscalls and **no C shim layer and no libc**. W5 `MATRIX.tsv`
  records these syscall-seam rows as `rewrite`. The other extern-binding kinds do not
  import libc symbols: `indirect` (80 ops) calls function pointers passed in `fp` and is
  `implement` native indirect-call codegen; `c_symbol` (19 ops) takes the address of
  Bloody `@c_fn` functions compiled into the program and is `implement` native symbol
  addressing. `@export` (10 sites, all `pkg/diff/ffi.bd`) and `@c_fn` (24 sites, 8
  `signal_safe: true`) are `implement` native C-ABI definitions kept as link roots.
  `extern service` declaration syntax and typechecking itself is still `implement` in
  parser/checker so closure sources parse and check before and during the rewrite.
- **Foreign C source files (`c_sources`) policy (maintainer decision 2026-12-26):**
  maintainer chose **"Ban C sources in core builds"** (`O-W10-6` / `E9-C-POLICY`): core
  `bdc` never invokes a C compiler under any flag. All 7 `c_sources` manifests and C
  header probes move out of default/core package graphs into opt-in external-tool lanes
  only, and C oracle probes stay in explicit non-core compat/oracle test lanes. C-string
  fixture tests in `.Test` batches that shell out to compile C move to opt-in non-core
  external-tool test lanes as well. This resolves the D12-vs-R7 foreign-C tension
  strictly in core: after R3/cutover Clang/libLLVM neither compiles Bloody code or LLVM IR
  nor compiles C sources for core builds. D12's bundled Clang remains part of the pinned
  Zig toolchain archive contents only (unused by `bdc0` codegen/link per D19/R1 and
  confined to opt-in non-core external C tooling). `__clang__` compatibility macros in
  emitted C headers only concern external C consumers in those opt-in lanes.
- **Production native link policy (maintainer-confirmed `O-W10-5`, 2026-12-26):**
  distinct from R9's static no-libc rule for `bdc0`-emitted `bdc1`, the production
  Bloody-written native backend's Linux link default is **L-B dynamic PIE** against OS
  glibc `.so` sysroot libraries (AlmaLinux 8 glibc 2.28 compatibility) emitted by the
  Bloody native linker (no clang/lld, native runtime objects linked directly in, and the
  identical OS glibc on both R4 performance arms), with **L-A static raw-syscall**
  profile developed alongside (slice 10 / freestanding). Stage equality `bdc2 == bdc3`
  (R8) compares two compilers built by that same native backend under one pinned link
  profile and environment recorded in W7's plan.
- **TLS and runtime symbols:** `__bloody_rt_tls` (~140 closure references noted in spike
  report section 9) and `__bloody_*` runtime symbols (`std/rt/mem.bd` root slots, runtime
  entry init like `__bloody_rt_init`, trap/failure runtime entry points) must be handled
  explicitly by slice 7's runtime and linker scope. W5 `SPEC.md` records the stage-0
  runtime/entry subset and `bootstrap/verify/PLAN.md` records its exit checks. Whether
  `__bloody_rt_tls` requires ELF TLS program headers (`PT_TLS`) or lowering to a single
  thread-local static model for single-threaded bootstrap compilation is decided in W5
  slice-7 scope (multi-threaded compiler execution during bootstrap: stage-0 runtime
  must either support TLS correctly for worker threads used by the closure, or W5/W6
  rewrites closure parallelism used during bootstrap compilation to deterministic
  single-threaded execution — measured in W1 effects/service counts).

## 12. Alternatives and consequences summary

- **Consequences of this ADR:**
  - Trusted base for stage-0 shrinks to Zig 0.17.1 alone (`TRUST.md`); seed `v0.0.21`
    remains only until `bdc0` replaces it at slice 8/9, with zero seed oracle in Phase 2/3
    comparisons (Q9).
  - Largest single engineering cost is the Zig-native x86-64 encoder, ELF object writer,
    and static linker for closure-scale ABI, relocations, TLS, and intrinsics (risk noted
    in plan section 10). The spike proves the path end-to-end for hello world; slices 2–8
    gates in W7 prevent untested expansion.
  - Production must land its Bloody-written native backend early enough to exist inside
    `bdc1` before slice 8/9 (R6/R8 consequence). This is tracked in W10's design and
    ledger and given a named owner in the G2 effort ranges.
  - Keeping `bdc` Bloody-written and `bdc0` Zig-written with disjoint feature sets avoids
    two competing production compilers (D7), at the cost of maintaining a deliberately
    small second front/middle-end implementation through Phase 3 and cutover. The W0/W5
    dialect containment rule and W6 reductions bound that drift.
