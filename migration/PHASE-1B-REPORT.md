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
     (`bdc-final-<sha12>`) instead of reusing mutable release tags. Pull requests no
      longer publish (`933a3991`); the PR tags created before that stay on GitHub.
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

### Runner configuration (updated 2026-12-26, plan C7)

Since the Depot CI merge (PR #4), the jobs under `.depot/workflows/` run on
Depot runners: `depot-ubuntu-24.04` (2 vCPU / 8 GB) for the hygiene and gate
jobs, `depot-ubuntu-24.04-4` (4 vCPU / 16 GB) for the compile and test jobs, and
`depot-macos-15` (7 vCPU / 20 GB) for the macOS lanes. Since the routing change,
the Linux and macOS build and test checks on pull requests run there:
`release-tool-check.yml` (tools), `compiler-release-check.yml` (Linux compiler archive
and arm64 cross build), and the `crypto-*.yml` gates. On pull requests, GitHub-hosted runners
(`ubuntu-24.04`, `macos-15` at 3 vCPU / 7 GB, `windows-2025`) run only the plan
jobs and the Windows jobs, which stay automatic. Dispatch runs the release
pipeline on them, including the Linux and crypto jobs and the publish jobs in the
`release` environment.

- `ci.yml` `k2-stage2-macos` (documented peak ~12.2–12.4 GiB RSS) runs on
  `depot-macos-15` and is gated on the compiler scope. It no longer uses
  `if: false`, so the 2026-12-25 status above supersedes the earlier pause.
- `compiler-release.yml` `macos` archive job is still paused with `if: false` on
  the GitHub-hosted `macos-15`, because its PGO compiler self-build needs more
  than 7 GB. `release`, `publish`, and `seed-pr` require that job and remain
  paused with it. Open item: choose a runner for it (`PHASE-2-PLAN.md`,
  section 1, item 1).

### Standard-runner status of `compiler-tests` (closed 2026-12-25, plan C1)

The earlier failures (`51755536476`, `51759808584`, `51845250070`) were on the
GitHub-hosted 4-vCPU image, where the focused step ended with a cancel or
shutdown about 2.5 to 3 minutes in. The lane runs on `depot-ubuntu-24.04-4` now,
and the most recent `main` run finished it:

- **Run:** `ps_drlhl0hlx0` (push to `main`, commit `efd1c4b6`), job
  `ci.yml:compiler-tests`, attempt 1, conclusion **success**. Started 02:56:53 UTC,
  finished 03:11:33 UTC on 2026-12-26 (14 min 40 s). Runner: 4 vCPU, 16 GB, 150 GB
  disk, with `BDC_JOBS=2` and `BDC_THREADS=2`.
- **Results (step log):** `dev_arm64` 74 of 74, `query` 850 of 850, `store_v2`
  163 of 163, `extra` 154 of 154, and the skill-drift `needs {} callers` check 1 of 1.
  That is 1,242 passed, 0 failed, 0 skipped, 0 refused.
- **Sampler (`free -m` and `df` every 20 s, 21 samples):** the lowest
  `MemAvailable` was 3,823 MB at 03:03:54 UTC, during the `query` chunk; swap
  in use peaked at 1,425 MB at 03:08:14 UTC; available disk never fell below
  106 GB.
- **Depot metrics for the attempt:** peak CPU 60.8% (average 41.8%), 177
  samples, no OOM kills. Depot also reports a peak memory utilization of 99.7%.
  That figure is not the same measure as the sampler's `MemAvailable` floor
  (about 76% of 16 GB in use at the lowest point), and Depot's output does not
  give its formula, so the 99.7% is not a margin estimate.

Additional `main` confirmations after `ps_drlhl0hlx0`:
- `ps_nw8tgznlxs` (push to `main`, commit `b87b0d37`, `compiler-tests` attempt `96h9bcc42l`)
  and PR #7 head run `cg20q0nrgp` (attempt `pl8mpq5hct`, also 615/615 + 14/14 PR-touched green).
- `main` run `ps_k55kpclxhf` (push to `main`, merge commit `7453557a` after PR #7), job
  `ci.yml:compiler-tests`, attempt `zxr0490slr`, conclusion **success**: focused `dev_arm64`
  74/74, `query` 850/850, `store_v2` 163/163, `extra` 154/154, and `needs {}` check 1/1 =
  **1,242/1,242 passed** (0 failed, 0 skipped, 0 refused). `ci.yml` `ci-merge-gate` is
  `skipped` on `push` by design (`if:` requires `event_name == 'pull_request'`), and all 12
  jobs it gates on (`check`, `migration-audit`, `scope`, `stage1-build`, `apps-check`,
  `compiler-build`, `compiler-tests`, `k2-stage2`, `k2-stage2-macos`, `ui-preview`,
  `everyday-bench`, `install-test-macos`) succeeded on `main` in this run, alongside
  `skill-drift` (`xhfnp17fss`, 23/23) and `warm-apt-cache` (`48wlctdtsr`).

The margin is therefore real but thin: one run is one data point, and the
`query` chunk is the closest approach. C1 requires only one green run with the
sampler attached, which this is. Keep the sampler lines, and treat a red
`compiler-tests` on a later run as a memory question first: lower `BDC_JOBS` or
split the chunk, and do not raise the timeout.

### Deterministic rebuild of `bdc-final` (closed 2026-12-26, plan C8)

- Workflow: `.depot/workflows/bdc-final-determinism.yml`, dispatch only.
  - Branch run `wqt2sp6bfh`, job `rebuild-and-compare`, attempt `zk2bt5f1pj`, on
    `depot-ubuntu-24.04-4`. Conclusion **success**, 06:16:16 to 06:20:33 UTC. Commit
    `45dedd5d` on `migration/phase-2-execute`.
  - **`main` run `89ldhb634t`**, job `rebuild-and-compare`, attempt `pl5n0rqlzq`, on
    `depot-ubuntu-24.04-4`. Conclusion **success**. Commit `b87b0d37799b4b7efd86677dc0a929150510a6a9`
    on `main` — closing C8's original branch-only caveat.
- To repeat it on a branch: `depot ci dispatch --repo awfixer/bloody --workflow bdc-final-determinism.yml --ref <branch>`.
  It builds twice, compares the binaries, and publishes nothing.
- Each build calls the `build-bdc-final` action. The job sets `SOURCE_DATE_EPOCH=0`,
  `BDC_OBJ_CACHE=0`, `BDC_CPU=x86-64` and `BDC_LTO=off`, the W7 environment.
- Result: **byte-identical in every run.** In both `wqt2sp6bfh` and `89ldhb634t`, the two
  builds are 122,231,648 bytes, SHA-256
  `d65853410dda425e1f338a1c1279c71625a5aad0cdc680c0b2455a350a81a1d1`, and report
  `bdc 0.0.21 (#12ef2890, store vintage #b3c8c409)`. A third independent clean-store
  seed-bridge build on `main` at `7453557a` (`build-bdc-final` attempt `gt0chcl28b` in run
  `ps_k55kpclxhf`) also produced SHA-256 `d65853410dda425e1f338a1c1279c71625a5aad0cdc680c0b2455a350a81a1d1`
  and published release asset tag `bdc-final-7453557abf4b` (`bdc 0.0.21 (#12ef2890, store vintage #b3c8c409)`).
- Artifacts that differ: none. So the W7 named-fallback list (O3) is empty for `bdc-final`
  (measured, not assumed — see `bootstrap/verify/PLAN.md` when W7 lands).
- Limits of this result:
  - Within each job the two builds ran sequentially on one runner. Across independent jobs
    and independent Depot runners (`wqt2sp6bfh` on `45dedd5d` and `89ldhb634t` on `main`
    `b87b0d37`, plus `build-bdc-final` `gt0chcl28b` on `main` `7453557a`), all independent
    executions produced the exact same binary hash, so cross-runner byte identity also held
    for these three observed runs (not only same-runner repeatability). This is three
    measured runs, not a proof that every future change preserves determinism.
  - `BDC_CPU` and `BDC_LTO` reach the seed bridge build through the job environment. This check
    does not show that the pinned seed (v0.0.21) reads them.
  - Scope proven is Linux x86-64 `bdc-final` under the four pinned variables. Other targets
    follow Phase 3 slice 10 per D8.

### Internal variant rename and hash inputs (C5, plan section 2)

- The six variants that `PHASE-1A-REPORT.md` lists as deferred are `Bloody` in the tree.
  `git grep -E '\b(Lang|CFamKind|SretAccess|ServiceCost|NativeEntry|DepSource)\.Bloody\b' -- '*.bd'`
  finds 55 lines. A case-sensitive `git grep -w Blood -- '*.bd'` finds none. The rename landed
  in `3f1691dd`, the 1b manual-review checkpoint.
- Before this section was written, the rename was checked against the hash and cache inputs:
  - `compiler/bir/layout_hash.bd` hashes domain labels (`bloody.layout.v2`) and names no variant.
  - `compiler/bir/digest.bd` names no variant.
  - No file under `compiler/drive/cache/` names one.
  - `compiler/drive_core/workspace/locked_cache.bd` tests the variants (`is DepSource.Bloody`)
    and builds no key from them.
  - `package.lock` stores the official URL, not the variant
    (`compiler/drive_core/workspace/pkg_mount.bd`, comment above `PKG_OFFICIAL_REPO_URL`).
- So the rename changes no layout hash, digest or cache key, and it needs no further clean-store
  rebuild.
- The C5 LSP identity strings (`compiler/lsp/`) already use `bloody`, with no bare `blood` word.
  The runtime diagnostic prefix `blood failure:` appears nowhere in the tree.

### Tool releases through the bridge (C2, plan section 2)

- **Change:** `release-tool.yml` and `tool-windows-release.yml` stage their tool workspace
  through `tools/stage-tool-ws.sh`, which calls `tools/stage-bootstrap-ws.sh` (option 1,
  decision O7). The helper stages `std`, every `pkg/` package with a `package.bd` (nested
  ones included), and `apps/<app>`. Its five fixture checks run in `check`
  (`tools/stage-tool-ws-test.sh`). Commit `1bb29091`; the two faults below are fixed in
  `666677d8` and `06844048`.
- **Checks:**
  - Depot `release-tool-check.yml`, run `xgmmdj7sd4` (pull request merge commit `5c343b20`):
    all 22 Linux and macOS tool jobs finished without failure (11 each), including the release
    gate (`check-release-tarball`). The plan job finished too.
  - Same run, `ci.yml` on that merge commit: `compiler-build` failed on one test timeout
    (`bloody.dev_x64.a peer disappearing before the acknowledgement gets one locked redial`,
    30 s; log `depot ci logs z68xfrj4s8`), and `compiler-tests` was cancelled. Neither is part of C2.
  - GitHub `release-tool.yml`, run `51921096110` (PR head `4f0bf5b4`): 41 jobs succeeded. The
    Linux and macOS matrices and the publish jobs were skipped, as the pull-request gate now
    intends. The Windows jobs ran and passed.
- **Routing:** the plan names `release-tool.yml` for the Linux and macOS gate. The routing
  decision moved that gate to Depot, where `release-tool-check.yml` runs the same `plan.sh`
  and `build.sh`. Windows stays in `release-tool.yml`, automatic on pull requests.
- **Two faults found on the way:**
  1. **Seed environment (`666677d8`).** The 1b rename changed `BLOOD_CPU`, `BLOOD_CC`, and
     `BLOOD_OBJ_CACHE` in `tools/build-linux-tarballs.sh` to `BDC_*`. The pinned v0.0.21
     seed reads the `BLOOD_` names and ignored the `BDC_` ones, so its DT_RELR and
     baseline-AVX settings were not applied. The release gate then failed with
     `GLIBC_ABI_DT_RELR version need present`. The seed-facing names are restored. The
     script's own options keep `BDC_` names.
  2. **Smoke key (`06844048`).** `tools/win-release-smoke.sh` expected `"bloody": "bgrep"`,
     but the `StatusRow` field has been `bdc` since `3f1691dd`, so the JSON key is `bdc`. The
     Windows link job got past link and `--version`; only this key failed.
- **Superseded runs:** GitHub runs `51916882326`, `51917965587`, `51918291604`, and
  `51918341157` were cancelled by later pushes. Run `51919489377` was cancelled by the
  agent, which should have asked first.

### Pre-existing test failures on `main` and 1b test regressions (closed 2026-12-26)

All items below are fixed and verified in CI. Neither file was in the focused
`compiler-tests` selection (C1) or the Phase 1a list (C3), which is why `main`'s CI had
never run them before Phase 2.

- **`compiler/drive/profile/alloc_tests.bd` (`pa_has_u64_site` location extension):** the
  helper required `s.loc` to contain `.bdc:`. Locations are `<file>:<line>` and sources are
  `.bd`, so no site could match. The `.bdc:` form came from Phase 1b `53663005` and was fixed
  to `.bd:` on `migration/phase-2-execute` (merged in PR #6 `b87b0d37`).
- **`compiler/drive/profile/alloc_tests.bd` (`put_hdr` profile header literal — second bug
  found on PR #7):** `put_hdr` emitted a 36-byte ASCII header `blood.profile.stats.v1`
  (`[i32; 36]`, loop `36u64`) while the post-1b profile reader expects 37-byte
  `bloody.profile.stats.v1`. Fixed to `[i32; 37]` with byte sequence `98,108,111,111,100,121,...`
  (`bloody...`) and loop `37u64` (PR #7 commit `104cd8f5`). Verified green: `alloc` 14/14 in
  run `0kbdvrfp29` (attempt `7jd0381574`), PR #7 `compiler-tests` attempt `pl8mpq5hct` (run
  `cg20q0nrgp`), and PR #7 head `7771998e` `compiler-tests`
  (`l09hn5qnt5` — `ci.yml` on PR #7 all jobs green before merge; post-merge `main` C3
  regression runs are cited in `PHASE-1A-REPORT.md` C3 table).
- **`std/rt/buf_tests.bd` (`pool_env_limit_fd` no-NUL cap lengths, line ~1219):** the file was
  renamed from `BLOOD_THREADS=12` (16 bytes) to `BDC_THREADS=12` (14 bytes) in Phase 1b but the
  boundary caps stayed `16`/`17` (cap `16` returned the value instead of hitting the cap and
  returning `0`). Fixed caps to `14` (hit cap → `0`) and `15` (EOF reached → `12`) and updated
  comment (PR #7 commit `104cd8f5`). Verified green: `buf` 130/130 in `0kbdvrfp29` (attempt
  `7jd0381574`, with `guard` 21/21 and `lockdep` 30/30 also 100% in that run — 195/195 total
  across the four files), PR #7 `compiler-tests` `pl8mpq5hct` (PR-touched 615/615 + 14/14), and
  `main` C3 runs in `PHASE-1A-REPORT.md`.
- **`compiler/drive/std_derive_vm_parity_tests.bd` (`pure_count > 0` in `Mode.Vm`):** a deriver
  is stubbed when compiled for `Mode.Vm` (`compiler/query/stage/expand/wire.bd`), and VM is
  default (`comptime_mode_of` in `compiler/comptime/pipeline.bd`), so `pure_count` is 0 in VM.
  Probe `1xz4x0n39l` (`j37t77dzqs`) failed `0 <= 0` on `main` before the fix. The assertion now
  runs only outside `Mode.Vm` and byte-for-byte parity still runs in every mode. The original
  follow-up ("un-stubbed path has no coverage in the default mode; a Native-mode run is the
  follow-up") is **closed**: Native comptime runs via `phase1a-suites.yml` `comptime=native`
  (`BDC_COMPTIME_NATIVE=1`, `Mode.Native` active, `pure_count > 0` asserted and passing) passed
  2/2 in run `0g4n95f4vq` (attempt `0btvwpwjmw`) and in the `main` C3 Native run listed in
  `PHASE-1A-REPORT.md`.

## Approved old-name exceptions

- `ROADMAP.md` — migration plan describes old and new names.
- `OLD_GUIDELINES.md` — archived pre-migration guidelines.
- `LICENSE`, `UNICODE-LICENSE.txt` — legal text / original copyright notice.
- `README.md` — top-level project README listed in `isHistoricalOrMeta` with `ROADMAP.md` and `OLD_GUIDELINES.md` (currently contains 0 whole-word `blood` tokens and links `ROADMAP.md`).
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
  stores are never adopted; tests exercise those guards. The legacy `.BLOOD` extension
  rejection in `compiler/drive/span_apply_tests.bd` is the same kind of guard.
- `pkg/ui/mac_smoke_tests.bd`: the `BLOOD` text run in the macOS trim-and-cap smoke test.
  A rename changes its length, so it waits for a macOS run (`PHASE-1-RESIDUE.md`, deferred).
- Historical benchmark receipts/notes (`bench/receipts/**`,
  `bench/manifest.json`) and `THIRD-PARTY-NOTICES.md` historical attribution.

## Deferred follow-ups

- Re-enable the paused `compiler-release.yml` macOS archive lane (`if: false`)
  once a macOS runner with enough memory (above the standard 7 GB) is chosen; see
  "Runner configuration" above. `ci.yml` `k2-stage2-macos` already runs on
  `depot-macos-15`.
- Remove the pinned-seed bridge, seed download, and oracle exceptions after the
  Phase 4 seed-free Zig bootstrap / bounded oracle window (D11, D17).

## Phase 1 validation closed

All Phase 1 closeout items C1–C8 from `migration/PHASE-2-PLAN.md` section 2 are closed as
of 2026-12-26, each backed by CI runs on `awfixer/bloody` (Depot CI for Linux/macOS jobs and
GitHub Actions for Windows jobs, per routing rules). Phase 1 merge commit on `main` is
`7453557abf4b0074801fab91c651c93367a65c1f` (PR #7); its git tree hash `99f41cd38de038a89d5301971beb3d0c9b136a5a` is identical
to PR #7 head `7771998e`'s tree hash.

| Item | Check required by plan | Evidence (CI run IDs and measured results) | Status |
|---|---|---|---|
| C1 `compiler-tests` on standard runner | One green run on `main` (`depot-ubuntu-24.04-4`) with sampler output | `ps_drlhl0hlx0` (14m40s, sampler min `MemAvailable` 3,823 MB, 1,242/1,242 focused — table above); later `main` runs `ps_nw8tgznlxs` (attempt `96h9bcc42l`) and `ps_k55kpclxhf` (`main` `7453557a`, attempt `zxr0490slr`, 1,242/1,242 focused + service-wiring success) | Closed |
| C2 Tool releases through bridge | PR touching tool builds/gates on Linux and macOS through bridge, Windows IR emit through bridge | C2 section above (Depot `xgmmdj7sd4`, GitHub `51921096110`); PR #7 `release-tool-check.yml` in Depot run `bxkw9q9c29` (23/23 jobs `finished` = plan + 22 Linux/macOS tool jobs); GitHub `Release a tool` `51978767143` (conclusion `success`, 47 jobs all non-skipped `success`); `ci.yml` `check` `4vspz4sw62` runs `stage-tool-ws-test.sh` green | Closed |
| C3 1a finish suites on `main`-published `bdc-final` | New section in `PHASE-1A-REPORT.md` with CI run IDs and per-suite results | All plan C3 suites green on published asset tag `bdc-final-7453557abf4b`: default 7 suites run `h0q4jpcdzn` (attempt `qr73jg5fpr`, 258/258 cases + guide checks), Native derive run `1t302db5p2` (`z0dmnsqv5v`, 2/2), `gen-std-sig` `skill` run `gfxbcmcns3` (`z3ng7j0dxv`, 21/21) — all verified downloading release asset with `sha256sum` OK and fallback `skipped`; guide checks also green in `nw9nsgmtd4`. Grammar-name drift inside `editor_drift` 8/8; `scheduler-eval` version test proven absent with method. Extra 10-suite sweep additionally caught one pre-existing stale hash in `suite_tests.bd` (fix open in PR #17 pending maintainer merge; verified 21/21 on a byte-identical binary SHA-256 `d6585341...` in branch-head run `ttt3p022d3`). Full table and methods in `PHASE-1A-REPORT.md`; `ci.yml` at same `main` commit `ps_k55kpclxhf` all green | Closed |
| C4 `audit 1a` / `audit 1b` gated in CI | Job present and green on PR; deliberate `blood` token fails it | `migration-audit` in `ci.yml` green on `main` (`ps_k55kpclxhf` attempt `3z2czkg0w0`, 0 changes/0 residue). Negative proof: C7 PR #16 commit `c4f00fec2697a79bd578bd2e77e2e69d5a8704a4` run `4wvqs9p3j3` attempt `rnbmckhvwn` passed positive audits, 7/7 `zig test` unit tests, `bloody-migrate-test.sh` PASS, AND its hermetic negative self-test verified a deliberate whole-word `blood` token makes `audit 1b` exit `1` naming `residue: probe.txt`. Subsequent report-only commit leaves `ci.yml` and `migration/bloody-migrate.zig` byte-identical to `c4f00fec` (checked via `git diff --exit-code c4f00fec -- .depot/workflows/ci.yml migration/bloody-migrate.zig` before commit). | Closed |
| C5 Internal variant rename and hash inputs | Variant rename and hash/cache check recorded | Landed in `3f1691dd`; check and hash/cache details in section "Internal variant rename and hash inputs (C5)" above (PR #6, merged before C-track validation runs) | Closed |
| C6 `blood` residue classified and enforced | Every file fixed or listed with owning phase; `audit 1b` enforces | `PHASE-1-RESIDUE.md` lists all 42 measured files (reconciled against plan's 39) with owning phases; three test fixes verified in `wgf85lpdg4` (`compiler-tests` `tm9phqc776`) and `ps_k55kpclxhf` `zxr0490slr` on `main`; `audit 1b` clean on `main` (`3z2czkg0w0`) | Closed |
| C7 Reports and roadmap aligned | C7 sections updated, status line set after C1–C3 green | This PR (#16) + `ROADMAP.md` line 3 updated to the exact plan C7 sentence `Phase 1 rename is complete; Phase 1 validation closes with C1–C6; Phase 2 is in progress.` and `ROADMAP.md` C3/C8 tracking rows updated after C1–C3 verified green on `main` | Closed |
| C8 Deterministic rebuild of `bdc-final` from `main` under pinned env | Two builds from same `main` commit byte-identical; differing artifacts listed | `main` run `89ldhb634t` (attempt `pl5n0rqlzq`, commit `b87b0d37`): two builds byte-identical, 122,231,648 B, SHA-256 `d65853410dda425e1f338a1c1279c71625a5aad0cdc680c0b2455a350a81a1d1`; branch run `wqt2sp6bfh` (`zk2bt5f1pj`) and independent `main` `build-bdc-final` `gt0chcl28b` (`7453557a`) also produce the exact same hash. Differing artifacts: **none** (W7 O3 fallback list for `bdc-final` empty) | Closed |

Scope note: closing C1–C8 completes the Phase 1 validation precondition for G2 and for W6's
unmerged pilot to be cited at G2. It does **not** approve G2: G2 approval and the
`ROADMAP.md` "Phase 2 is approved" status line remain a separate maintainer decision after
the Phase 2 packages W1–W10 are reviewed. The W0 freeze stays in force until G2 approval.
