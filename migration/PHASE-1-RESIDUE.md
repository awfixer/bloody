# Phase 1 residue: the remaining `blood` tokens (C6)

This file closes C6 in [`PHASE-2-PLAN.md`](PHASE-2-PLAN.md), section 2. It lists every tracked
file that held a `blood` word when C6 started, what was done to it, and which phase owns what
remains. `audit 1b` enforces the result: a `blood` word in a file outside the exemption lists
fails the audit (see [Enforcement](#enforcement)).

## Method

- Search: `git grep -n -i -w blood -- . ':!migration' ':!bench/receipts'`, run at commit
  `45dedd5d` before any C6 edit.
- Case-insensitive and whole-word, as `git grep -w` defines a word: `_` and letters continue a
  word. So `bloody`, `blood_core` and `__blood_rt` do not match, and `x.blood`, `blood.drive.main`
  and `BLOOD=` do.
- Result: **42 files, 374 lines.** The case-sensitive count is 26 files. The plan's figure of 39
  does not reproduce with either method, so this file uses the 42-file method.

## Result

- 16 files fixed.
- 2 files added to the exemption list: a legacy-extension guard test, and a macOS label that
  cannot be changed on this machine.
- 24 files were already exempt: 4 legacy-store guards, 14 seed-window release and CI files, and
  6 historical or meta files.
- After the fixes, `audit 1b` reports no residue over 7,154 tracked files.

## Fixed

| File | Problem | Fix |
|---|---|---|
| `examples/easyracer/build.sh`, `examples/llm-gateway/build.sh` | Read the compiler path from `BLOOD`, which `bdc` does not read | `${BDC_BIN:-bdc}` |
| `bench/concurrency-arena/README.md` | Told readers to put `bloody` on `PATH` or set `BLOOD=` | `bdc` on `PATH`, or `BDC_BIN=`. `build.sh` in that directory reads `BDC_BIN` |
| `bench/wasm/README.md` | Set `BLOOD=` before `run.mjs` | `BDC_BIN=`. `run.mjs` reads `BDC_BIN` |
| `bench/wasm/bloody/package.bd` | Package name `bench-wasm-blood` | `bench-wasm-bloody`. No other reference in the tree |
| `pkg/bsqlite/oracle/acid.sh` | Made the compiler path absolute into `BLOOD`, which nothing read. The script then changes directory (line 85) and runs `$BDC_BIN` (line 86), so a relative path broke | Makes `BDC_BIN` absolute. The message says `BDC` |
| `tools/bsqlite-trust/run_drivers.sh` | Passed `BLOOD="$BDC_BIN"` to `pkg/bsqlite/compat/build.sh`, which reads `BDC_BIN`. The `--bdc` option was ignored | `BDC_BIN="$BDC_BIN"` |
| `tools/bsqlite-trust/build_fuzz.sh`, `tools/bsqlite-trust/run_dst.sh` | Error text said `BLOOD compiler` | `BDC compiler` |
| `tools/verify/windows-abi/README.md`, `tools/verify/windows-abi/emit_ir_cross.sh` | Usage showed `BLOOD=`. The script reads `BDC_BIN` | `BDC_BIN=` |
| `compiler/check/types/obligations/finish.bd` | Comment said `non-blood` | `non-bloody` |
| `compiler/drive/test_run/fast_tests.bd` | Path fixture `PICK_TESTS.BLOOD`. `k2_under_root_exact` has no extension logic | `PICK_TESTS.BLOODY` |
| `std/mime_tests.bd` | Asserts `from_extension("BLOOD")`. The table in `std/mime.bd` (line 29) has `bloody`, not `blood` | `BLOODY` |
| `apps/bdev/release_check_parity_tests.bd` | Expects `…/BLOOD/releases` to be no private hit. `is_public_project_repo` in `apps/bdev/release/check.bd` (line 250) allows only `bloody`, so the detector reports a hit | `BLOODY` |
| `compiler/drive_core/workspace/pkg_mount_tests.bd` | The case-variant check cut 9 characters from `PKG_OFFICIAL_REPO_URL`, which ends in `bloody.git` (10 characters). It never tested a case variant | Cuts 10 characters and uses `BLOODY.git`. Same length, different case |

The four test edits were found by reading the code. CI status:

- `std/mime_tests.bd`, `compiler/drive_core/workspace/pkg_mount_tests.bd` and
  `compiler/drive/test_run/fast_tests.bd` are in the compiler-tests selection of PR #6. Run
  `wgf85lpdg4` (compiler-tests `tm9phqc776`, head `c14a17b6`) ran all three, and none of them
  failed. That run's two failures are in other tests; `PHASE-1B-REPORT.md` records them.
- `apps/bdev/release_check_parity_tests.bd` is run by no lane. `apps-check` type-checks the
  `apps/bdev` members and runs only `apps/bdev/ab/ab_tests.bd`, and `bench-receipts` runs only the
  receipts tests. Its check is by reading: line 404 of the same file already asserts that the
  lowercase `bloody` repository is no private hit, and the corrected line 408 folds to the same
  input. It stays unverified by CI until a lane runs that file.

## Exempt: kept, with the owning phase

Each file is in `isPhase1bPathException` or `isHistoricalOrMeta` in `migration/bloody-migrate.zig`.

| File | Why it stays | Owner |
|---|---|---|
| `compiler/drive/cache/roots.bd`, `compiler/drive/cache/cache_tests.bd` | Guards that reject legacy `.blood` store directories so a pre-1b store is never adopted | Phase 4 review: remove when no pre-1b store can exist |
| `compiler/drive_core/workspace/manifest.bd` (line 1430), `manifest_tests.bd` | Same guard for legacy `.blood` and `.BLOOD` package-cache segments | Phase 4 review |
| `compiler/drive/span_apply_tests.bd` | Asserts that the legacy `.BLOOD` extension is rejected (`src/a.BLOOD` → `NotBloodyFile`) | Phase 4 review, with the guards above |
| `.github/release/build.sh`, `tools/build-linux-compiler-release.sh` | Feed the pinned `v0.0.21` seed the literal `blood` binary, entry and `BLOOD_*` names | Phase 4, seed removal (D17) |
| `.github/workflows/compiler-release.yml`, `.github/workflows/tool-windows-release.yml`, `.github/workflows/windows.yml` | Same seed-window reason | Phase 4, seed removal |
| `.depot/actions/build-bdc-final/action.yml`, `.depot/workflows/bconform.yml`, `bench-receipts.yml`, `bsqlite-trust.yml`, `ci.yml`, `compiler-release-check.yml`, `crypto-binsec.yml`, `crypto-ctgrind.yml`, `crypto-limbo.yml`, `crypto-wycheproof.yml` | Depot mirrors of the seed-window workflows. They run `$RUNNER_TEMP/seed/blood` and `blood.drive.main`, so the 1b rewrite would break the seed | Phase 4, seed removal |
| `.github/release/seed.sh` | Fetches and unpacks the pinned old-name seed archive | Phase 4, seed removal |
| `.depot/workflows/w6-pilot-proof.yml` | Phase 2 W6 unmerged pilot proof workflow: builds base `bdc-final` from the clean base tree via pinned seed (`$RUNNER_TEMP/seed/blood`, legacy `blood.drive.main`, `BLOOD_OBJ_CACHE`/`BLOOD_JOBS`), then builds the closure with that post-1b `bdc-final` | Phase 4, seed removal (D17) |
| `tools/stage-bootstrap-ws.sh`, `tools/stage-bootstrap-ws-test.sh` | Seed bridge that translates the renamed tree to the pinned legacy view | Phase 4 |
| `tools/stage-tool-ws.sh`, `tools/stage-tool-ws-test.sh` | Chooses one tool release's members (std, every `pkg/` package, `apps/<app>`) and hands them to the seed bridge. Its comments name the legacy view | Phase 4 |
| `tools/build-linux-tarballs.sh` | Sets `BLOOD_CPU`, `BLOOD_CC` and `BLOOD_OBJ_CACHE` for the pinned seed. The 1b rename had moved them to `BDC_*`, which the seed ignores. That dropped the DT_RELR and baseline-AVX settings, and the release gate failed (run 51916882326). Its own options (`BDC_CLANG`, `BDC_AARCH64_*`, `BDC_KEEP_WORK`) keep the new names | Phase 4, seed removal |
| `tools/release-tarball-lib.sh` | Reads the app's entry def from `apps/<app>/package.bd`, or from `package.blood` in the staged legacy view. The release build runs the pinned seed | Phase 4, seed removal |
| `README.md` | Credits the original `blood` base (1b decision) | Kept |
| `OLD_GUIDELINES.md` | Archived pre-migration guidelines | Kept |
| `ROADMAP.md` | The migration plan describes old and new names | Kept |

## Deferred

- **`pkg/ui/mac_smoke_tests.bd`.** The `"BLOOD"` text run is in a native trim-and-cap smoke test
  that compiles and runs on macOS, and this machine cannot run it. A rename changes the text length
  (5 to 6 characters), so the expected values may depend on it. The plan (section 1) says the macOS
  lanes are no longer paused, so the rename should ride with the first macOS run that includes this
  test. **Owner:** Phase 2 W9 (lanes). Added to `isPhase1bPathException` until then.

## Updates after C6

- **2026-12-26 (`README.md` and `LICENSE`):** the maintainer replaced `README.md` on `main`
  (`90c5f58a`) and replaced `LICENSE` with `LICENSE.txt` (`05293712`, `448ac0e0`); on `migration/phase-1-closeout`
  `LICENSE.txt` was renamed back to `LICENSE` with its MITNC-1.0 text unchanged so release
  and installer scripts find it. The new `README.md` contains no `blood` word and no longer
  credits the old base; its `isHistoricalOrMeta` entry remains as a harmless exemption. The
  42-file table above is the unchanged historical record of C6 at `45dedd5d`.

## Enforcement

- `audit 1b` (`computePlan` in `migration/bloody-migrate.zig`) fails when a tracked file outside
  `migration/`, `bench/receipts/` and the exemption lists contains a whole-word `blood`
  (`hasBloodWord`). Each such file is printed as `residue: <path>`.
- Checked locally: `zig test migration/bloody-migrate.zig` (7 tests, including the word and scope
  rules); `audit 1b` clean with no residue; a `blood` word planted in `std/mime.bd` makes the audit
  exit 1 with `residue: std/mime.bd` (the file was then restored); `migration/bloody-migrate-test.sh`
  passes (the 1a and 1b fixtures).
- CI: the `migration-audit` job in `.depot/workflows/ci.yml` runs `audit 1b`, so the rule applies
  to every pull request once that job runs on one.
