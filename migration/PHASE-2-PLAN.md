# Phase 2 plan: Zig 0.17.1 bootstrap design, with Phase 1 closeout

Status: proposed; open questions answered 2026-12-25 (section 9); awaiting G2. Written against `main` at `efd1c4b6` (Depot CI merge). This plan
does not change the decisions in [`../ROADMAP.md`](../ROADMAP.md) (D1–D18); it
turns the Phase 2 list into executable work, and it adds the Phase 1 items that
must close before, or alongside, Phase 2 work. Where this plan proposes a value
the roadmap does not fix (a timebox, a location, a target), it is marked
**proposal** and needs maintainer sign-off at G2.

Sources read for this plan:

- `ROADMAP.md`: Phase 0–4, decisions D1–D18, validation gates G0–G5, risks.
- `migration/PHASE-1A-REPORT.md`, `migration/PHASE-1A-FINISH.md`,
  `migration/PHASE-1B-REPORT.md`, `migration/MAPPING.md`, `migration/README.md`.
- The current tree and CI configuration (`.depot/workflows/*.yml`,
  `.github/workflows/*.yml`, `tools/`, `apps/`, `compiler/`, `std/`).
- Fresh counts over the bootstrap closure (section 3).

---

## 1. Where Phase 1 actually stands

The roadmap and the 1b report say "Phase 1 is complete." That is true for the
rename itself. The gates are another matter. Checked against the gate text in
`ROADMAP.md`:

| Gate | Requirement (abridged from ROADMAP) | Evidence on `main` | Status |
|---|---|---|---|
| G0 | Fresh history, archived guidelines, license, decisions recorded | Phase 0 checklist complete; decisions D1–D18 recorded | Met |
| G1a | Zero undocumented stale names in 1a scope; manifests/globs/extension logic updated; full parse/check; clean-store rebuild through the seed bridge; migration report | Mechanical audit clean (`audit 1a`); 1a finish items 1–6 fixed in source (`bbat` is `Bloody`/`bd,b2`; `bdc-loc` replaces `blood-loc`; grammar is `bloody`; the guide heading reads `Bloody`). The 1a report's own "Open validation work" section still lists the full CI sweep against `bdc-final` as not done. | Mostly met; validation record incomplete |
| G1b | Namespace/package/entry/symbols/env/store/tools/URLs renamed; cache/ABI cutoff clean-store rebuild; zero stale hits except approved exceptions; full tests/symbol/gate checks | Renames landed (`bloody.drive.main`, `__bloody_*`, `BDC_*`, `.bdc/`, `bdc-*` tools). `compiler-tests` did not finish on standard runners in three recorded runs; cause unconfirmed. Tool-release staging still runs the seed on `.bd` trees. | **Not met** (two open items) |
| G2 | Architecture, dialect spec, toolchain pin, feature matrix, closure-reduction report, spike report, verification plan | Not started (no `build.zig`, no `stage0/`, no spike, no dialect spec). | Not started |

Three things the reports say that are now out of date:

1. **The macOS lanes are no longer paused.** The 1b report (lines 154–158)
   says `k2-stage2-macos` is disabled with `if: false`. In
   `.depot/workflows/ci.yml` it now runs on `depot-macos-15` and is gated on
   `needs.scope.outputs.compiler == 'true'`. The macOS archive job in
   `compiler-release.yml` needs its own check (C1 below).
2. **The 1a finish items for `bbat`, `blood-loc`, and the guide heading are fixed
   in source.** `PHASE-1A-FINISH.md` describes those suites as failing. The tree
   now has `Bloody` and `.bd` in `apps/bbat/detect.bd`, `apps/bdc-loc/lang.bd`
   (the tool is renamed from `blood-loc`), and `"Bloody Guide"` in
   `compiler/diag/render/human.bd`. Whether the suites pass has not been recorded
   in a report.
3. **`compiler-tests` moved to `depot-ubuntu-24.04-4`** with `BDC_JOBS: "2"`
   and `BDC_THREADS: "2"` (ci.yml line ~754). That is a different runner from the
   one in the 1b report, which was a GitHub-hosted 4-vCPU image. Whether it
   finishes is unknown until a run is read.

The conclusion for planning: **Phase 1 is complete in its rename scope and
incomplete in its validation scope.** Phase 2 should start now, but four Phase 1
items (C1–C4 below) must close before G2 is approved, and two of them (C1, C4)
are on Phase 2's critical path because the test lane is Phase 2's oracle.

---

## 2. Phase 1 closeout items (C-track)

These are Phase 1 work. They are scheduled here because they block G2, and
because Phase 2 touches the same surfaces. Each has a check that proves it is
done. Nothing in this track changes a Phase 1 decision; where a decision is
needed, it is listed in section 9.

### C1. Prove `compiler-tests` runs green on the Depot standard runner

- **Why:** It is the only lane that runs the compiler's own focused suites on
  the compiler the closure produces. Phase 2's verification plan (W7) depends on
  having a working compiler test oracle. A lane that cannot finish is not an
  oracle.
- **Work:**
  - Read the most recent `ci.yml` run on `main` and the `compiler-tests` step
    logs. Record runtime, peak memory, and whether the focused step ends
    normally. Use `depot ci status <run-id>` and `depot ci diagnose --run <run-id>`
    as `AGENTS.md` specifies; do not reproduce it locally.
  - If it passes: record the run ID and timing in `PHASE-1B-REPORT.md` and
    close the "Standard-runner status" section.
  - If it fails: the 1b report's sampler (memory and disk every 20 s) should
    name the limit. Fix by chunking further or lowering `BDC_JOBS`, not by
    raising the timeout.
- **Check:** one green `compiler-tests` run on `main` with the sampler output
  attached to the report.

### C2. Make tool releases build through the bridge

- **Why:** `release-tool.yml` (`.github/release/seed.sh linux-x86_64` at line
  106, `macos-arm64` at line 137) and `tool-windows-release.yml` still give the
  pinned `v0.0.21` seed a `workspace.bd` tree. The 1b report (deferred
  follow-ups) says the next tool release fails at `load`. This is a release
  blocker, and it is also a Phase 1b gate miss.
- **Work:** the 1b report offers two options. Use option 1: stage the trimmed
  tool workspace through `tools/stage-bootstrap-ws.sh`, as
  `bench-receipts.yml` already does. Option 2 (a stage-1 build of the tools)
  needs a macOS stage-1 lane nobody runs, so it is out. The tool scripts also
  read `apps/<app>/package.bd` (`tools/release-tarball-lib.sh`), so the staged
  root must include the tool scripts and that manifest. Cover both
  `.github/release/build.sh` and `tool-windows-release.yml`'s IR emit step.
- **Check:** a PR that touches one tool under `apps/` builds and gates that tool
  on Linux and macOS through `release-tool.yml`, and the Windows emit step runs
  through the bridge.

### C3. Record the 1a finish suites on current `main`

- **Why:** `PHASE-1A-FINISH.md` section 7 lists the suites that were failing
  before the finish work. The 1a report never records them passing. The 1b
  report's validation is `kaizen-check`, `check`, and the release/install tests.
  The name-sensitive suites are not in that list.
- **Work:** run the list on the `bdc-final` artifact that
  `build-bdc-final.yml` publishes from `main` (not on a local build):
  - `apps/bbat/bbat_cli_render_tests.bd`
  - `apps/bdc-loc/loc_tests.bd` (renamed from `apps/blood-loc/loc_tests.bd`)
  - `compiler/syntax/editor_drift_tests.bd`, plus the grammar-name drift check
    from `PHASE-1A-FINISH.md` section 2
  - `compiler/drive/cli_tests.bd` and a `bdc guide list --json` check
  - `apps/bgrep` type tests (the `bloody` type rename, item 1c)
  - `bench/scheduler-eval` version parse test, if present
  - bterm/app help tests touched by the display sweep
- **Check:** a new section in `PHASE-1A-REPORT.md` with the CI run IDs and
  results for each suite.

### C4. Gate `audit 1a` and `audit 1b` in CI

- **Why:** `bloody-migrate.zig audit 1a` and `audit 1b` are clean today, but
  nothing in CI runs them (`git grep` finds no reference outside `migration/`).
  Phase 2 will edit the compiler closure heavily. Without a gate, a Phase 2
  change can reintroduce `blood` names with nothing to catch it.
- **Work:** add a fast job to `.depot/workflows/ci.yml` (or a new path-scoped
  workflow) that runs `zig run migration/bloody-migrate.zig -- audit 1a` and
  `audit 1b` on every PR. The tool is a Zig micro-tool, which matches D12.
  Remove the gate when Phase 4 removes `migration/`.
- **Check:** the job is present and green on a PR, and a deliberate
  `blood` token in a non-exception file makes it fail.

### C5. Decide the remaining internal residue

The 1b report defers several surfaces to 1b or Phase 4. They are not all
owned by a phase yet. Current counts from the tree (not from a report):

- **Variants named in `PHASE-1A-REPORT.md` "Deferred old-name surfaces":** `Lang.Blood`,
  `CFamKind.Blood`, `SretAccess.Blood`, `ServiceCost.Blood`, `NativeEntry.Blood`,
  and `DepSource.Blood`. A search for those six names finds 55 lines in `.bd`
  files, not 8. The 8 figure came from an unstated method; the count must be
  retaken with a stated method before the rename. Decision (Q5): rename to
  `Bloody`. D1 already requires a full internal rename, so this closes a D1 item.
  **Before renaming**, check whether variant names feed `layout_hash`
  (`compiler/bir/layout_hash.bd`), `digest` (`compiler/bir/digest.bd`), or cache
  keys. If they do, the rename changes the 1b cache/ABI cutoff, and the rename
  PR must re-run the 1b clean-store rebuild and say so in the report.
- **LSP identity strings** in `compiler/lsp/server.bd` (3 hits): `server_name`,
  `languageId`, diagnostic source, and hover fence info. These are 1b items in
  the deferred list. Rename or record.
- **Runtime diagnostic prefixes** (`blood failure:` and friends). A grep of
  `*.bd` finds none now. Confirm across all file types and, if they are gone,
  note it in the 1b report.

**Decision needed (section 9, Q5):** rename now (recommended for internal enum
variants, because Phase 2's stage-0 dialect spec will otherwise encode the old
spelling) or record as exceptions.

### C6. Classify the remaining `blood` tokens in tracked files

A search for `\bblood\b` outside `migration/`, `bench/receipts/`, and the
approved exception files finds 39 files. Recount on 2026-12-25: `git grep -w blood`
(case-sensitive, same exclusions) finds 26 files; case-insensitive finds 42. The 39
figure does not reproduce from either method. C6 must state its method, and the
file list is re-derived from that method before classification. Most are expected: the seed bridge, the
seed-window release scripts, `.depot` workflows that reference the pinned seed,
and `tools/bsqlite-trust`/`tools/ctgrind` README text. Some are not
self-evidently expected and need a decision rather than a blind rename:

- `compiler/drive_core/workspace/manifest.bd`, `manifest_tests.bd`, and
  `pkg_mount_tests.bd`: probably the legacy `package.blood` fail-closed guard.
  If so, record it as an approved exception (the 1b report already lists
  "Legacy `.blood` forbidden segments").
- `compiler/drive/cache/roots.bd` and `cache_tests.bd`: the legacy `.blood`
  store guards. Same treatment.
- `std/mime_tests.bd`, `apps/bdev/release_check_parity_tests.bd`,
  `pkg/ui/mac_smoke_tests.bd`: test expectations that may still assert old
  display text. Fix them.
- `examples/easyracer/build.sh`, `examples/llm-gateway/build.sh`,
  `bench/concurrency-arena/README.md`, `bench/wasm/README.md`,
  `bench/wasm/bloody/package.bd`: default-compiler and example text. The 1a
  finish document (section 4) listed these as fixes. Fix them or record.
- `tools/verify/windows-abi/*`, `tools/bsqlite-trust/*`, `pkg/bsqlite/oracle/acid.sh`:
  script defaults. Fix to `bdc` unless the script runs the seed.

**Check:** every one of the 39 files is either fixed or listed in
`PHASE-1B-REPORT.md` (or a new `PHASE-1-RESIDUE.md`) with its owning phase.
After C4, `audit` enforces the list.

### C7. Bring the reports and the roadmap in line with the tree

- `ROADMAP.md` line 3: change "Phase 1 is complete; Phase 2 is next" to
  "Phase 1 rename is complete; Phase 1 validation closes with C1–C6; Phase 2 is
  in progress." Do this when C1–C3 are green, not before.
- `PHASE-1B-REPORT.md`: replace the "Standard-runner status" and "macOS lanes
  paused" sections with the current state (section 1 of this plan lists what
  changed).
- `PHASE-1A-REPORT.md`: close "Open validation work" with the C3 results.

### C8. Demonstrate deterministic rebuild of `bdc-final`

- **Why:** W7 requires byte-identical stage builds under the 1b environment
  (`SOURCE_DATE_EPOCH=0`, `BDC_OBJ_CACHE=0`, `BDC_CPU=x86-64`, `BDC_LTO=off`).
  Nothing in the tree shows that two builds of one commit are byte-identical
  today. Stage equality cannot be meaningful until this holds.
- **Work:** in CI, build `bdc-final` twice from the same `main` commit under the
  pinned environment and compare the artifacts. Record the artifacts that differ
  and why.
- **Check:** one CI run with both builds and the comparison result. If artifacts
  differ, list each one and its cause in `PHASE-1B-REPORT.md`; that list becomes
  the W7 named-fallback list.

### C-track exit

All of C1–C7 closed, and `PHASE-1B-REPORT.md` has a final "Phase 1 validation
closed" section that cites run IDs. This is a precondition for G2 approval and
for merging any Phase 2 change that edits the bootstrap closure (W6).

---

## 3. Phase 2 inputs, measured

These numbers were taken from `git ls-files` on `main` for this plan. They are
rough. The file set is `compiler/`, `std/`, `pkg/core`, `pkg/binfmt`,
`pkg/diff`, and `pkg/verify`, minus `*_tests.bd` and `*_test.bd`. The grep counts
are line matches, so they include comments and string literals. They are not
AST counts.

| Measure | This plan (line grep, closure) | `ROADMAP.md` (Baseline) | Note |
|---|---|---|---|
| Non-test `.bd` files | 1,529 | ~1,527 | Two-file difference; reconcile in the inventory |
| Lines | 935,327 | ~935,000 | Consistent |
| `@derive` | 4,692 lines | 3,645 uses (compiler) | Different scope and method; reconcile |
| `comptime` | 680 lines | 766 sites | Reconcile |
| `@intrinsic` | 952 lines | 88 | Large gap; grep likely counts doc comments or declarations; the AST inventory decides |
| `@llvm` | 524 lines | 675 | Reconcile |
| `asm` | 159 lines | 331 | Reconcile |
| `extern service` | 252 lines | 134 | Reconcile |
| `needs` | 6,290 lines | 4,247 | Includes prose; reconcile |
| `provide` | 2,301 lines | 3,468 | Reconcile |
| `match` | 17,588 lines | 15,471 | Reconcile |

**Conclusion.** The roadmap's counts cannot be reproduced by a line grep over
the same file set, and some of the gaps are large. That is the reason D13 asks
for an inventory. Phase 2 must replace these figures with a parser-based count
(W1). Until W1 lands, no closure-reduction target (W6) and no feature-matrix
decision (W5) should cite a number from this table as if it were measured by a
parser.

Other bootstrap-scope facts that matter for Phase 2:

- `tools/bootstrap-members.txt` (9 lines) and the ratchet files
  (`tools/symbol-ratchet.tsv` 88 lines, `tools/folder-shape-ratchet.tsv` 22,
  `tools/std-silent-clone-ratchet.tsv` 46, `tools/docs-budget.tsv` 18,
  `tools/dual-accept-ratchet.tsv` 16) track the closure. Any change to the file
  set or to symbols or directory shape changes them. W6 will touch all of them.
- `compiler/bir/digest.bd`, `compiler/bir/layout_hash.bd`, and
  `compiler/ir/hash.bd` already exist. Those are oracle surfaces for W7: a Zig
  stage-0 type-layout result can be compared to the seed-built compiler's
  `layout_hash` output without a new oracle.
- The compiler already has a deterministic build recipe in the 1b report:
  `SOURCE_DATE_EPOCH=0`, `BDC_OBJ_CACHE=0`, `BDC_CPU=x86-64`, `BDC_LTO=off`.
  W7 uses the same pinned environment for stage equality.

---

## 4. Phase 2 objectives and the path through them

Phase 2 is a design phase with one executable product: a spike. It ends when
G2 is approved. It does not write the stage-0 compiler (that is Phase 3).

Its deliverables, from the roadmap, are:

1. Approved architecture decision record (ADR).
2. Bootstrap dialect spec.
3. Zig build skeleton with a pinned, checksummed toolchain and a stored-binary
   plan.
4. Feature matrix.
5. Closure-reduction report.
6. End-to-end spike report.
7. Verification plan with per-slice exit criteria.

Each deliverable maps to a work package below. The order is set by dependency,
not by the roadmap's numbering.

```
C1–C7 (Phase 1 closeout)            W0 (preconditions)
        │                                  │
        ├──────────────┐                   │
        ▼              ▼                   ▼
W1 inventory ──► W5 dialect + feature matrix ──► W6 closure reduction report
        │                 │                             │
        │                 ▼                             │
        │            W3 spike ──► W4 ADR (backend) ◄────┘
        │                 │
        │                 ▼
        └──────────► W7 verification plan (per-slice criteria)
                          │
W2 toolchain pin ─────────┤
W8 stored binary + CI ────┤
                          ▼
                  W9 G2 package and approval
```

Critical path: **C1 and C4 → W1 → W5 → W6 → W7 → W9**. The spike (W3) runs in
parallel with W1 and W5 and feeds the ADR (W4).

---

## 5. Work packages

Each package lists its inputs, the work, its outputs, and its acceptance
criteria. Acceptance criteria are checkable, as D18 requires.

### W0. Preconditions

- **Inputs:** section 2 (C-track).
- **Work:**
  - Freeze rule. From the start of W1 until G2 approval, the bootstrap closure
    (`compiler/`, `std/`, `pkg/core`, `pkg/binfmt`, `pkg/diff`, `pkg/verify`) takes
    no mass renames, no formatting sweeps, and no reorganisation. Behaviour-
    preserving fixes are allowed. C5 and C6 close before W1 starts (Q10), so the
    freeze never has to exempt a rename. Reason: W1 measures the tree, and W6
    changes it. Moving files during measurement makes the numbers unreproducible.
  - Set up a Phase 2 tracking section in `ROADMAP.md` under "Phase 2" with the
    W-numbers, so G2 can be checked against this plan.
- **Outputs:** the freeze rule written in `migration/PHASE-2-PLAN.md` (this file)
  and linked from `ROADMAP.md`.
- **Acceptance:** the freeze rule is linked from `ROADMAP.md`'s Phase 2 section.

### W1. Parser-based closure inventory

- **Why:** D13 requires measured feature weight. Section 3 shows that line
  greps are not enough.
- **Language:** the inventory is a first-party tool, so D12 requires Bloody
  first. Write it in Bloody, using the compiler's own syntax module
  (`compiler/syntax/`), and build it with `bdc-final` in CI. Do not write it in
  Python, shell, or TypeScript. If a required parser entry point is not
  exported, record that as the first finding and expose it in the Bloody source
  before writing the tool; do not work around it with grep.
- **Location (proposal):** `tools/closure-inventory/` with its own
  `package.bd`.
- **Work:**
  - Parse every file in the closure with the existing parser. Count, per file:
    items, `@derive` attribute uses and the derive families used, `comptime`
    blocks and const-eval call sites, `@intrinsic` declarations and uses, `@llvm`
    uses, inline `asm` blocks, `extern service` declarations, `needs` and
    `provide` clauses, layers, closures, `match` expressions, failure types, and
    `unsafe` or C-FFI sites.
  - Record which of those constructs the Zig stage-0 must handle (the feature
    matrix, W5).
  - Output a TSV keyed by file path and one summary, under
    `bootstrap/inventory/`. Commit the baseline snapshot. A CI job regenerates
    it and diffs it, so drift is visible.
  - Reconcile the file-count and construct-count differences in section 3, and
    write the reasons down.
- **Outputs:** `tools/closure-inventory/*`, `bootstrap/inventory/closure.tsv`,
  `bootstrap/inventory/summary.md`, and a reconciliation table.
- **Acceptance:**
  - The inventory parses 100% of the closure files (1,529 at the time of this
    plan, or the reconciled count), with zero parse errors. Any parse error is a
    finding, not a skip.
  - Every row in `summary.md` is produced by the tool and can be regenerated in
    CI from `main`.
  - The reconciliation table explains every difference from section 3 by a
    specific cause.

### W1a. Oracle exports (Q11)

- **Why:** The W7 per-slice oracles (manifest, per-file AST, module graph,
  expansion dump, and `layout_hash` per nominal type) are not in the tree. The
  search of `compiler/drive` and `compiler/bir` found no export or dump tooling.
  Phase 2 must build them, or slices 1–6 have no oracle.
- **Location (proposal):** `tools/oracle-export/` with its own `package.bd`,
  built by `bdc-final` in CI. Shares the parser walk with W1.
- **Work:**
  - Manifest export: `package.bd` and `workspace.bd` in the closure, as members
    and batches.
  - Per-file AST export: items, spans, and item counts, one row per file.
  - Module-graph export: import edges per file.
  - Expansion dump: the expanded output of each `@derive` site.
  - `layout_hash` per nominal type, using `compiler/bir/layout_hash.bd`.
  - Each export is deterministic (C8 must hold first).
- **Outputs:** `tools/oracle-export/*`, the exports under
  `bootstrap/oracle/exports/`, and a CI job that regenerates and diffs them.
- **Owner:** unassigned. G2 needs a named owner for this package.
- **Acceptance:** every oracle named in the W7 table exists as a CI-generated
  export, and each export is reproducible from `main`.

### W2. Toolchain pin and trusted base (D15)

- **Work:**
  - Add `build.zig` and `build.zig.zon` at the repository root with
    `minimum_zig_version = "0.17.1"` (or the field the 0.17 release uses; check
    the Zig release notes at pin time, do not assume).
  - Add `bootstrap/zig-toolchain.json` (or a TSV, matching `seed.json`'s shape)
    with the Zig 0.17.1 archive URL and SHA-256 for each host: `x86_64-linux`
    first. Add `aarch64-macos`, `x86_64-windows` as entries marked "not yet
    gated" (D8 says later).
  - Document the trusted base in `bootstrap/TRUST.md`. Stage-0's trusted base is
    Zig 0.17.1 alone (D19): no Clang, no LLD, no C compiler, and no libc in the
    stage-0 path (R9: static executable, raw syscalls). D15 lists
    bundled Clang and lld as part of the trusted base for the migration tooling
    and the seed path; stage-0 narrows that. Record the `BDC_CC` override as a
    knob that the production compiler (`bdc1`) uses, not stage-0.
  - Write the Zig upgrade checklist: new checksums, re-run W1 inventory, re-run
    stage-0 unit tests, re-run stage equality (W7), and review the ADR's backend
    assumptions.
- **Outputs:** `build.zig`, `build.zig.zon`, `bootstrap/zig-toolchain.json`,
  `bootstrap/TRUST.md`, `bootstrap/UPGRADE.md`.
- **Acceptance:**
  - A CI job downloads the pinned Zig, verifies the SHA-256, and runs
    `zig version`, which prints 0.17.1.
  - A mismatched checksum fails the job.
  - Local check: `zig build --help` only. Do not build locally (AGENTS.md).

### W3. End-to-end spike (D14)

This is the only executable Phase 2 product. It is timeboxed.

- **Timebox (Q7, answered):** scope-based, not calendar-based. Checkpoint 1: the
  source file parses, resolves, and type-checks to a typed form. Checkpoint 2: an
  object file is emitted and linked. Checkpoint 3: the executable prints the
  expected line. If checkpoint 2 is not reached, stop and write up what blocks
  it. An overrun is a finding, and it is reported at G2 rather than absorbed.
- **Scope:**
  - Input: a single Bloody file with `fn main`, one `println`-equivalent through
    the C standard output path, and integer arithmetic. Use the smallest syntax
    the parser already accepts. The file goes in `bootstrap/spike/hello/`.
  - Pipeline: source → parse → resolve (names only) → minimal type check →
    lower to the chosen intermediate form → codegen → link → run. Each stage is
    a Zig function with a test.
  - Output: a hello-world executable that prints the expected line and exits 0,
    built by a Zig program with the pinned toolchain.
- **Backend (decided, D19): a Zig-native x86-64 emitter and a Zig-native linker.**
  No LLVM, no LLD, and no C compiler in the stage-0 path. The spike proves hello
  world through this path: source → typed form → x86-64 machine code → ELF object
  → ELF link → run. The output is a static executable with no libc; the runtime
  makes raw syscalls (R9), and the report lists the syscall set the spike needs.
  Inline asm uses a native encoder for the instruction subset the closure uses
  (R5). The emit-C and emit-LLVM options are rejected for stage-0.
  The report must record the encoder's coverage, the ELF writer's coverage, and
  every point where the spike had to deviate from the closure's lowering model in
  `compiler/llvm/` (used as a reference only).
- **Findings to record (required, even if the spike fails):**
  - Which backend was used, and why.
  - How the closure's entry and runtime (`std/rt/`, `std/rt/sys.bd`, the entry
    point) would link. The spike may stub the runtime, but the report must say
    what the real runtime needs.
  - Time spent per stage, and what it implies for the Phase 3 estimate.
  - Every parser or checker surface the spike had to bypass or special-case.
    Those are candidates for the dialect spec (W5).
- **Outputs:** `bootstrap/spike/` (source, Zig prototype, README),
  `migration/PHASE-2-SPIKE.md` (report).
- **Acceptance:**
  - CI builds the spike and runs the executable on `x86_64-linux`, comparing
    stdout to the expected line.
  - The report lists the findings above with no empty sections.

### W4. Architecture decision record and backend choice (D7, D12)

- **Backend (Q4, superseded by R1, decided 2026-12-25).** Stage-0 uses a
  Zig-native x86-64 emitter and linker (D19). See W3 and section 9. The W4 ADR
  records this decision and the R1 trade-offs, and it names the production
  compiler's Zig-only goal (D20) as a separate decision.
- **Work:**
  - Write `migration/ADR-0001-stage0.md` (or `docs/adr/`, see Q1). It records:
    - Option A (stage-0 compiler `bdc0`, D7) as the chosen architecture, and why
      option B (a full Zig rewrite) is not committed now.
    - The backend choice from W3, with the evidence.
    - The stage naming (`bdc0`, `bdc1`, `bdc2`, `bdc-b`; `bdc` and `bdc-dev` for
      complete compilers, D4).
    - The language policy (D12) applied to stage-0 code: Zig is the implementation
      language, and no other outside language is used.
    - The stored-binary policy (D16) as a link to W8.
    - The "two full compilers" ownership rule: `bdc` (Bloody's own compiler) stays
      the production compiler; `bdc0` only builds `bdc1`/`bdc2` and is not a
      second production compiler.
  - Get approval through G2 (W9).
- **Acceptance:** the ADR lists the backend trade-off with the spike's measured
  numbers, has a named approver, and states the decision in one sentence.

### W5. Bootstrap dialect spec and feature matrix (D8, D9)

- **Inputs:** W1 inventory (the constructs and their counts) and the W3 spike
  findings (where the parser and checker were bypassed).
- **Work:**
  - Write `bootstrap/dialect/SPEC.md`. For each feature listed in ROADMAP Phase 2
    item 3 (packages and batches, modules, generics/traits/impls, derive
    expansion, comptime, ownership and regions, effects, `needs`, `provide`,
    layers, `extern service`, failures, closures, C FFI, intrinsics, inline asm,
    runtime and entry support), record:
    - whether the closure uses it (from W1),
    - the decision (implement in Zig, pre-expand in source, rewrite the source to
      avoid it, or exclude and prove absence),
    - the owner and the Phase 3 slice that implements it (section 7).
  - Write the feature matrix as `bootstrap/dialect/MATRIX.tsv`, one row per
    feature, machine-checkable. A CI check fails when a closure construct from
    W1 has no matrix row, or when a row is marked "exclude" and W1 still finds
    the construct.
  - Write the rule that keeps compiler and std source inside the dialect (roadmap
    step 3, last bullet): a change that uses a construct outside the matrix must
    update the spec and the stage-0 source together (D16).
- **Outputs:** `bootstrap/dialect/SPEC.md`, `bootstrap/dialect/MATRIX.tsv`, and a
  CI check.
- **Acceptance:**
  - Every construct W1 finds in the closure has a matrix row.
  - The exclude rows are provably absent (the CI check shows zero hits).

### W6. Closure reduction report (D13)

- **Why:** The roadmap asks for expected savings before implementation. This
  package produces the estimate and a pilot. It does not do the bulk rewrite;
  that belongs in Phase 3 slices.
- **Work:**
  - From the W1 inventory, rank the feature families by weight: derive families,
    `comptime` sites, `needs`/`provide`/layers, `@intrinsic`/`@llvm`, `asm`,
    `extern service`.
  - For each candidate reduction, estimate the savings in the stage-0 work
    (constructs to implement, lines of Zig, Phase 3 slice affected) and the cost
    (source rewrite size, ratchets affected, risk of semantic change). Record the
    estimate and the method used to make it.
  - Propose targets. The roadmap says "measured targets," so every target is a
    count of constructs removed from the closure, not a percentage guess (Q6).
  - Pilot one reduction end to end. Pick the derive family or construct with the
    best savings-to-risk ratio from the ranking. Implement the rewrite in the
    closure on a pilot branch, and open an unmerged pilot PR, then prove it:
    - Build the closure with the pinned seed or `bdc-final` before and after the
      rewrite, in CI.
    - Compare the output: `bdc-final`'s build of the closure before the rewrite
      and after it must be byte-identical for the bit-stable artifacts, or the
      difference must be explained and approved. Use the 1b deterministic
      environment from section 3.
    - Run the affected test suites (`compiler-tests` in CI).
    - Update the ratchet files and `bootstrap-members.txt` in the same PR, with a
      written reason for each change.
    - The W0 freeze stays in force while the pilot runs: the pilot PR is proven on
      its branch and cited by its CI run IDs at G2, and it merges into `main` only
      after G2 approves and lifts the freeze (maintainer decision 2026-12-26,
      resolving the section 6 step 5 versus section 8 item 7 conflict).
- **Outputs:** `migration/PHASE-2-CLOSURE-REDUCTION.md` (report), one pilot PR,
  updated ratchets.
- **Acceptance:**
  - The report's expected savings come from the W1 inventory, with the method
    stated.
  - The pilot's before/after build comparison is green, with CI run IDs cited.
  - No ratchet changed without a written reason.

### W7. Verification plan with per-slice exit criteria (D18)

This is the contract that G3 uses. It is written now, while the Phase 3 slices
are still unbuilt, so that nobody can move the goalposts later.

- **Stage equality (R8):**
  - Fixed point: `bdc2` and `bdc3` are compared byte-for-byte. `bdc2` is built by
    `bdc1` and `bdc3` by `bdc2`, both with the Bloody-written native backend (R6,
    R7). `bdc1` is built by `bdc0` and is a bootstrap-only stage; it is not part of
    the stage-equality comparison (R8).
  - Definition: `bdc2` and `bdc3` are compared byte-for-byte, under the pinned
    environment from section 3 (`SOURCE_DATE_EPOCH=0`, `BDC_OBJ_CACHE=0`,
    `BDC_CPU=x86-64`, `BDC_LTO=off`), with comptime mode pinned and the
    `BDC_BACKEND` selector pinned to the same value for both `bdc2` and `bdc3`
    (`O-W10-8` ruling below; `llvm` vs `native` pinned explicitly per comparison
    arm). W7 `bootstrap/verify/PLAN.md` records the exact link profile and sysroot
    pin for the native backend. If byte equality is impossible for a named
    artifact and proven so in CI (C8 shows `bdc-final` has an empty fallback list),
    the artifact and reason are named in `bootstrap/oracle/DIFFS.md` and a semantic
    comparison (identical output of the fixed smoke set and identical `layout_hash`
    and `digest` values, `compiler/bir/digest.bd`) is used instead. Never relax a
    threshold without a named `DIFFS.md` row.
  - The equality gate runs on every stage-0 change and on the dialect spec.
- **Oracle policy:**
  - Primary oracle: `bdc-final` built from the same commit in CI (no seed needed).
  - Secondary oracle: none in Phase 2 or Phase 3. The pinned `v0.0.21` seed is not
    used as an oracle (Q9: remove the seed as quickly as possible). Phase 3 slices
    compare against `bdc-final` from the same commit. The bounded seed differential
    oracle lane named in D17 and ROADMAP Phase 2 item 6 applies only in the
    **one-release window after cutover** (Phase 4, D17/O1), never in Phase 2 or in
    Phase 3 slices 1–10; after that one release the seed is removed.
  - Known intentional differences are listed in `bootstrap/oracle/DIFFS.md`, one
    row each, with the reason.
- **Per-slice exit criteria (the table G3 uses):**

  | Slice (ROADMAP Phase 3) | Exit criterion (checkable) | Oracle |
  |---|---|---|
  | 1 Skeleton and loader | `bdc0 --help` runs; every `package.bd` and `workspace.bd` in the closure parses to the same member and batch set as `bdc-final`'s manifest export | `bdc-final` manifest export |
  | 2 Lexer and parser | 100% of closure files parse with zero diagnostics; spans and item counts match `bdc-final` per file | `bdc-final` AST export, per file |
  | 3 Name resolution and module graph | Zero resolution errors on the closure; import edges match `bdc-final`'s module graph per file | `bdc-final` graph export |
  | 4 Type and layout checking | Layout hashes match `compiler/bir/layout_hash.bd` output for every nominal type in the closure | `bdc-final` `layout_hash` |
  | 5 Ownership and effects | Zero ownership or effect diagnostics on the closure; the set of accepted programs in the W3/W5 smoke set matches `bdc-final` | `bdc-final` check on the same set |
  | 6 Derives and comptime | Per W5 matrix and maintainer hybrid ruling: `implement` native families match `bdc-final` expansion per site (`Copy` matches ownership parity with 0 impl emitted); `pre-expand` families have 0 remaining `@derive` sites in closure source at slice 6 gate (W1 parser check) and `layout_hash`/digest parity with `bdc-final` | `bdc-final` expansion dump (W1a); W1 inventory parser |
  | 7 Lowering, codegen, runtime, link | Hello-world (W3) passes; then the smoke-program set passes with output equal to `bdc-final`'s output | `bdc-final` run output |
  | 8 Compile the closure | `bdc0` produces `bdc1`; the diagnostic backlog is zero | `bdc-final` closure build |
  | 9 Self-host proof | `bdc0` builds `bdc1`; `bdc1` builds `bdc2` and `bdc2` builds `bdc3` with the Bloody-written native backend; `bdc2` and `bdc3` byte-equal under the pinned environment (or named `DIFFS.md` fallback for artifacts proven non-byte-identical); `compiler-tests` passes on the self-host output (stage `bdc2` per R8) | stage equality (above); `compiler-tests` |
  | 10 Targets and hardening | Each added target has a green CI lane and a stage-equality result | per target |

  The exit numbers in the "per file" rows are 100% by default. A slice that
  exits with fewer than 100% needs a named exception row in `DIFFS.md`, not a
  relaxed threshold.

- **Test strategy:**
  - Zig unit tests for each stage (CI).
  - Closure parse and check coverage, reported per slice (the W1 tool is reused).
  - The `compiler-tests` suites run on the self-host compiler output at slice 9 (`bdc2` per R8; exact invocation and C-source-fixture non-core test scope per maintainer ruling in W7 `PLAN.md`).
- **Outputs:** `bootstrap/verify/PLAN.md`, `bootstrap/oracle/DIFFS.md`, and the
  CI jobs that implement the gates.
- **Acceptance:** G2 reviewers can name the oracle and the threshold for every
  Phase 3 slice without asking.

### W8. Stored `bdc0` binary, provenance, and rebuild verification (D16)

- **Work:**
  - Define where the built `bdc0` binary is stored (Q2) and the naming
    (`bootstrap/bin/bdc0-x86_64-linux`).
  - Provenance file (`bootstrap/bin/bdc0-x86_64-linux.provenance.json`): the
    source commit, the Zig version and checksum (W2), the build command, the
    binary SHA-256, and the CI run ID that produced it.
  - Rebuild verification: a CI job rebuilds `bdc0` from the stored source at the
    commit in the provenance file and compares the SHA-256. A mismatch fails the
    job. This is the "stored binary matches the source build" check from ROADMAP
    Phase 3 step 9.
  - Size and history policy: each stored binary is a git blob. Record the size
    budget and the rule (commit the binary only when stage-0 source changes, not
    on every CI run). Decide whether to use Git LFS (Q3).
- **Outputs:** the binary, its provenance file, the rebuild job, and the policy
  text in `bootstrap/TRUST.md`.
- **Acceptance:** the rebuild job matches the stored binary's SHA-256 on `main`.

### W9. CI lanes, repository rules, and the G2 package

- **CI lanes (new workflow, proposal):** `.depot/workflows/stage0.yml`, path-scoped
  to `build.zig*`, `bootstrap/**`, `stage0/**`, and the inventory tool. Jobs:
  - `zig-toolchain` (W2 checksum check),
  - `stage0-test` (Zig unit tests),
  - `closure-inventory` (W1 regen and diff),
  - `dialect-matrix` (W5 check),
  - `spike` (W3),
  - `stored-binary` (W8 rebuild check, on `main` and on stage-0 changes only).
  - `audit-1a` and `audit-1b` from C4 are in `ci.yml`. Phase 2 does not duplicate
    them.
- **Repository rules to update:**
  - `AGENTS.md` currently allows only `zig run migration/...` and `zig test
    migration/...` locally. Phase 2 adds `build.zig`, so the rule needs a precise
    update. Proposal: local `zig build --help` and `zig fmt --check` are allowed;
    `zig build` of `bdc0` and any test run are CI-only, because they are compiler
    builds. Update the file in the same PR that adds `build.zig` (the repo's rule
    that a stale AGENTS.md is worse than none).
  - `.github/release/seed.sh` and the seed-window release jobs stay as they are
    until Phase 4.
- **G2 package** (`migration/PHASE-2-REPORT.md`): links to the ADR, the spike
  report, the dialect spec and matrix, the closure reduction report, the
  inventory summary, the verification plan, the toolchain pin, the stored-binary
  plan, and the C-track closure. Each item states its status (done, deferred, or
  rejected) and its owner.
- **Acceptance:** all lanes above are green on `main` (where they run there), and
  the G2 package is complete and approved (section 8).

---

### W10. Production backend design and the LLVM/LLD ledger (D20)

- **Why:** D20 sets the goal that the production compiler moves to the Zig
  backend exclusively. LLVM and LLD stay only where required, until the bar in
  R3 is met. Nothing in the tree yet records where LLVM and LLD are used, or
  what would remove each use.
- **Scope:** design and tracking only. Implementation of the production Zig
  backend is not Phase 2 work.
- **Work:**
  - Design the production Zig backend for `bdc1` and `bdc`. It reuses the
    stage-0 emitter and linker (D19) where possible, and it is written in Bloody
    unless a Zig implementation is justified under D12. The design states which
    decision applies.
  - Build the ledger `bootstrap/backend/LEDGER.tsv`. Each row is one LLVM or LLD
    use: the file, the construct, the owning slice, and the exit condition. Seed
    it from `compiler/comptime/emit_lib_cache/clang.bd` (the clang and `ld.lld`
    lookup) and from every `compiler/llvm/` use, found by W1.
  - CI check: the ledger matches the tree. A new LLVM or LLD use with no row
    fails the job, and a row whose use is gone fails the job.
  - Performance harness for R4: compare the Zig backend against LLVM on the
    everyday benchmarks (R10, the set the `everyday-bench` job runs), under the W7
    pinned environment. The harness is defined here and
    runs in CI once the Zig backend exists.
- **Outputs:** the backend design (`bootstrap/backend/DESIGN.md`), the ledger,
  the CI check, and the performance-harness definition.
- **Owner:** iResolved (O2).
- **Acceptance:** the ledger is complete for the tree at the W10 commit, the CI
  check passes, and the design names an owner for each exit condition in R3.

---

## 6. Sequencing and parallelism

Rough order. Dates are not set here; the owner sets them.

1. **Immediately:** C1 (read the latest `compiler-tests` result), C4 (add the
   audit job), C8 (deterministic rebuild check), W0 (freeze rule), and the
   tool-release decision for C2.
2. **Before W1 starts:** C5 and C6 (residue) close, because they touch
   `compiler/` and `std/`, which the freeze covers from W1 onward (Q10).
3. **In parallel, once C1, C4, and C8 are green and C5/C6 are closed:**
   - W1 (inventory) and W2 (toolchain pin) start. W1a (oracle exports) starts
     after W1's parser walk exists.
   - W3 (spike) starts after W2, because the spike needs the pinned toolchain.
   - C2 (tool release through the bridge) and C3 (1a suite record) run alongside,
     because they touch different surfaces.
3. **After W1:** W5 (dialect and matrix).
4. **After W3 and W5:** W4 (ADR and backend choice).
5. **After W1 and W5:** W6 (closure reduction report and pilot). The pilot runs and
   proves its before/after comparison on an unmerged branch PR during Phase 2
   (maintainer decision 2026-12-26). The pilot merges into `main` only after G2
   lifts the freeze; C1 must be green for the pilot's test-lane comparison.
6. **After W4, W5, W6:** W7 (verification plan), because the per-slice criteria
   depend on which constructs are implemented in Zig and which are pre-expanded.
7. **Last:** W8 (stored binary) and W9 (G2 package and approval).

What can run in parallel is set by the freeze rule: W1, W2, W3, and C2/C3 do not
change the closure, so they can run at the same time. Anything that changes the
closure (C5, C6 fixes that touch `compiler/`/`std/`, and the W6 pilot) has to be
serialized with the others.

---

## 7. Phase 3 slice map (what Phase 2 must make ready)

Phase 2 does not implement these, but it must make each one unambiguous enough
that Phase 3 can start on day one. Each row names the Phase 2 artifact that
defines its scope.

| Phase 3 slice | Depends on Phase 2 artifact | Ready when |
|---|---|---|
| 1 Skeleton and loader | W2 build skeleton; W5 matrix (manifest rows) | `zig build` produces a `bdc0` stub; manifest oracle exists |
| 2 Lexer and parser | W1 inventory (the parse set); W7 slice-2 criterion | the 1,529-file parse set is fixed and its AST oracle is exported |
| 3 Name resolution and module graph | W5 (imports, visibility, realms); W7 | the graph oracle is exported |
| 4 Type and layout | W5 (generics, traits, layouts); W7 `layout_hash` oracle | layout oracle exists for every closure nominal type |
| 5 Ownership and effects | W5 (ownership, regions, effects, `needs`/`provide`); W7 | the constructs in scope are fixed; the smoke set is written |
| 6 Derives and comptime | W6 (pre-expansion decisions); W5 (derive families) | the derive families to implement are fixed; the expansion oracle exists |
| 7 Lowering, codegen, link | W4 (D19 Zig-native backend and linker); W3 (hello world); W10 (ledger) | the backend is chosen; the spike's findings and encoder coverage are the starting point; LLVM/LLD uses are ledgered |
| 8 Compile the closure | W1 (the backlog is the diagnostic list); W6 | the closure file list and ratchets are final for this phase |
| 9 Self-host proof | W7 stage equality; W8 stored binary | the equality definition and environment are fixed |
| 10 Targets | W5 (per-target notes); W2 (per-target checksums) | the target list and checksums are written |

---

## 8. Gate G2 approval criteria

G2 is approved when all of the following hold. The G2 reviewer is the
maintainer (owner in ROADMAP).

1. C-track closed: C1–C7 done, with run IDs cited in the reports (section 2).
2. ADR (W4) approved, with the backend choice justified by the spike.
3. Spike (W3) produced a running hello world, and the report has no empty
   findings sections.
4. Toolchain pin (W2) verified in CI, with the trust base documented.
5. Dialect spec and feature matrix (W5) complete: every W1 construct has a row,
   and every exclude row is proven absent.
6. Inventory (W1) reconciled with section 3, and every difference explained.
7. Closure-reduction report (W6) written, with the pilot's before/after
   comparison green in CI on the unmerged pilot branch PR (the pilot merges after
   G2 lifts the W0 freeze).
8. Verification plan (W7) complete, with the per-slice table filled in and the
   oracle for every slice named.
9. Stored-binary plan (W8) written, with the rebuild job defined (it may not yet
   have a stored binary, because no stage-0 source exists before Phase 3).
10. `ROADMAP.md`'s status line updated to say Phase 2 is approved and Phase 3 is
    next.
11. Phase 3 effort (Q12): a rough effort range per slice (S, M, or L, with the
    main driver named), without calendar dates. The range is a planning input,
    not a commitment.
12. W1a oracle exports (Q11) exist, are reproducible from `main`, and have a named
    owner. C8 is green, so the stage-equality definition in W7 rests on a
    measured result.
13. The stage-0 backend and linker decision (D19) is recorded in the ADR, and the
    spike proves hello world through the Zig-native path (W3).
14. The W10 ledger exists, matches the tree, and is checked in CI (D20).
15. R6, R7, and R8 are answered, and the W7 equality definition uses the fixed
    point `bdc2 == bdc3`.

---

## 9. Decisions needed from the maintainer

**Answers (2026-12-25, maintainer).** The defaults below are kept for the record;
the answer column governs.

| # | Answer |
|---|---|
| Q1 | `stage0/` plus `bootstrap/` (default) |
| Q2 | `bootstrap/bin/`, committed only on stage-0 source change (default; matches D16) |
| Q3 | No LFS; size budget set in W8 after the spike (default) |
| Q4 | **Reopened 2026-12-25.** The emit-C answer is withdrawn pending the backend decision in section 9, R1. |
| Q5 | Rename variants to `Bloody` before W6, after the layout/cache check (C5) |
| Q6 | Construct counts from the W1 inventory (default) |
| Q7 | Scope checkpoints, not calendar days (W3) |
| Q8 | Production closure first; tests join at slice 9 (default) |
| Q9 | Remove the seed as quickly as possible; no seed oracle in Phase 2 (W7). Seed window after cutover: one release (O1, answered) |
| O1 | One release after cutover. ROADMAP D17 updated to match |
| O2 | Owner for C1, W1a, and all unassigned packages: iResolved |
| O3 | Stage equality uses a named semantic fallback for artifacts that C8 shows cannot be byte-identical |
| O4 | Parser entry points that are not exported are exported in Bloody source (D12) |
| O5 | Stored `bdc0` size budget decided after the spike |
| O6 | Audit 1a and 1b run as a new job in `ci.yml` |
| O7 | C2 uses option 1 (stage the trimmed tool workspace through `tools/stage-bootstrap-ws.sh`) |
| O8 | W6 pilot chosen after the W1 ranking |
| O9 | Zig pinned to exactly 0.17.1 |
| O10 | Spike lives in `bootstrap/spike/` |
| R1 | Stage-0 codegen: Zig-native x86-64 emitter (D19) |
| R1b | Design both; production goal is exclusively the Zig backend; LLVM/LLD temporary with a ledger (D20) |
| R2 | Stage-0 linker: Zig-native (D19) |
| R3 | Zig-backend bar: stage equality, full compiler-tests suite, perf budget, every release target has a lane (D20) |
| R4 | Perf budget: within 10% of LLVM on `bench/` |
| R5 | Inline asm: native encoder for the closure's used subset |
| R6 | Answered: `bdc2` is built by `bdc1` with the Bloody-written Zig backend too, so `bdc1` must contain that backend before slice 9 |
| R7 | Answered: "the Zig backend" for the production compiler is the native backend written in Bloody (no LLVM, no LLD). It is not a call to Zig's toolchain |
| R9 | Answered: stage-0 output is a static executable with no libc; the runtime makes raw syscalls, and the spike records the syscall set |
| R10 | Answered: "the bench/ set" for the LLVM comparison is the everyday benchmarks (the `everyday-bench` job) |
| R8 | Answered: the self-host fixed point is `bdc2 == bdc3`, both built by the Bloody compiler. `bdc1` is a bootstrap build only |
| Q10 | C5 and C6 close before W1 starts (section 6) |
| Q11 | Oracle exports are a new package, W1a, with an owner |
| Q12 | Rough effort ranges at G2, no calendar dates |

**Open item O1 (closed).** One release after cutover. ROADMAP.md D17 is updated
to match. The earlier default of two releases is superseded.

**R1 (decided 2026-12-25): stage-0 uses a Zig-native x86-64 emitter and a Zig-native linker (D19).**
Background facts, then the options with their status:

- The production compiler already emits LLVM IR and invokes `clang` and
  `ld.lld` (`compiler/comptime/emit_lib_cache/clang.bd`). The LLVM dependency is
  pre-existing in the production compiler, not something stage-0 adds.
- Stage-0 only has to produce `bdc1`. Whatever `bdc1` does for codegen is set by
  the closure, not by the stage-0 backend choice.

The options:

- **(a) Emit LLVM IR and call Clang.** Reuses the existing lowering. This is an
  LLVM-backed stage-0. The maintainer does not want that. Withdrawn as a
  stage-0 backend.
- **(b) Emit C and compile with `zig cc`.** Zig's bundled Clang generates code.
  No LLVM in the Zig source, but a C compiler still does codegen, and the
  stage-0 is a C emitter. Smallest trusted base of the Clang options (D15).
- **(c) Zig-native x86-64 machine code. CHOSEN (D19).** Stage-0 emits machine code
  itself, with an ELF writer and a Zig-native linker. No LLVM, no LLD, and no C
  compiler in the codegen path. Largest effort. Inline asm, TLS, and intrinsics
  map to native code.

**R1b (decided 2026-12-25): design both, and the goal is exclusively the Zig
backend (D20).** The maintainer's position: LLVM and LLD are used in the
production compiler only where needed, until the Zig backend meets the bar. The
W10 package designs the production backend and keeps the LLVM/LLD ledger.

**R2 (decided): Zig-native linker.** The stage-0 link step is written in Zig.
LLD is not used by stage-0.

**R3 (decided): exit bar for the Zig backend (D20).** All four must hold: stage
equality with the Zig backend; the full compiler-tests suite passes on it; runtime
performance within the budget in R4; every release-matrix target has a Zig-backend
lane.

**R4 (decided): performance budget.** Within 10% of LLVM on the `bench/` set.

**R5 (decided): inline asm.** A native encoder for the instruction subset the
closure uses. The W1 inventory lists that subset. Any instruction outside it is a
finding, not a silent fallback.

**R6 (decided). Stage equality when the stages use different backends.** `bdc1`
is built by `bdc0` (Zig-native backend, written in Zig). `bdc2` is built by `bdc1`,
whose backend is the Bloody-written Zig backend (R7). The two backends are different
implementations, so `bdc1 == bdc2` would test the backends against each other.

**R7 (decided). Meaning of "the Zig backend" for the production compiler.** The
native x86-64 backend with no LLVM and no LLD, written in Bloody. It is not a call
to Zig's own toolchain (D12 keeps the implementation in Bloody). The term is the
maintainer's; D20 defines it.

**R8 (decided). Self-host fixed point.** `bdc2 == bdc3`, both built by the Bloody
compiler. `bdc1` is a bootstrap build only. This is the arbitrary-stage equality
in D7. The bdc1 Zig backend (R7) must exist before slice 9, because `bdc2` is built
with it.

Original questions and defaults:

- **Q1. Where does stage-0 Zig source live?** Default: `stage0/` at the repository
  root, with `build.zig` at the root and the dialect, inventory, and verify
  material under `bootstrap/`. Alternative: everything under `bootstrap/`.
- **Q2. Where is the stored `bdc0` binary?** Default: `bootstrap/bin/`, committed
  only when stage-0 source changes, with provenance (W8). Alternative: a release
  asset plus a checksum in the repo, which avoids git growth but breaks the "source
  and binary in repo" wording of D16.
- **Q3. Git LFS for the stored binary?** Default: no LFS; the binary is a plain git
  blob with a size budget set in W8. Decide after the spike reports the binary
  size.
- **Q4. Backend.** Default: decide in W4 from the spike. Lean: emit C and compile
  with `zig cc`, because it keeps the trusted base smallest (D15) and needs no
  second IR. This is a lean, not a decision; the spike tests it.
- **Q5. Internal `Blood` variants (C5).** Default: rename `Lang.Blood` and the other
  enum variants to `Bloody` now, in a small PR, before W6, because Phase 2's
  dialect spec will otherwise encode the old spelling. Alternative: record them as
  Phase 4 exceptions.
- **Q6. Closure-reduction targets.** Default: targets are construct counts from the
  W1 inventory (for example, "remove N derive families from the closure"), not
  percentages. Set them in W6 and approve at G2.
- **Q7. Spike timebox.** Default: five working days, with a day-three checkpoint.
- **Q8. Test scope in Phase 3.** Default: production closure first (the 1,529
  non-test files). Test files (1,349 `*_tests.bd` in `compiler/` and `std/`) join
  the stage-0 scope at slice 9, when the test suite runs on `bdc1`. Alternative:
  include tests from slice 2.
- **Q9. Seed in Phase 2.** Default: keep the seed in the differential lane only (no
  new seed use), and prefer `bdc-final` from the same commit as the oracle. The
  D17 window starts at cutover.

---

- **Q10. Freeze versus C5/C6.** Default: C5 and C6 close before W1 starts.
- **Q11. Oracle exports.** Default: a new package, W1a, with an owner.
- **Q12. Phase 3 estimate.** Default: rough effort ranges at G2, no dates.

---

### Maintainer rulings recorded 2026-12-26 (second decision batch)

The maintainer answered eight consequential G2 policy questions on 2026-12-26. These
rulings refine R9, W5/slice-6 derive handling, and W10's `O-W10-1`, `O-W10-2`, `O-W10-3`,
`O-W10-5`, `O-W10-6` / `E9-C-POLICY`, and `O-W10-8` register items. They supersede earlier
open-option defaults where noted (only two R3-review items remain open for R3, listed at
the end of this subsection). W0
freeze still applies: no closure source rewrite from these rulings happens during
Phase 2; closure source rewrites run in Phase 3 after G2 lifts the freeze (or on an
unmerged W6 pilot branch proven in CI per W6).

1. **R9 no-libc `bdc1` runtime — source rewrite of syscall seams (refines R9).**
   - Maintainer's selected option: **"Rewrite syscall seams in source"**.
   - Verbatim scope: pre-Phase-3/slice-7 rewrite in `std/rt` and `std/os` replacing C
     extern calls with a dedicated syscall intrinsic (and native thread spawn
     abstraction), so `bdc1` links static no-libc with raw syscalls and **no C shim
     layer**. This also covers replacing libc `pthread_create` and variadic C
     `"syscall"` extern imports with the native thread-spawn abstraction and syscall
     intrinsic.
   - W5 `MATRIX.tsv` marks the runtime syscall C extern seam rows `rewrite` (slice 7);
     W7's slice-7 and slice-8 criteria and pinned environment assume the rewritten
     syscall seams. C-ABI freestanding shims linked into `bdc1` were considered and
     **rejected**.
   - Scope distinction: R9 governs executables emitted by stage-0 `bdc0` (i.e. `bdc1`).
     It is separate from the production native backend link default in item 4 below.

2. **Stage-0 derive expansion — hybrid native + pre-expand (confirms W5/slice-6 split).**
   - Maintainer's selected option: **"Hybrid native + pre-expand (Recommended)"**.
   - `Copy` is a native ownership flag in `bdc0` (`DeclOwnership.Copy`, no VM, 0 impl
     items emitted; W1 measured 3,253 `Copy` family references).
   - Simple structural families (`std.Eq`, `std.Hash`, `std.Ord`, `std.Show`,
     `std.Default`, `std.BitFlags`) are `implement` as native Zig structural generators
     in Phase 3 slice 6, verified against `bdc-final` expansion dumps from W1a
     (`bootstrap/oracle/exports/`).
   - Complex, `quote`/`std.meta`, and multi-output families (`bloody.Tokens`,
     `compiler.BirIds`, `bind.Pack`, `std.Json`, `syntax.Canon`, `bloody.cfg.MapIds`,
     `std.SoA`, `bloody.eval.Reflect`, `bloody.eval.MetaCatalog`, etc.) are
     `pre-expand` into closure source in Phase 3 slice 6.
   - Consequence: `bdc0` does not implement a BIR or `std.meta` interpreter for derive
     expansion. `quote`/splice syntax and runtime meta-value lowering remain
     `implement` so deriver definitions in closure source still compile into `bdc1`.
     W6's pilot and W7's slice-6 exit criteria must use this split (W6 chooses its pilot
     after the W1 ranking per O8 among families eligible for that reduction strategy,
     and W6 and W5 keep `MATRIX.tsv` decisions consistent).

3. **Foreign C sources policy — ban C sources in core builds (overrides `O-W10-6` default).**
   - Maintainer's selected option: **"Ban C sources in core builds"**.
   - Verbatim scope: move all `c_sources` packages (7 manifests in W10's measured ledger:
     `pkg/pty`, `pkg/quic`, `pkg/ui`, `pkg/ui/desktop`, `pkg/ui/terminal`,
     `examples/c-library`, `tools/ctgrind/harness`) and C probes out of default/core
     package graphs into opt-in external-tool lanes only; core `bdc` never invokes a
     C compiler under any flag.
   - This overrides W10's initial recommendation of D12-bundled Clang (`zig cc`) on C
     inputs for core builds. After R3/cutover, Clang/libLLVM neither compiles Bloody
     code or LLVM IR nor compiles foreign C sources in core/default builds. C oracle
     probes remain in explicit non-core compat/oracle test lanes, and `.Test`-batch
     tests that compile C-string fixtures move to explicitly labeled non-core opt-in
     external-tool test lanes (W7 states slice 9 core `compiler-tests` scope and R3 bar 2
     accordingly, without silent waivers). `E9-C-POLICY` exit condition and ledger rows
     in `bootstrap/backend/` are updated to match this ruling. Closure `extern service`
     / `@export` / `@c_fn` / `@c_symbol` FFI from Bloody code itself is unaffected by
     this `.c`-source rule and follows item 1 and W5's `c_ffi_abi` rows.

4. **Production Linux native link policy — L-B first + L-A alongside (confirms `O-W10-5`).**
   - Maintainer's selected option: **"L-B PIE first + L-A static (Recommended)"**.
   - Production Bloody-written native backend (`bdc` post-R3 and R4 performance lanes)
     defaults on Linux to **L-B**: native ELF dynamic PIE linking OS glibc `.so` sysroot
     libraries (AlmaLinux 8 glibc 2.28 compatibility) via the Bloody native linker with
     no clang/lld and native runtime objects linked in, using the identical OS glibc on
     both R4 performance arms. **L-A** static raw-syscall profile is developed alongside
     (slice 10 / freestanding). W7 records the exact pinned link profile and sysroot
     inputs used for `bdc2 == bdc3` byte equality.

5. **`O-W10-1` backend target scope — x86-64 first + arm64 required for R3 bar 4.**
   - Maintainer's selected option: **"x86-64 first + arm64 for R3 (Recommended)"**.
   - One Bloody-written native backend (no LLVM/LLD) with x86-64 first implementation
     order (D8), and AArch64 native lowering required through the same pipeline for
     R3 bar 4 (reusing `compiler/asm/arm64.bd` / `lower_arm64.bd` and Mach-O/ELF writers).
     R7's "x86-64" wording records first-target order, not an arm64 exclusion from R3.
     R3 bar 4's 4 release-matrix native lanes (including `linux-arm64` and `macos-arm64`)
     stand unchanged.

6. **`O-W10-2` cross and wasm scope — wasm32 native object writer by R3 (overrides W10 wasm-LLVM-exception default).**
   - Maintainer's selected option: **"4 targets + wasm native by R3"**.
   - Verbatim scope: same 4 release-matrix targets at R3, but wasm32 must also exit LLVM
     by R3/cutover, which requires implementing a **native wasm32 object writer before
     cutover** (adds a 5th native object format to the cutover critical path).
   - W10's earlier recommendation to retain a wasm32 LLVM lane as a named G2 exception is
     superseded. W10's `E7-R3-BARS` exit condition and R3 gate table include a green
     native wasm32 object-writer lane and removal of the wasm LLVM codegen path by R3.
   - Non-release cross targets outside the release matrix (`macos-x86_64`,
     `Aarch64Windows`, mobile variants) are not part of R3 bars and follow W10's post-R3
     default: native paths after R3, with LLVM cross-target fallback only during the
     transition.

7. **`O-W10-3` native unwind format — native DWARF CFI plus frame-chain walker.**
   - Maintainer's selected option: **"Native DWARF CFI + walker (Recommended)"**.
   - Native backend emits native DWARF `.eh_frame` CFI on ELF (and Mach-O unwind sections
     on arm64) generated from shared frame layout (`compiler/codegen/frame_layout.bd`),
     plus a compact signal-safe frame-chain walker on an alternate stack for crash
     handlers, so external debuggers/profilers and signal traces agree without LLVM.

8. **`O-W10-8` backend selector — `BDC_BACKEND` and `--backend` flag.**
   - Maintainer's selected option: **"BDC_BACKEND + --backend flag (Recommended)"**.
   - Adopt `BDC_BACKEND=llvm|native` and `--backend=llvm|native`. An explicit request never
     silently falls back to LLVM on failure. Default stays `llvm` during transition until
     R3 cutover, then becomes `native`. `BDC_DEV_BACKEND` remains a dev-provider debug knob
     retired after `E7`. W7 and R4 pin both comparison arms explicitly (`llvm` vs
     `native`) so ambient defaults cannot confound comparisons, and pin the selector value
     identically for `bdc2` and `bdc3` in fixed-point checks. Stage-0 `bdc0` itself takes no
     `--backend` flag (D19: native x86-64 only in `stage0/`).

**Still open (R3 review only — nothing left open at G2):** after this batch, every
G2-gated policy question in W10's register is decided. Only the two items W10 explicitly
assigns to R3 review remain open: `O-W10-4` (whether to retain a non-default developer
sanitizer lane using Clang strictly as sanitizer instrumentation at R3) and `O-W10-7`
(whether to allow maintainer-listed optional diagnostic LLVM tool exceptions such as
`llvm-mca` in R3 review notes). Neither affects `bdc` codegen, linking, or self-host
equality.

---

## 10. Risks specific to running Phase 1 closeout and Phase 2 together

- **The test lane is the oracle.** If `compiler-tests` cannot finish on Depot, Phase
  2 has no way to check a closure change. Mitigation: C1 comes first, and a
  change that touches the closure does not merge while C1 is red.
- **Closure changes ripple into ratchets and the bridge.** Every change to the file
  set or to symbol and directory shape changes `tools/bootstrap-members.txt`, the
  five ratchets, and the seed bridge's manifest translation
  (`tools/stage-bootstrap-ws.sh`). A pre-expansion PR that looks small can fail
  `kaizen-check` for reasons that have nothing to do with the rewrite.
  Mitigation: W6's pilot updates these in the same PR and records the reason for
  each change. The bridge test (`tools/stage-bootstrap-ws-test.sh`) runs in CI
  for any closure change.
- **The inventory can disagree with the roadmap.** Section 3 shows large gaps for
  `@intrinsic`, `needs`, and `provide`. If the parser-based count confirms the
  roadmap's numbers, the closure is heavier than the grep suggests; if it does
  not, the roadmap's numbers should be corrected in `ROADMAP.md`. Either way, G2
  must not cite a figure the inventory has not produced.
- **Stored binary growth.** Each committed `bdc0` is a git blob. Mitigation:
  commit only on stage-0 source change, and set a size budget (W8; location
  `bootstrap/bin/` per Q2, no LFS per Q3).
- **Zig-native backend effort and performance (D19, D20).** Writing an x86-64
  emitter, ELF writer, and linker in Zig is the largest single item in Phase 2 and
  3. The 10% performance bar (R4) may not be reachable early. Mitigation: the spike
  measures the encoder and linker on hello world only; the W10 harness measures
  performance against LLVM before any LLVM use is removed; LLVM and LLD stay in the
  ledger until the bar is met.
- **Mixed-backend stage equality (R6, R8).** Stage equality can fail for backend
  reasons, not compiler bugs. Mitigation: the fixed point is `bdc2 == bdc3` (R8), and
  the bdc1 Zig backend (R7) must exist before slice 9. That moves a W10 deliverable
  into the Phase 3 critical path.
- **Zig upgrade churn.** Pinning 0.17.1 is the right start, but the spike and the
  inventory both depend on Zig behaviour. Mitigation: `UPGRADE.md` (W2) is written
  before any stage-0 source depends on a version-specific feature.
- **Scope creep in the spike.** The spike can absorb weeks. Mitigation: the scope
  checkpoints (Q7, W3) and the required findings list make an overrun visible and
  reportable, not silently absorbed.
- **Repo rules drift.** `AGENTS.md` describes what runs locally and what runs in
  CI. Phase 2 adds `build.zig`, which changes that boundary. Mitigation: the
  AGENTS.md update is part of W9, in the same PR as `build.zig`.
- **Phase 1 reports keep reporting the old state.** Two reports describe lanes and
  runners that have since changed. Mitigation: C7 updates them before G2, and the
  G2 package links the corrected versions only.

---

## 11. What Phase 2 explicitly does not do

- It does not implement stage-0. Slices 1–10 are Phase 3.
- It does not remove the seed, the seed bridge, or `migration/`. Those are Phase 4,
  and the D17 window is counted from cutover. Q9 asks for the seed to go sooner;
  that timing is open item O1 and is a ROADMAP decision.
- It does not change the production compiler's behaviour, except for the W6 pilot,
  which is a behaviour-preserving source rewrite proven by the before/after build
  comparison.
- It does not implement the production Zig backend. W10 designs it and tracks the
  LLVM/LLD ledger; implementation is later work under D20.
- It does not add Windows or macOS stage-0 targets (D8 puts them after Linux
  x86-64). The `aarch64-macos` and `x86_64-windows` toolchain entries in W2 are
  placeholders with checksums marked "not yet gated."
- It does not rename the remaining 1b surfaces beyond the C5/C6 decisions.

---

## 12. Definition of done for this plan

This plan is done when:

- The maintainer has answered Q1–Q12 (done, section 9). Open item O1 is closed
  (one release after cutover, recorded in D17).
- `ROADMAP.md`'s Phase 2 section links to this file (done).
- The C-track has a named owner for C1 (the first gate). No date, per Q7/Q12.
- W0's freeze rule is in force and visible in `ROADMAP.md`.
- W1a has a named owner.

The plan is replaced, not extended, once G2 is approved. At that point the G2
package (W9) becomes the Phase 2 record, and this file is kept as the history of
the plan that was approved.
