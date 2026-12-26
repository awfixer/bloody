# Phase 1b validation and stale-name report

Status: Phase 1b internal / ABI / state cutover is complete on
`migration/finish-phase-1b` (PR #2), built on the Phase 1b mechanical and
manual-review foundation already landed on `main`. This report records what
landed, validation results, approved old-name exceptions, and the remaining
follow-ups.

Decisions D1–D18 and the Phase 1b checklist are in
[`../ROADMAP.md`](../ROADMAP.md). The deterministic rules are in
[`MAPPING.md`](MAPPING.md). Phase 1a results are in
[`PHASE-1A-REPORT.md`](PHASE-1A-REPORT.md).

## What landed

1. **Mechanical Phase 1b core and manual-review cutover** (`53663005`,
   `3f1691dd`, `076090b8`, `9d4cb657`, `25109807`, `a9f11dfb`, `8f5e0d49`,
   and follow-up fixes through `e118a636`):
   - Renamed internal namespaces/entry/package names (`bloody.*`, `bloody`,
     `bloody.drive.main`), runtime/codegen symbols (`__bloody_*`, `bloody$`,
     `@bloody$`), environment knobs (`BDC_*`), hidden state (`.bdc/`,
     `.bdc-db/`, `~/.bdc`, `~/.cache/bdc`), tool names/paths, and repository/
     site URLs (`bloody.dev`, `awfixer/bloody`).
   - Completed the compiler/std, apps/tools, pkg, skills, editors, release/
     install packaging, site, docs, and workflow manual-review lists:
     `bdc`/`bdc-dev` release members and `bdc-<ver>-<target>.*` archives,
     `~/.bdc`/`Programs/Bloody`/`share/bdc` install layout, `setup-bdc`, and
     updated release/bench/smoke/install scripts and tests.
   - Added fail-closed legacy `.blood` store/cache guards and the Phase 1b
     cache/ABI cutoff. The deterministic std store vintage is
     `b3c8c4094715c474202fc9ac7175182e86265e0d5f076546a397387e800d5fc3`;
     matching store-vintage README/tests were updated.
2. **Seed bridge and seed-window behavior** (`9d4cb657`, `8abf610a`,
   `3cc55885`, `9291008e`, `fc5321d4`, `b5f3f4d4`):
   - `tools/stage-bootstrap-ws.sh` stages the post-1b `.bd` tree as the legacy
     `.blood` view required by the pinned `v0.0.21` seed, translating realm
     names (`bloody.*` → `blood.*`) token-aware while leaving compiler string
     literals, comments, raw strings, single quotes, `BDC_*` env names, and
     `.bdc` state names on the new spelling. Explicit compile-time path/derive
     strings in `compiler/derive/map_ids.bd` and `compiler/eval/*.bd` are
     translated for the seed as required.
   - Staged std sources keep the seed's legacy `blood_rt_*`/`__blood_*` runtime
     symbols for linking; Rosetta ELF anchor offsets were updated for the
     renamed section.
   - Seed-window CI/release invocations use the pinned seed binary
     `$RUNNER_TEMP/seed/blood`, entry `blood.drive.main`, and `BLOOD_*` env
     mirrors where the seed requires them. Fresh-tree/Windows B0 invocations
     use the post-1b entry `bloody.drive.main`. Release-tool seed exceptions
     remain documented below until Phase 4.
   - `build-bdc-final.yml` publishes commit-qualified immutable prerelease tags
     (`bdc-final-<sha12>` and PR tags) instead of reusing mutable release tags.
3. **Compiler, codec, symbol, and crypto-fixture correctness**:
   - Rebased all 109 pinned nominal-origin constants onto the new
     `bloody.origin.v1` domain (`compiler/ir/sig.bd`, `id.bd`,
     `own/types.bd`, `own/sig/evidence.bd`, `check/foreign/types.bd`,
     `check/expr/quote.bd`, `check/expr/scalar.bd`, and matching fixtures).
   - Refreshed known-answer hash fixtures for `bloody.def.v4`,
     `bloody.member.v1`, `bloody.stem.v1`, `bloody.iface-stem.v1`, and
     `bloody.derived.v1` in `compiler/ir/hash_def_tests.bd`,
     `compiler/codec/tests/*_tests.bd`, and `compiler/eval/derive_rule_tests.bd`.
   - Shifted codegen symbol-prefix offsets (`blood$/@blood$` → `bloody$/
     @bloody$`: 7/8 bytes and 13 bytes for `@bloody$priv.`), updated ctgrind/
     BINSEC/ELF symbol metadata and tests, and fixed tool package/entry names
     (`bdc_binsec.main`, `bdc_bin`).
   - Fixed the Phase 1b `BDC_` env-prefix slice bug (`blocker` in `e118a636`):
     after renaming `BLOOD_` (six bytes) to `BDC_` (four bytes), `env_text`,
     `k2_verdict_quiet_env`, and two test env helpers still sliced at offset 6.
     Compiler knobs such as `BDC_CPU`, `BDC_CC`, `BDC_LTO`, `BDC_OBJ_CACHE`,
     and `BDC_STD_STORE` were therefore looked up under truncated names and
     silently ignored. Slicing at offset 4 restored them. This also fixed the
     BINSEC constant-time lane: the stage-1 harness had been compiled with the
     default `-march=x86-64-v3` despite `BDC_CPU=x86-64`, emitting AVX/AVX2
     instructions BINSEC could not interpret.
   - Updated guide cards/docs budgets and regenerated affected guide/report
     surfaces (`666259f8`, `3cc55885`, `e055bcf3`, `cbb4e0ca`).
4. **Cache/ABI and build-product cutover**:
   - New `.bdc` cache/store roots and stale-cache handling, updated build
     product env knobs, daemon/env partition lists, test verdict cache
     environment hashing, and installer/release/smoke tests.
   - `build-bdc-final` rebuilds the compiler through the seed bridge and
     verifies `--version` and `guide list`; the resulting binary reports
     `bdc 0.0.21` with store vintage `b3c8c409`.

## Validation

### Local fast checks

Run from the repository root (Zig 0.17.1) as allowed by `AGENTS.md`; heavy
compiler builds and full test suites are delegated to CI:

- `zig test migration/bloody-migrate.zig` — 6/6 tests passed.
- `sh migration/bloody-migrate-test.sh` — 1a/1b integration fixture PASS.
- `sh tools/stage-bootstrap-ws-test.sh` — PASS (identity/legacy translation,
  delimiter/token cases, raw/single-quoted strings, manifest and ambiguous
  manifest refusals).
- `zig run migration/bloody-migrate.zig -- audit 1a --root .` — clean
  (`0 path changes`, `0 content-changed files`).
- `zig run migration/bloody-migrate.zig -- audit 1b --root .` — clean
  (`0 path changes`, `0 content-changed files`; internal/symbol/env/hidden/
  tool-name counters all 0). The final pass found one leftover hit, a
  `.blood` / `blood.*` description in the header of
  `tools/stage-current-ws.sh` (added by `848824ae`); it now names the legacy
  view without the old tokens.
- `sh tools/kaizen-check --strict` — exit 0 (existing warnings only).
- `sh tools/kaizen-check-test.sh` — 402 passed, 0 failed.
- `sh tools/install/install_sh_test.sh` — 34/34 passed.
- `sh tools/check-release-tarball-test.sh` — 168/168 passed, 1 skipped.
- `sh tools/release-readme-test.sh` — PASS.
- `sh tools/smoke-real-pkg-test.sh` — PASS.
- `sh tools/ci-select-compiler-tests-test.sh` — 224 passed, 0 failed.
- `git diff --check` — clean.
- Downloaded `bdc-final` built from `e118a636` by `build-bdc-final` and smoked
  a fresh small workspace build locally: `BDC_CPU=generic` now emits no
  `-march` flag and no AVX/AVX2 opcodes, `BDC_CC=/nonexistent/clang` fails
  closed with the expected compiler-identity error, and a fresh build succeeds.

### Remote CI (hosted-runner workflows, code commit `e118a636`)

| Workflow / run | Result |
|---|---|
| `build-bdc-final` PR run `51741946703` | **success** — produced verified `bdc-final` (`bdc 0.0.21 (#db684ee1, store vintage #b3c8c409)`) |
| `build-bdc-final` push run `51741941817` | **success** |
| `Crypto ctgrind` run `51741946695` | **success** |
| `Crypto Wycheproof vectors` run `51741946698` | **success** |
| `Crypto X.509 Limbo vectors` run `51741946723` | **success** |
| `Crypto constant-time (BINSEC/Rel)` run `51741946761` | **success** — `491 passed, 0 failed`, overall `pass` (`BDC_CPU=x86-64`, `BDC_LTO=off`, Bitwuzla native; includes the four negative controls) |
| `bsqlite-trust` run `51741946748` | **success** (`lint-and-c-build`; `trust-pr` skipped by owner gate) |
| `Benchmark receipts` run `51741946702` | **success** |
| `kaizen-check` run `51741946957` | **success** |
| `ci` run `51741946730` | `check` **success**, `scope` **success**; `install-test-macos` cancelled while queued; Blacksmith-labeled build/test jobs queued (see runner note below) |
| `Compiler release` run `51741947077` | `Plan compiler release` **success**; Blacksmith-labeled archive jobs queued |

Earlier run `51734722300` on `cbb4e0ca` failed BINSEC with `432 passed,
59 failed`; all failures were `verdict=unknown` /
`uninterpreted "KO"` at AVX/AVX2 instructions in SIMD-heavy BLAKE3, BLAKE2,
ChaCha20, P-256, and P-384 targets. That failure was the direct symptom of the
`BDC_` prefix slice bug fixed in `e118a636`; the harness now builds with
`-march=x86-64` as requested and the rerun verified every target. The
`summary.json` artifact records `schema_version: 1`, `overall: pass`,
`passed: 491`, `failed: 0`.

### GitHub-hosted runner configuration

The heavy `ci` and compiler-release jobs previously targeted Blacksmith runner
labels, which are not available as free runners for this public repository.
All workflow jobs now target standard GitHub-hosted runners that are free for
public repositories (`ubuntu-24.04` 4 vCPU / 16 GB, `macos-15` 3 vCPU / 7 GB,
and `windows-2025`), with timeouts raised for the 4-vCPU Linux jobs.

Two macOS lanes are explicitly paused because their documented memory use
exceeds the 7 GB available on standard `macos-15` and they cannot run on free
GitHub-hosted runners for an open-source repository:

- `ci.yml` `k2-stage2-macos` (documented peak ~12.2–12.4 GiB RSS) is paused
  with `if: false`; `ci-merge-gate` accepts it as skipped.
- `compiler-release.yml` `macos` archive job (PGO compiler self-build needs
  more than 7 GB) is paused with `if: false`; `release`, `publish`, and
  `seed-pr` require that job and remain paused with it.

### Standard-runner status of `compiler-tests`

`compiler-tests` is the one `ci` lane that did not finish on the standard
runner (`ubuntu-24.04`: 4 vCPU, 15 GiB RAM, 3 GiB swap, 14 GB disk). Its
`bdc load .` step completes, and then the focused step (`bdc --frozen test`
over 79 files in `compiler/query`, `compiler/store_v2`, `compiler/dev_arm64`
and three shared suites) ends with `The operation was canceled.` or `The
runner has received a shutdown signal` about 2.5 to 3 minutes in. That
happened in runs `51755536476` (`f08a5844`), `51759808584` (`e5d938fe`), and
`51845250070` (`c417072`). The earlier `6845ba19` failure was a stale-name
load error, fixed by `848824ae`. The cause is not confirmed: memory (a
documented ~12.4 GB focused peak against about 14 GiB available) and disk
(14 GB) are the two limits this job can reach. This PR runs the focused list
one directory per `bdc test` invocation, frees preinstalled toolchains before
the LLVM install, logs memory and disk every 20 seconds into the focused
step's log, and gives the PR-touched step 30 minutes instead of 15 (the job
limit is 180 minutes). The sampler output of the next run identifies which
resource ran out and in which chunk.

## Approved old-name exceptions

- `ROADMAP.md` — migration plan describes old and new names.
- `OLD_GUIDELINES.md` — archived pre-migration guidelines.
- `LICENSE`, `UNICODE-LICENSE.txt` — legal text / original copyright notice.
- `README.md` — deliberately credits the old `blood` base/repo.
- `migration/**` — mapping spec, migration tooling, reports, and exception
  fixtures contain old tokens by definition.
- `tools/stage-bootstrap-ws.sh`, `tools/stage-bootstrap-ws-test.sh` — seed
  bridge translating the renamed tree to the pinned legacy view; remove in
  Phase 4.
- `tools/README.md` seed-bridge line describing the temporary `.bd` → legacy
  `.blood` view.
- `.github/release/seed.sh` — fetches/unpacks the pinned old-name `v0.0.21`
  seed archive (literal `blood` binary); remove at Phase 4/oracle end.
- Seed-facing tokens in release/CI scripts (`tools/build-linux-compiler-release.sh`,
  `.github/release/build.sh`, release/bench/Windows/crypto workflows, and
  `.github/actions/build-bdc-final/action.yml`) keep the literal pinned seed
  binary/entry/archive names and `BLOOD_*` env mirrors for the seed window
  only.
- Depot CI mirrors of the same seed-window workflows:
  `.depot/actions/build-bdc-final/action.yml` and `.depot/workflows/{bconform,
  bench-receipts,bsqlite-trust,ci,crypto-binsec,crypto-ctgrind,crypto-limbo,
  crypto-wycheproof}.yml`. They invoke `$RUNNER_TEMP/seed/blood`, the
  `blood.drive.main` entry, and `BLOOD_*` mirrors, so the 1b rewrite would break
  the seed. The Depot CI merge (`efd1c4b6`, PR #4) added them without an
  exception; `audit 1b` then reported 9 content-changed files. They are on the
  exception list as of Phase 2 execution (C4), and the seed-window removal in
  Phase 4 covers them.
- Legacy `.blood` forbidden segments and fail-closed fixtures: post-1b
  cache/store guards deliberately reject legacy `.blood` names so pre-1b
  stores are never adopted; tests exercise those guards.
- Historical benchmark receipts/notes (`bench/receipts/**`,
  `bench/manifest.json`) and `THIRD-PARTY-NOTICES.md` historical attribution.

## Deferred follow-ups

- **Tool-release staging** (`.github/release/build.sh` for the Linux and macOS
  tool archives in `release-tool.yml`, and the Win64 IR emit step in
  `tool-windows-release.yml`): both still run the pinned `v0.0.21` seed
  directly on a `workspace.bd` tree of `.bd` sources. The seed reads only
  `.blood` manifests and sources, so the next tool release fails at `load`.
  The tool scripts also derive the repository root from their own path and
  read `apps/<app>/package.bd` (`tools/release-tarball-lib.sh`), so the staged
  root must carry the tool scripts and the app manifest alongside the legacy
  view. Two options: (1) stage the trimmed tool workspace through
  `tools/stage-bootstrap-ws.sh`, as `bench-receipts.yml` does, which also
  covers macOS; (2) build a stage-1 compiler from this tree and build the tools
  with it, which needs a macOS stage-1 build that no active lane runs today.
  These are seed-window release jobs, so they are not PR-required compiler
  lanes. PR CI reaches them only when `.github/release/**` or the tool scripts
  change, and then it builds every tool, so the fix needs its own validation
  change.
- Re-enable the paused `ci.yml` `k2-stage2-macos` and
  `compiler-release.yml` macOS archive lanes if a free/self-hosted macOS
  runner with sufficient memory (above the standard 7 GB) becomes available.
- Remove the pinned-seed bridge, seed download, and oracle exceptions after the
  Phase 4 seed-free Zig bootstrap / bounded oracle window (D11, D17).
