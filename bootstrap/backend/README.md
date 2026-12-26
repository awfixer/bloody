# Production backend design and the LLVM/LLD ledger (W10, D20)

Owner: **iResolved** (Phase 2 plan W10 line 675 and decision O2, line 785).

This directory holds the W10 design and tracking artifacts for moving the production
Bloody compiler (`bdc1` and `bdc`) onto the Zig backend exclusively (D20). Design and
tracking only: Phase 2 does not implement the production backend (plan line 656).

## Files

- `DESIGN.md` — production backend design (Bloody-written per D12 and R7; reuse of
  stage-0 algorithms and existing `compiler/asm` native lowering/encoders/writers),
  R3 exit bars with named owners and CI gates, gap analysis per release-matrix target,
  ledger policy/scope/detectors, and the R4/R10 performance harness specification.
  Section 8 records maintainer G2 rulings of 2026-12-26: `O-W10-1/2/3/5/6/8` are DECIDED
  and only `O-W10-4` (sanitizer non-default lane) and `O-W10-7` (auxiliary diagnostic
  LLVM tools) remain open for R3 review.
- `LEDGER.tsv` — generated ledger, one row per ledgered file (9 columns). Never
  hand-edit: it is produced verbatim by `ledger_check.zig emit` and byte-compared in CI.
- `ledger_check.zig` — standalone Zig 0.17.1 micro-tool with pure scanners, closed
  detectors, `check`, `emit`, `stats` subcommands, and unit tests (`zig test`).
- `ledger_entries.zig` — curated per-file metadata (`kind`, `construct`, `anchor`,
  `notes`). Membership is still enforced independently by the tree scanner: a detected
  file missing here fails, and a table entry no longer detected in the tree fails.
- `perf-harness.tsv` — machine-readable R4/R10 harness constants checked against
  `DESIGN.md` by `ledger_check.zig check` and unit tests.

## CI check

Workflow `.depot/workflows/backend-ledger.yml` runs on Depot CI with the pinned Zig
0.17.1 toolchain (`./.depot/actions/setup-zig`) and executes, on `pull_request` and on
branch `push` (path-scoped to all scanned directories and files plus this directory):

1. `zig fmt --check` on both `.zig` files,
2. `zig test bootstrap/backend/ledger_check.zig`,
3. a single `zig build-exe -O ReleaseSafe` of `ledger_check.zig` into `$RUNNER_TEMP/ledger-check` (single-pass first-byte bitmask scanner runs each subcommand in ~1.3 s) followed by
   `emit` and `stats` subcommands (outputs uploaded as `backend-ledger-output` artifact even
   on failure; building once avoids three separate ~64 s cold `zig run` compilations seen in
   early CI runs — subcommands are identical to `zig run ... -- <subcommand>`),
4. `check` (the gating step, run on the prebuilt binary): tree ↔ curated table exact set equality, live `anchor`
   presence in comment-stripped code, field hygiene and retired-name guard,
   `perf-harness.tsv` ↔ `DESIGN.md` consistency, verbatim presence of all 14 `EXIT_CODES`
   canonical exit texts in `DESIGN.md` (`exit_texts=14` in `OK` output), and byte-for-byte
   equality of committed `LEDGER.tsv` with fresh `emit` output.

To regenerate after an intentional backend/LLVM change: push your source change, download
`LEDGER.generated.tsv` from the `backend-ledger-output` artifact (or run `emit` in an
allowed CI job), commit that exact file as `bootstrap/backend/LEDGER.tsv`, and add or
remove the matching curated entry in `ledger_entries.zig` in the same PR. `zig run` and
`zig test` for this tool are **CI-only** per repository rules.

## Language choice for the checker (D12)

- The **production backend itself is written in Bloody** (R7, D12, D20: "the native
  x86-64 backend with no LLVM and no LLD, written in Bloody"; not Zig linked into `bdc`
  and not a call to Zig's toolchain). Reuse of stage-0 D19 code is reuse of encoder,
  ELF and linker *designs and algorithms* ported to Bloody plus existing Bloody native
  modules under `compiler/asm/` and `compiler/dev_x64/`/`compiler/dev_arm64/`.
- The **ledger checker is a small standalone Zig 0.17.1 tool**, explicitly sanctioned by
  D12 ("small Zig tools for build/release/migration/checks") and plan W9/Q9 style
  (`migration/bloody-migrate.zig` precedent). It runs in ~seconds with `setup-zig` alone
  (no `bdc-final` or stage-0 compiler build per PR), has zero compiler dependency, and
  reads tracked file lists via `git ls-files -z`. Bloody for the *production backend*
  and Zig for the *ledger check micro-tool* are distinct decisions, both recorded in
  `DESIGN.md`.
