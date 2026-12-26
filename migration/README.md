# Bloody migration tooling

Phase 1 migration artifacts live here. The rules and manual-review lists are in
[`MAPPING.md`](MAPPING.md); the deterministic helper is
[`bloody-migrate.zig`](bloody-migrate.zig); execution and validation results
(including stale-name exception reports) are in
[`PHASE-1A-REPORT.md`](PHASE-1A-REPORT.md) and
[`PHASE-1B-REPORT.md`](PHASE-1B-REPORT.md).

## Phase 1a status (done)

- [x] Mechanical core applied with `bloody-migrate.zig apply 1a`; `audit 1a`
      reports clean (0 path changes, 0 content-changed files).
- [x] Manual review completed for extensions, manifests, CLI display, docs,
      skills, editors, CI filters, gates, and test fixtures; accidental
      mechanical member-access damage and `.bd` suffix lengths repaired.
- [x] Validation run and recorded in [`PHASE-1A-REPORT.md`](PHASE-1A-REPORT.md).

## Phase 1b status (done)

- [x] Mechanical core applied and committed (133 path renames, ~2,942 content
      rewrites; `audit 1b` mechanical-clean).
- [x] Manual-review cutover completed across compiler, std, apps, tools, pkg,
      skills, editors, release/install packaging, site, docs, and workflows,
      including cache/ABI/store cutoff, legacy `.blood` fail-closed guards,
      runtime/codegen symbols, env knobs, tool paths, and URLs.
- [x] Seed bridge updated for the post-1b tree (token-aware realm translation
      `bloody.*` → `blood.*` for the pinned seed, compiler strings preserved on
      the new spelling, verified with a full-closure seed `check`: exit 0, 0
      rejections) and added to CI.
- [x] Pinned nominal-origin constants and known-answer codec/member/derived
      hash fixtures refreshed for the `bloody.*` domains; `BDC_*` env-prefix
      slicing and symbol-prefix offsets corrected.
- [x] Rebuilt `bdc-final` through the seed bridge and recorded validation,
      approved exceptions, and follow-ups in
      [`PHASE-1B-REPORT.md`](PHASE-1B-REPORT.md).

## Preflight status (done)

- [x] Pinned `v0.0.21` seed archives re-hosted under `awfixer/bloody` release
      `v0.0.21` with original filenames and verified SHA-256s;
      `.github/release/seed.sh` repointed to `awfixer/bloody` (no
      `anomalyco/blood` fallback).
- [x] Seed bridge implemented in `tools/stage-bootstrap-ws.sh`: pre-rename trees
      stage unchanged; post-rename (`.bd`/`package.bd`) trees stage as the
      legacy `.blood`/`package.blood` view the pinned seed understands.
- [x] Bridge tests added in `tools/stage-bootstrap-ws-test.sh`.
- [x] Phase 1a/1b mapping spec recorded in `MAPPING.md`.
- [x] Deterministic migration tool + unit tests added in
      `bloody-migrate.zig`.
- [x] Clean pre-rename baseline captured with the pinned seed (see below).
- [x] Bridge end-to-end check: `sh tools/stage-bootstrap-ws-test.sh`; a
      synthetic renamed package tree staged to the legacy view and compiled/ran
      with the pinned seed (`demo.main` -> exit 0); a temp 1a-renamed copy of
      the full bootstrap closure (2,919 `.bd` files) staged to 2,919 `.blood`
      files with zero `.bd` leaks and manifests byte-identical to the
      pre-rename staged workspace.

## Phase 2 status (in progress)

- [x] Plan: [`PHASE-2-PLAN.md`](PHASE-2-PLAN.md).
- [x] Zig-native spike: [`PHASE-2-SPIKE.md`](PHASE-2-SPIKE.md).
- [ ] Phase 1 closeout (C-track) and execution on PR #6, not closed:
      [`PHASE-2-EXECUTION-SUMMARY.md`](PHASE-2-EXECUTION-SUMMARY.md).

## Baseline (pre-Phase 1a)

- Seed: `v0.0.21` (`linux-x86_64`), SHA-256
  `d04da5052614a835d88a8b8f8e6a49d1a0351bdb8d20b0428f71d397247ab53c`,
  downloaded via `.github/release/seed.sh` from `awfixer/bloody`.
- Staged bootstrap workspace: `sh tools/stage-bootstrap-ws.sh <dst>` (2,919
  `.blood` files, 117 MB).
- Baseline build: `SOURCE_DATE_EPOCH=0 BLOOD_OBJ_CACHE=0 BLOOD_JOBS=3
  BLOOD_CC=<host clang wrapper> blood build --dev --db <db>
  blood.drive.main -o <out>` in the staged workspace. Succeeded in 415s;
  produced binary reports `blood 0.0.21 (#1c3cb19d, store vintage
  #84dcf744)`; a smoke `demo.main` build with the produced compiler compiled
  and exited 0. (On this NixOS host a `BLOOD_CC` clang wrapper supplies the
  glibc/gcc CRT and library paths needed by native linking.)
- Seed bridge test: `sh tools/stage-bootstrap-ws-test.sh` (passes).
- Tool tests: `zig test migration/bloody-migrate.zig` and
  `sh migration/bloody-migrate-test.sh` (all pass); `plan 1a` over the
  pre-rename tree scans 7,328 tracked files, plans 6,013 path renames and
  2,408 content-changed files with no destination collisions.

## Phase 1a execution order

1. Confirm clean tree and run read-only plan:
   `zig run migration/bloody-migrate.zig -- plan 1a`
2. Apply the mechanical core: `zig run migration/bloody-migrate.zig -- apply 1a`
   (stages the result with `git add -A`; it does not commit)
3. Remove empty directories left by editor path moves; complete the Phase 1a
   manual-review list in `MAPPING.md`.
4. Verify:
   - `zig run migration/bloody-migrate.zig -- audit 1a`
   - `git grep -n 'package\.blood\|workspace\.blood'` (only exceptions)
   - `sh tools/stage-bootstrap-ws-test.sh`
   - stage + rebuild with the pinned seed via the bridge, run parse/check and
     test gates from `ROADMAP.md`.
