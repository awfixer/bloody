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
  tool-name counters all 0).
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

### Runner availability note

The `ci` heavy lanes and compiler-release archive jobs use Blacksmith runner
labels (`blacksmith-16vcpu-ubuntu-2404`, `blacksmith-8vcpu-ubuntu-2404`,
`blacksmith-32vcpu-ubuntu-2404`, `blacksmith-6vcpu-macos-15`). In this
environment those jobs stayed `queued` with no runner allocated (the same
labels queued for over 50 minutes on the prior commit), while GitHub-hosted
`ubuntu-24.04`/`ubuntu-latest` jobs ran and passed. No Blacksmith runner is
registered for the repository (`actions/runners` total 0). The heavy
`ci.yml` lanes (`stage1-build`, `compiler-build`, `compiler-tests`,
`apps-check`, `ui-preview`, `everyday-bench`, `skill-drift`, `k2-stage2`,
`k2-stage2-macos`) therefore could not be executed in this environment and
remain the follow-up validation once a Blacksmith/self-hosted runner is
available; they should not be marked as passed from this report.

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
- Legacy `.blood` forbidden segments and fail-closed fixtures: post-1b
  cache/store guards deliberately reject legacy `.blood` names so pre-1b
  stores are never adopted; tests exercise those guards.
- Historical benchmark receipts/notes (`bench/receipts/**`,
  `bench/manifest.json`) and `THIRD-PARTY-NOTICES.md` historical attribution.

## Deferred follow-ups

- **Tool-release staging** (`.github/release/build.sh` and
  `.github/workflows/tool-windows-release.yml`): Linux/macOS tool builds and
  Windows cross-emit still invoke the pinned `v0.0.21` seed directly on the
  post-1b `.bd` tree/source. They need the same seed-bridge staging (or a
  stage-1 compiler build) before the next tool release; they are seed-window
  release infrastructure rather than PR-required compiler lanes, so this PR
  leaves them as a documented follow-up to avoid triggering the full
  release-tool matrix.
- Run the Blacksmith-sized `ci.yml` heavy lanes and `compiler-release.yml`
  Linux/macOS archive jobs once a Blacksmith/self-hosted runner is available
  (the GitHub-hosted `check`, `scope`, crypto, final build, benchmark,
  bsqlite-trust, and kaizen workflows above are green).
- Remove the pinned-seed bridge, seed download, and oracle exceptions after the
  Phase 4 seed-free Zig bootstrap / bounded oracle window (D11, D17).
