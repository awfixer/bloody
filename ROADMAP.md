# Bloody Migration Roadmap

**Status:** Decisions recorded 2026-12-23 (owner: iResolved / maintainer). Phase 0 is complete. Phase 1 preflight is complete (seed re-host, legacy-name seed bridge with tests, mapping spec and deterministic tooling, pre-rename baseline verification). Phase 1a user-facing rename is complete, including the finish-checklist fixes and the 2026-12-24 scope amendment moving release/install packaging to Phase 1b; validation and the deferred-1b stale-name exception report are in [`migration/PHASE-1A-REPORT.md`](migration/PHASE-1A-REPORT.md). Phase 1b internal / ABI / state cutover is also complete; validation and the final stale-name exception report are in [`migration/PHASE-1B-REPORT.md`](migration/PHASE-1B-REPORT.md). Phase 1 is complete; Phase 2 is next.

**Archive of removed pre-migration guidelines:** [`OLD_GUIDELINES.md`](OLD_GUIDELINES.md)

## Destination

This repository becomes **Bloody** (formerly Blood), with:

- **CLI:** `bdc` (formerly `blood`) and `bdc-dev` for the dev variant; staged/intermediate builds are named `bdc0`, `bdc1`, `bdc2`, `bdc-b` (D4).
- **Source and manifests:** `.bd` source extension (formerly `.blood`); manifests are `package.bd` and `workspace.bd` (D2).
- **Language name:** Bloody (formerly Blood).
- **Compiler bootstrap:** Zig 0.17.1 stage-0 compiler `bdc0` implements the bootstrap dialect and builds the Bloody self-hosted compiler (`bdc0 → bdc1 → bdc2`) with no prebuilt Blood compiler binary as the source of truth (D7). Bloody remains the production compiler; a staged path toward a full Zig compiler rewrite may be evaluated later only if it proves beneficial. Zig 0.17.1 is checksum-pinned and the trusted base is documented (D15). Stage-0 Zig source is stored in the repository alongside a built binary and is updated/rewritten as the language and Zig move (D16).
- **Internal names:** fully renamed to Bloody forms: namespace `blood.*` → `bloody.*`, package `"blood"` → `"bloody"`, entry `blood.drive.main` → `bloody.drive.main`, runtime/codegen symbols (`__blood_*` → `__bloody_*`, `@blood$$` → `@bloody$$`), tool names `blood-*` → `bdc-*`, URLs, and external repo references (D1). Hidden state uses `.bdc/`, `.bdc-db/`, `~/.bdc`, `~/.cache/bdc`; environment variables use `BDC_*` (D3).
- **Language/toolchain policy:** first-party implementation code is written in Bloody wherever it can be written in Bloody, otherwise in Zig; no other outside implementation languages. Use Zig micro toolchains as much as practical: small Zig tools for build, release, migration, and checks, and Zig's bundled Clang/lld/libc for C compilation, linking, and cross-compilation where practical. Platform-required configuration and data formats (workflow YAML, editor grammar metadata, docs, fixtures, assets) remain in their required form (D12).

We are not contributing upstream. Backward compatibility with the old names, seed binaries, release channels, or external repositories is not a requirement unless this roadmap explicitly keeps a compatibility step for migration safety. The intentional old-name exceptions are: the pinned `v0.0.21` seed re-hosted under the new repository for the Phase 1 seed bridge and a bounded test-only oracle lane (D11, D17); `OLD_GUIDELINES.md` as a historical archive; the original MIT copyright notice in `LICENSE`; `README.md` (deliberately credits the old `blood` base/repo); `migration/` tooling/spec while the migration is in progress; and any further exception recorded in the Phase 1 stale-name report.

## Baseline before migration

Repository snapshot at the start of this plan (verified 2026-12-23; 7,341 tracked files at the snapshot, 7,327 after the Phase 0 removals and before the Phase 1 preflight additions):

- 6,003 `.blood` files (~82% of the tree), including 181 `package.blood`, 10 `workspace.blood`, 3,642 production files, and 2,361 tests/specs.
- Production bootstrap closure: ~1,527 files / ~935,000 lines across `compiler/` (1,099 files, 666,820 lines), `std/` (376 files, 243,958 lines), and `pkg/core`, `pkg/binfmt`, `pkg/diff`, `pkg/verify` (52 files, ~24,284 lines).
- Compiler production source uses the language broadly: ~24,000 functions, 1,619 `pub struct` definitions, 3,645 `@derive` uses, 15,471 `match` expressions, 4,247 `needs`, 3,468 `provide`, 766 `comptime` sites, 88 `@intrinsic`, 675 `@llvm`, 331 `asm` sites, and 134 `extern service` declarations.
- Rename surface: ~4,584 `.blood` mentions in non-source files, ~20,500 fixture path mentions in tests, ~84 production extension-logic sites, 89 manifests with `*.blood` globs, ~233,000 lowercase `blood` tokens (dominated by the compiler's `blood.*` namespace in 1,785 files), ~8,871 `BLOOD_*` environment-variable references, ~2,912 capitalized `Blood` occurrences, and 48 non-source files with `blood` in their filename.
- Additional rename inventory found in review: `.gitignore` entries (`.blood/`, `.blood-db/`, `/blood`, generated `skills/blood/*.sig`), CI cache keys (`blood-ci-stage1-*`), `THIRD-PARTY-NOTICES.md`, `site/vendor` wasm assets (`blood_site.wasm`, `blood_motion.wasm`), dead CI path filters for removed `README.md`/`AGENTS.md`, and `docs/guide/examples.blood` / `docs/package.blood`, which participate in existing CI/workspace machinery.
- Current bootstrap: no source-level bootstrap compiler exists in the repository. CI downloads a prebuilt seed compiler pinned in `.github/release/seed.json` (`v0.0.21`), verifies its SHA-256, and uses the seed to build `blood.drive.main` from the staged bootstrap closure. For migration, the pinned seed archive is re-hosted under the new repository and consumed through the staged-workspace bridge (D11).

## Decisions (resolved 2026-12-23)

Decisions recorded 2026-12-23; owner: iResolved / maintainer.

| ID | Decision | Resolution |
|---|---|---|
| D1 | How deep does the `blood` → `bloody` / `bdc` rename go? | **Full internal rename.** Namespace `blood.*` → `bloody.*`; package `"blood"` → `"bloody"`; entry `blood.drive.main` → `bloody.drive.main`; `blood_core` and all other internal `blood` identifiers move to their Bloody/bdc forms per the Phase 1a mapping spec; runtime/codegen symbols `__blood_*` → `__bloody_*`, `@blood$$` → `@bloody$$`; tool names `blood-dev`, `blood-loc`, `blood-sd`, `blood-suggest`, `blood-swift`, etc. → `bdc-*`; `blood-lang.org`, `anomalyco/blood`, and external mirror references removed. Executed as Phase 1a (user-facing: `.bd`, manifests, `bdc`, docs/display, editors) then Phase 1b (internal identifiers, symbols, paths, tool names, env/store, URLs), both before Phase 2. |
| D2 | Do manifests change extension too? | **Yes.** `package.blood` → `package.bd`, `workspace.blood` → `workspace.bd`; update manifest loading, discovery caches, batch globs, gates, and `tools/kaizen-check` rules. Phase 1 builds the renamed tree through the staged-workspace seed bridge (D11). |
| D3 | What happens to hidden store/cache directories and env vars? | **Rename to `.bdc/` and `BDC_*`.** `.blood/` → `.bdc/`, `.blood-db/` → `.bdc-db/`, `~/.blood` → `~/.bdc`, `~/.cache/blood` → `~/.cache/bdc`, `BLOOD_*` → `BDC_*`. Landed in Phase 1b with cache/state invalidation and stale-cache clearing. |
| D4 | What is the dev binary name and release asset layout? | **Stage names before complete compilers.** Staged/intermediate builds: `bdc0` (Zig stage-0), `bdc1`, `bdc2`, `bdc-b` (bootstrap-profile build), etc. Complete compilers: `bdc` (release) and `bdc-dev` (dev). Release archives, gates, installers, and PGO outputs use the `bdc` naming; `blood`/`blood-dev` naming is removed. |
| D5 | How are editor grammar/config artifacts handled? | **Update local configs, remove external mirror references.** Local tree-sitter/TextMate/Zed/nvim configs use `.bd`, `source.bloody`, and language id `bloody`; regenerate local parser queries; delete external `tree-sitter-blood` mirror references. Phase 1a. |
| D6 | Which old project infrastructure stays, is rewritten, or is removed? | **Rewrite/replace all for Bloody.** Workflows, release/install scripts, setup action, site, skills, docs/guides, and package-local guides are updated for the new identity; keep only the seed-download path needed by the re-hosted Phase 1 bridge and bounded oracle lane until Phase 4. Use Zig micro toolchains where practical and follow the language policy (D12); current old guidelines/community files are already archived in `OLD_GUIDELINES.md` and removed. |
| D7 | What exactly is "bootstrap in Zig"? | **Option A: Zig stage-0 compiler.** `bdc0` implements the bootstrap dialect and compiles the Bloody self-hosted compiler closure; it produces `bdc1`, which builds `bdc2` (arbitrary-stage equality). Bloody remains the production compiler. A staged path from A toward a full Zig compiler (B) is not committed; evaluate it later only if it proves beneficial, and do not accidentally build two full compilers without deciding ownership. (Self-host fixed point refined by plan R8: `bdc2 == bdc3`, both built by the Bloody compiler with the Bloody-written Zig backend; `bdc1` is a bootstrap build only — matches D20.) |
| D8 | What is the bootstrap dialect and target matrix? | **Closure dialect, Linux x86-64 first.** The dialect is the language subset exercised by `compiler/` + `std/` + bootstrap deps, explicitly specified per stage-0 version and updated deliberately as the language and Zig move (D16); reduction choices follow D13. Initial host target: Linux x86-64 (development host); then Linux arm64, macOS arm64, Windows x86-64 as needed. |
| D9 | Which compiler features must the Zig stage-0 implement vs. defer? | **Closure-complete only.** Implement every semantic feature exercised by the compiler/std/bootstrap closure; defer product features (LSP, lint, incremental query store, package CLI, rich diagnostics, test runner, sanitizers, debug info, multi-target optimization). Define an explicit feature matrix. |
| D10 | What happens to old technical documentation and skills? | **Update in place.** Mechanically rename tokens in Phase 1a/1b and keep maintaining old technical docs/skills in place as Bloody docs; Phase 4 rewrites/replaces remaining stale docs. `docs/guide/examples.blood` (renamed to `examples.bd` in Phase 1a) and `docs/package.blood` (renamed to `package.bd`) participate in CI/workspace machinery. Keep `OLD_GUIDELINES.md` as historical archive. |
| D11 | Phase 1 split and seed bridge? | **Split 1a/1b; translate the staged workspace for the seed.** Phase 1a = user-facing rename (extension, manifests, CLI, editors, docs/display); Phase 1b = internal/ABI/state cutover (identifiers, symbols, env, stores, tools, paths, URLs). Both land before Phase 2. Extend `tools/stage-bootstrap-ws.sh` to present an old-name view (`.blood`, `package.blood`/`workspace.blood`, translated include/member paths) to the pinned seed while compiling renamed `.bd` source; no dual-format support ships in the compiler. Before 1a, re-host the pinned `v0.0.21` seed archive under the new repository (preserve SHA-256 pin), repoint `.github/release/seed.sh`, and remove the `anomalyco/blood` fallback. |
| D12 | Language and toolchain policy? | **Bloody first, otherwise Zig; no other outside implementation languages.** Anything that can be written in Bloody is written in Bloody; otherwise use Zig. Use Zig micro toolchains as much as practical (small Zig tools for build/release/migration/checks; Zig's bundled Clang/lld/libc for C compilation, linking, and cross-compilation where practical). Existing non-conforming implementation code (shell, TS/TSX, Rust, Go, Java, C, JS/tooling/site logic) is migrated or rewritten per this policy as phases touch or replace it. Platform-required formats (workflow YAML, editor grammar metadata, docs, fixtures, assets) are exempt. |
| D13 | Should Phase 2 shrink the bootstrap closure before implementing stage-0? | **Yes: measure and pre-expand.** Make closure reduction an explicit Phase 2 deliverable: inventory feature weight in the 1,527-file closure, pre-expand derives/comptime, and trim effects/services/constructs where cheap, with measured targets. |
| D14 | Should Phase 2 require an end-to-end spike before approving the architecture? | **Yes: tiny spike.** Before G2 approval, prove a timeboxed slice from source → lowering → codegen → link producing a hello-world executable, and record backend/runtime findings. |
| D15 | How should the Zig 0.17.1 toolchain be pinned and the trusted base documented? | **Checksum-pinned Zig + documented TCB.** Pin Zig 0.17.1 per platform with SHA-256 (like `seed.json`), document the trusted base as Zig plus its bundled Clang/lld/libc (and host libc where required), and keep a documented Zig upgrade checklist. |
| D16 | Stage-0 lifecycle and storage? | **Source + built binary in repo; maintained as language and Zig move.** Store stage-0 Zig source in the repository along with a built `bdc0` binary. Expect to update/rewrite stage-0 and its bootstrap dialect deliberately as the language and Zig move, with versioned specs, update gates, and recorded ownership; define stored-binary provenance, checksum, and rebuild verification in Phase 2. |
| D17 | Should the pinned seed be retained as a test-only oracle after cutover? | **Test-only for a bounded window.** Keep a seed download only in a differential/oracle test lane for a bounded window (decided 2026-12-25: 1 release after cutover; the earlier default was 2), then remove it; document the endpoint in Phase 4. |
| D19 | What code generation and link path does stage-0 (`bdc0`) use? | **Zig-native x86-64 emitter and Zig-native linker; no LLVM and no LLD in stage-0.** `bdc0` emits machine code and writes the ELF object and link itself, in Zig. Inline asm is handled by a native encoder for the instruction subset the closure uses (W1 inventory lists it); any instruction outside that subset is a finding, not a fallback. Stage-0 output is a static executable with no libc; the runtime makes raw syscalls. Consequence: the stage-0 trusted base is Zig 0.17.1 alone, which narrows D15 (D15's bundled Clang/lld is not in the stage-0 path). The spike (D14) proves hello world through this path. Emit-LLVM-IR and emit-C options are rejected for stage-0. |
| D20 | Is the production compiler's backend long-term Zig-only, and how are LLVM/LLD uses tracked? | **Yes: the goal is exclusively the Zig backend.** Terms: "the Zig backend" is the maintainer's name for the native x86-64 backend with no LLVM and no LLD. In stage-0 it is written in Zig (D19); in the production compiler it is written in Bloody (D12). The self-host proof compares `bdc2` with `bdc3`, both built by the Bloody compiler (plan R8). LLVM and LLD remain in the production compiler (`bdc1` and `bdc`) only where needed until the Zig backend meets the bar: stage equality holds with the Zig backend; the full compiler-tests suite passes on it; runtime performance is within 10% of LLVM on the `bench/` set; and every target in the release matrix has a Zig-backend lane. Every remaining LLVM or LLD use is listed in a ledger (the W10 deliverable) with its exit condition. The ledger is checked in CI. |
| D18 | How should Phase 3 slice gates be made checkable? | **Per-slice criteria in the Phase 2 verification plan.** Phase 2 defines quantitative/checkable exit criteria for every Phase 3 slice (closure parse/check coverage, diff parity, targeted tests, smoke programs); G3 uses them. |

## Phase 0 — Repository preparation (done)

- [x] Archive pre-migration guidelines and community files into `OLD_GUIDELINES.md`.
- [x] Remove archived root and package-local guidelines, code of conduct, security policy, and contribution/issue templates.
- [x] Add `Copyright (c) 2026 iResolved, LLC` to `LICENSE` while retaining the original MIT license text and copyright notice.
- [x] Remove previous Git history, tags, branches, and remotes; re-initialize Git with a fresh initial commit.
- [x] Start this roadmap document.

**Gate:** clean fresh-history repository containing the codebase, license, old-guidelines archive, and this roadmap.

## Phase 1 — Rename (1a user-facing, 1b internal)

Mechanical and script-friendly, but broad. Split into two gated passes so failures are attributable and the internal ABI/state cutover gets its own cache boundary (D11). Both land before Phase 2 so bootstrap work targets the final names.

**Preflight (done):**

- [x] Re-host the pinned `v0.0.21` seed archives under `awfixer/bloody` release `v0.0.21` (original filenames, verified SHA-256), repoint `.github/release/seed.sh` to `awfixer/bloody`, and remove the `anomalyco/blood` fallback. Seed asset stays a migration-only exception until Phase 4 / oracle-window end (D11, D17).
- [x] Refresh the baseline snapshot and rename inventory, including `.gitignore`, CI cache keys, `THIRD-PARTY-NOTICES.md`, `site/vendor` wasm assets, and dead `README.md`/`AGENTS.md` CI path filters.
- [x] Implement and test the legacy-name seed bridge in `tools/stage-bootstrap-ws.sh` (`tools/stage-bootstrap-ws-test.sh`), so post-rename `.bd`/`package.bd` trees stage as the `.blood`/`package.blood` view the pinned seed loads.
- [x] Create deterministic migration tooling and the 1a/1b mapping spec under `migration/` (`MAPPING.md`, `README.md`, `bloody-migrate.zig` with `plan`/`apply`/`audit` and unit tests).
- [x] Capture the clean pre-rename baseline with the pinned seed (seed download from `awfixer/bloody`, staged bootstrap workspace, `--dev` Stage-1 compiler build in 415s, smoke build/run with the produced compiler — details in `migration/README.md`).
- [x] Verify the bridge end to end: `stage-bootstrap-ws-test.sh` passes; a synthetic `.bd` package tree stages to the legacy view and compiles/runs with the pinned seed; a temp 1a-renamed copy of the full bootstrap closure stages to 2,919 `.blood` files with zero `.bd` leaks and manifests identical to the pre-rename staged workspace.

### Phase 1a — User-facing rename (`.blood` → `.bd`, `blood` → `bdc`, Blood → Bloody) — complete

- [x] **Phase 1a complete** — user-facing rename landed, validated, and reported.
- [x] Inventory and mapping spec
- [x] File and manifest renames
- [x] Manifest and extension correctness
- [x] CLI, display, docs, and editor surfaces
- [x] Seed bridge for 1a
- [x] Verification gates 1a

#### Summary of what was done

- Applied the deterministic Phase 1a migration: `.blood` → `.bd`, `package.blood`/`workspace.blood` → `package.bd`/`workspace.bd`, CLI `blood` → `bdc`, `Blood` → `Bloody` display, and the Phase 1a editor/doc path renames, with mechanical rules made idempotent and `audit 1a` clean.
- Completed the manual-review pass for extensions, suffix lengths, generated artifacts, docs/skills, editor configs (including removing external tree-sitter mirror references), CI filters, release/smoke/install compatibility checks, and site display references.
- Repaired accidental mechanical damage to `.blood` member accesses (including string interpolations), `.Blood` enum docs, raw-identifier test expectations, and hardcoded `.blood` suffix-length assumptions.
- Rebuilt the compiler through the pinned `v0.0.21` seed bridge, built `bdev` with the new compiler, and regenerated `compiler/drive/guide_data.bd` and `skills/blood/references/errors.md`.
- Verified with `tools/kaizen-check` (exit 0), `tools/kaizen-check-test.sh` (402/402), migration tests (5/5 plus integration fixture), install test (34/34), release tarball test (167/167, 1 skipped), full repository `bdc check .` (`ok: check`), and focused compiler/tool tests; the remaining host-specific failures and all deferred Phase 1b surfaces are documented in [`migration/PHASE-1A-REPORT.md`](migration/PHASE-1A-REPORT.md).

1. **Inventory and mapping spec**
   - Record each token/path pattern and its replacement from D1–D6, split into 1a and 1b, including the review inventory additions.
   - Separate source extension, manifest names, CLI binary/display name, editors/docs/prose, and test fixtures from internal identifiers deferred to 1b.
   - Keep scripts deterministic and checked in under `migration/` until the migration lands.
2. **File and manifest renames**
   - Use `git mv` where practical to rename `.blood` source/test/spec/bench/docs files to `.bd`, and `package.blood`/`workspace.blood` to `package.bd`/`workspace.bd`.
   - User-facing editor/doc paths needed for the rename land in 1a: `editors/zed/languages/blood` → `editors/zed/languages/bloody`, `editors/textmate/blood.tmLanguage.json` → `bloody.tmLanguage.json`, `editors/nvim/ftdetect/blood.lua` → `bloody.lua`, `docs/blood-defaults.md` / `docs/blood-style.md` → `docs/bloody-*.md`, `docs/assets/blood.svg` → `bloody.svg`.
   - Other directory/tool paths containing `blood` (`skills/blood`, `apps/blood-*`, `tools/blood-*`, `bench/blood-test`, etc.) are renamed in Phase 1b. Exact rules and manual-review lists are in `migration/MAPPING.md`.
3. **Manifest and extension correctness**
   - Update extension logic sites (suffix checks, `package.bd`/`workspace.bd` protection rules, test-file naming conventions `_tests.bd`, `_test.bd`, `_spec.bd`, `_bench.bd`, `tests.bd`, `_fixtures.bd`).
   - Fix hardcoded length assumptions tied to `.blood` being 6 characters (known sites: `compiler/bir/symbol_id.blood`, `compiler/drive/cli/resolve.blood`, `apps/bdev/gates/shape.blood`; audit for more).
   - Update generated-output suffix conventions (`.pb.blood` / `.grpc.blood` → `.pb.bd` / `.grpc.bd`), file-type maps in tools (`apps/bgrep`, `apps/bbat`, `apps/blood-loc`, etc.), manifest batch globs, and discovery caches.
   - Update `tools/kaizen-check`, `apps/bdev` gates, drift tests, docs-budget/ratchet tables, and CI path filters (including dead `README.md`/`AGENTS.md` entries).
4. **CLI, display, docs, and editor surfaces**
   - `DRIVE_CLI_NAME` and `--version`/help/diagnostic prefixes → `bdc`; compiler binary/help/version defaults in tooling and scripts (`bdc`, `bdc-dev` display naming). Release/install packaging, archive member/archive names, install-root paths, and the setup action are explicitly moved to Phase 1b by the scope amendment below.
   - Display strings, docs prose/examples, `docs/guide/examples.bd` (renamed from `examples.blood`), `docs/package.bd`, skills docs, editor language IDs/scopes (`source.bloody`, language id `bloody`), tree-sitter config, local queries, and site display references; delete external `tree-sitter-blood` mirror references (D5).
   - Rewrite test fixture paths and inline examples to `.bd`/`bdc`/Bloody; regenerate derived artifacts and guides from source rather than hand-editing generated files.
   - Do not yet rename internal namespace/package/entry, runtime/codegen symbols, env vars, hidden stores, tool names, or internal directory paths (Phase 1b).
5. **Seed bridge for 1a (implemented in preflight)**
   - `tools/stage-bootstrap-ws.sh` already presents the old-name view to the pinned seed: it translates `.bd` → `.blood`, `package.bd` → `package.blood`, manifest path extensions, and workspace manifests while compiling the renamed `.bd` source. The produced compiler natively uses `.bd`/`package.bd`.
   - `tools/stage-bootstrap-ws-test.sh` covers identity staging, translation, delimiter cases, and refusal of ambiguous/missing manifests. Keep the bridge temporary and remove it in Phase 4 after the seed-free bootstrap lands.
6. **Verification gates 1a**
   - Fresh clean-store rebuild through the seed bridge with zero undocumented `.blood`/manifest/CLI/docs/editor stale-name hits in 1a scope.
   - Full repository parse/check; focused and full test suites as feasible; drift tests, gate/style checks, editor drift tests; inspect rename diff for accidental prose/identifier damage.
   - Produce a stale-name exception report covering deferred 1b surfaces and approved exceptions (`OLD_GUIDELINES.md`, `LICENSE` copyright notice, seed bridge/oracle artifacts).

**Phase 1a scope amendment (release/install naming, recorded 2026-12-24):**

`ROADMAP.md` line 111 originally placed binary/install paths and release
packaging names (`bdc`, `bdc-dev`) in Phase 1a, while `migration/MAPPING.md`
listed release archive/member/install naming under the Phase 1b manual review.
The conflict is resolved in favor of **Phase 1b** for release/install
packaging:

- **Reason:** the installer/release archive member and install-root contract
  (`blood`/`bdev`, `blood-<ver>-<target>.*`, `~/.blood`, `share/blood/`,
  `setup-blood`) shares one contract with the deferred Phase 1b hidden-state
  (`~/.blood` → `~/.bdc`), tool-name (`bdev`/`blood-*` → `bdc-*`), and Windows
  layout changes; splitting it across phases would leave the installer and
  release automation half-renamed and unable to validate its own archives.
  The pinned `v0.0.21` seed archive and bridge remain old-name inputs to the
  same pipeline until Phase 4.
- **1a state:** the compiler binary name/version/help surface itself is `bdc`
  (`DRIVE_CLI_NAME`), and scripts/help/tool defaults in 1a scope invoke `bdc`.
  Release archives, archive members, installer/install root, setup action, and
  their tests/docs keep old `blood` names until the Phase 1b cutover.
- **User-facing consequence:** downloads and installs continue to use
  `blood-<ver>-<target>.*` archives, the `blood`/`bdev` member names, the
  `setup-blood` action, and `~/.blood/bin` until Phase 1b lands; the visible
  site install snippet is marked as the 1b cutover. This is logged as a
  deferred 1a surface in `migration/PHASE-1A-REPORT.md` and tracked in the
  Phase 1b checklist below.

**Deliverables (1a):** checked-in mapping spec and migration scripts, user-facing renamed tree, updated manifests/gates/CI/editors/docs, green 1a validation report.

### Phase 1b — Internal / ABI / state cutover — complete

- [x] **Phase 1b complete** — internal/ABI/state cutover landed, validated, and reported.
- [x] Internal identifiers, runtime/codegen symbols, environment variables, hidden state, tool paths/names, URLs, and release/install packaging cut over.
- [x] Cache/ABI/store cutoff, legacy `.blood` fail-closed guards, and updated seed bridge staged for the pinned seed.
- [x] Verification gates 1b and final stale-name exception report recorded in [`migration/PHASE-1B-REPORT.md`](migration/PHASE-1B-REPORT.md).

#### Summary of what was done

- Applied the deterministic Phase 1b mechanical core and completed the manual-review pass across compiler, std, apps, tools, pkg, skills, editors, release/install packaging, site, docs, and workflows.
- Cut over namespace/package/entry names (`bloody.*`, `bloody`, `bloody.drive.main`), runtime/codegen symbols (`__bloody_*`, `bloody$`, `@bloody$`), environment knobs (`BDC_*`), hidden state (`.bdc/`, `.bdc-db/`, `~/.bdc`, `~/.cache/bdc`), tool names, and `bloody.dev` URLs; added fail-closed legacy-store guards and a new deterministic store vintage.
- Updated the seed bridge and seed-window CI/release invocations to translate `.bd`/`bloody` source to the pinned `v0.0.21` seed's legacy view while keeping compiler string literals on the new spelling; fixed staged std runtime symbols and stale Rosetta anchor offsets.
- Refreshed pinned nominal-origin constants for `bloody.origin.v1`, known-answer hashes for `bloody.*` codec/member/derived domains, symbol-prefix offsets, and the four-byte `BDC_` environment prefix handling.
- Rebuilt `bdc-final` through the seed bridge and completed validation across local fast checks and the CI workflows; details, approved exceptions, and follow-ups are in [`migration/PHASE-1B-REPORT.md`](migration/PHASE-1B-REPORT.md).

1. **Internal identifiers**
   - Rename namespace `blood.*` → `bloody.*`, package `"blood"` → `"bloody"`, entry `blood.drive.main` → `bloody.drive.main`, `blood_core` and other internal identifiers to Bloody forms; update build invocations and docs/commands, and update the staged-workspace bridge for the renamed package/entry.
   - Rename runtime/codegen symbols `__blood_*` → `__bloody_*`, `@blood$$` → `@bloody$$`; update export allowlists, blame section names, BIR labels, and symbol tests with a planned cache/ABI cutoff.
2. **Hidden state, environment, and URLs**
   - `.blood/` → `.bdc/`, `.blood-db/` → `.bdc-db/`, `~/.blood` → `~/.bdc`, `~/.cache/blood` → `~/.cache/bdc`, `BLOOD_*` → `BDC_*`.
   - Clear stale caches/stores deterministically after cutover; update cache/store format markers and binary headers only as needed; update CI cache keys (`blood-ci-stage1-*`) and `.gitignore` entries (`.blood/`, `.blood-db/`, `/blood`, generated sig paths).
   - Remove old repo/tool URLs and references (`blood-lang.org`, `anomalyco/blood`, external tree-sitter mirror references); update docs, site, and release automation metadata.
3. **Paths, tools, and infrastructure names**
   - Rename remaining paths containing `blood` (`skills/blood`, `editors/zed/languages/blood`, `apps/blood-*`, `tools/blood-*`, `bench/blood-test`, etc.) and tool names (`blood-dev`, `blood-loc`, `blood-sd`, `blood-suggest`, `blood-swift` → `bdc-*`).
   - Complete the release/install packaging cutover moved from 1a: compiler archive `bdc-<ver>-<target>.*`, archive members `bdc`/`bdc-dev` (and D4 stage/PGO names), install root `~/.bdc` / Windows `Programs/Bloody` layout, `share/bdc/`, setup action rename to `setup-bdc`, `tools/install/**`, `tools/build-*-compiler-*`, `.github/release/*`, release/windows/bench workflows, installer/release tests, and the docs/site install snippets (`docs/releasing.md`, `docs/windows-bootstrap.md`, `skills/blood/SKILL.md`, `docs/guide/packages.md`, `site/Home.tsx`). Keep the pinned `v0.0.21` seed archive member names as the old-name seed/oracle exception.
   - Update workflows, release scripts, setup action, installers, site, skills, `THIRD-PARTY-NOTICES.md`, and `site/vendor` wasm asset names/references.
   - Prefer rewriting any non-Bloody/non-Zig helpers touched here in Bloody or Zig per D12, using Zig micro tools where practical.
4. **Verification gates 1b**
   - Fresh clean-store rebuild with the cache/ABI cutoff through the seed bridge (translation updated for entry `bloody.drive.main` and renamed package paths) until Phase 4; zero undocumented stale-name hits in 1b scope besides approved exceptions (`OLD_GUIDELINES.md`, `LICENSE` copyright notice, seed/oracle artifacts).
   - Full repository parse/check; full test suites as feasible; symbol/ABI tests, gate/drift checks, editor drift tests; cold-cache behavior; inspect rename diff for accidental damage.
   - Produce the final stale-name exception report.

**Deliverables (1b):** fully renamed internal/symbol/env/store/tool surfaces, updated migration report, green 1b validation report.

## Phase 2 — Zig 0.17.1 bootstrap design

Detailed plan, including the Phase 1 closeout items that block G2: [`migration/PHASE-2-PLAN.md`](migration/PHASE-2-PLAN.md). Freeze rule (W0): from the start of W1 until G2 approval, the bootstrap closure takes no mass renames, formatting sweeps, or reorganisation; C5 and C6 close before W1 starts. The D17 seed window is one release after cutover (decided 2026-12-25). The stage-0 backend is decided (D19, plan section 9 R1): a Zig-native x86-64 emitter and Zig-native linker, no LLVM, no LLD.

1. **Confirm architecture (D7, D16)**
   - Zig stage-0 `bdc0` implements the bootstrap dialect and compiles the Bloody self-hosted compiler closure; `bdc0` builds `bdc1`, `bdc1` builds `bdc2`, and `bdc2` builds `bdc3` with the self-host fixed point `bdc2 == bdc3` (arbitrary-stage equality per D7 and plan R8). Bloody remains the production compiler.
   - Explicitly document why a full Zig compiler rewrite (option B) is not committed now; evaluate a staged path from A toward B only if it proves beneficial. Do not build two full compilers without deciding ownership of each.
   - Store stage-0 Zig source in the repository with a built `bdc0` binary; define provenance, checksum, and rebuild verification for the stored binary. Record the update/rewrite policy as the language and Zig move, including ownership of stage-0 updates.
2. **Pin the toolchain (D15)**
   - Add `build.zig` / `build.zig.zon`, a Zig 0.17.1 version pin, and a per-platform SHA-256 checksum manifest (like `seed.json`); wire CI setup and document the upgrade procedure/checklist for future Zig releases.
   - Document the trusted base: Zig 0.17.1 plus its bundled Clang/lld/libc (and host libc where required). Record OS/toolchain prerequisites and decide whether the bundled toolchain covers codegen/linking; prefer Zig micro toolchains and the bundled toolchain where practical (D12).
3. **Bootstrap dialect specification and closure reduction (D8, D13)**
   - Define the syntax/semantics subset used by the bootstrap closure from the feature inventory: packages/batches/visibility, modules/namespaces, generics/traits/impls, derive expansion and attributes, comptime evaluation, ownership/regions, effects/capabilities/services (`needs`, `provide`, layers, `extern service`), failures, closures, C FFI/ABI, intrinsics, inline asm, runtime/entry support.
   - For each feature choose: implement in Zig, pre-expand/generate in source, rewrite compiler/std source to avoid it in the bootstrap closure, or exclude (and prove it is absent). Define the explicit feature matrix.
   - Closure reduction deliverable: inventory feature weight across the 1,527-file closure, pre-expand derives/comptime, and trim effects/services/constructs with measured targets; report expected savings before implementation.
   - Write the rule that keeps compiler/std source inside the bootstrap dialect; changes outside it require updating the dialect spec and stage-0 together (D16).
4. **End-to-end spike before G2 approval (D14)**
   - Timebox a slice from source → lowering → codegen → link that produces a hello-world executable through the chosen backend; record backend/runtime findings and revise estimates/architecture before G2.
5. **Zig compiler interface and repository layout (D4, D12)**
   - Minimal CLI surface for `bdc0` (for example `bdc0 build <entry> -o <out>` plus required manifest/package resolution flags); decide whether `check` or other verbs are needed for bootstrap diagnostics.
   - Code generation strategy is decided (D19): stage-0 uses a Zig-native x86-64 emitter and Zig-native linker. Document special handling for intrinsics, inline asm (native encoder for the used subset), C symbols, TLS, and runtime symbols.
   - Define layout for Zig source, stored `bdc0` binary, build steps, tests/fixtures, and generated artifacts; use stage names `bdc0`/`bdc1`/`bdc2`/`bdc-b` and complete compilers `bdc`/`bdc-dev` (D4).
   - Prefer Bloody for new non-bootstrap implementation code where possible, otherwise Zig; no other outside implementation languages (D12).
6. **Verification contract (D18)**
   - Define stage equality checks (including whether equality is byte-identical or semantic and under which pinned environment), smoke programs, full compiler test-suite runs, deterministic build settings, and a clean-environment reproduction test.
   - Define quantitative/checkable exit criteria for every Phase 3 slice (closure parse/check coverage, diff parity, targeted tests, smoke programs); G3 uses them.
   - Establish the test oracle: existing compiler behavior and test suite with known intentional differences listed; include the bounded seed oracle lane per D17.

**Deliverables:** approved architecture decision record, bootstrap dialect spec, Zig build skeleton with pinned/checksummed toolchain and stored-binary plan, feature matrix, closure-reduction report, end-to-end spike report, and verification plan with per-slice exit criteria.

**Tracking (plan package numbers).** G2 is checked against [`migration/PHASE-2-PLAN.md`](migration/PHASE-2-PLAN.md) section 8. The status column is a working record, not a gate decision.

| Package | Status | Where |
|---|---|---|
| C1 `compiler-tests` on the standard runner | Done (run `ps_drlhl0hlx0`) | [`migration/PHASE-1B-REPORT.md`](migration/PHASE-1B-REPORT.md) |
| C4 audits in CI | Done (`migration-audit` green on PR #6 and on `main` run `ps_nw8tgznlxs`) | `.depot/workflows/ci.yml`, `migration-audit` |
| W0 freeze rule and this tracking table | Done | [`migration/PHASE-2-PLAN.md`](migration/PHASE-2-PLAN.md) section 5 |
| W2 toolchain pin | Done; `zig-toolchain` green in `stage0.yml` | `build.zig`, `bootstrap/zig-toolchain.json`, `bootstrap/TRUST.md` |
| W3 end-to-end spike | Done; `spike` green in run `ps_059flj1750` | [`migration/PHASE-2-SPIKE.md`](migration/PHASE-2-SPIKE.md), `bootstrap/spike/` |
| C8 `bdc-final` built twice from one commit, byte-identical | Done (run `wqt2sp6bfh`) | [`migration/PHASE-1B-REPORT.md`](migration/PHASE-1B-REPORT.md) |
| C6 `blood` residue classified; `audit 1b` enforces it | Done (enforced by `migration-audit`; the three test fixes passed in run `wgf85lpdg4`, compiler-tests `tm9phqc776`) | [`migration/PHASE-1-RESIDUE.md`](migration/PHASE-1-RESIDUE.md) |
| C5 variant rename and its hash and cache check | Done (renamed in `3f1691dd`; check in [`migration/PHASE-1B-REPORT.md`](migration/PHASE-1B-REPORT.md)) | plan section 2 |
| C2 tool releases through the bridge | Done (Depot `xgmmdj7sd4`; GitHub `51921096110`) | [`migration/PHASE-1B-REPORT.md`](migration/PHASE-1B-REPORT.md) |
| C3 1a finish suites on the PR head's `bdc-final` | Open: `main` baseline `61tkrk0m11`; head runs pending or failed | [`migration/PHASE-2-EXECUTION-SUMMARY.md`](migration/PHASE-2-EXECUTION-SUMMARY.md) |
| W1, W1a, W4 to W10 | Open | plan section 5 |

## Phase 3 — Implement the Zig bootstrap compiler

Implement in thin vertical slices, each with a runnable gate. Do not wait for full feature parity to start compiling real closure files. Each slice is gated by the exit criteria defined in the Phase 2 verification plan (D18).

1. **Skeleton and loader**
   - `zig build` produces a runnable `bdc0` diagnostics stub; parse manifests (`Package`, `Workspace`) using `package.bd`/`workspace.bd`, members, batches/globs, package roots, and the bootstrap closure file graph.
2. **Lexer and parser**
   - Parse the entire closure and produce spans/AST; add malformed-input tests and ensure full-closure parse coverage before deep checking.
3. **Name resolution and module graph**
   - Namespaces, imports/visibility, generics/traits/impls, prelude/std bindings, compiler trust/realm rules needed to compile the compiler.
4. **Type and layout checking**
   - Types, layouts, ABI classification, operators, pattern matching, failure types, closures, calls, intrinsics declarations, C FFI, attributes.
5. **Ownership and effects**
   - Ownership/borrow/region checks, capability and service/effect resolution (`needs`/`provide`/layers/extern services), exhaustive/totality/CFG rules required by the closure.
6. **Derives and comptime**
   - Compile-time evaluator and derive expansion sufficient for the closure's `@derive` uses (and any other compile-time execution), accounting for pre-expanded source from D13; differential tests against the existing compiler's generated IR/AST where practical.
7. **Lowering, codegen, runtime and linking**
   - Lower checked code to BIR-equivalent form, emit code for the chosen host backend, link with runtime/std artifacts; cover C ABI, TLS, inline asm/intrinsics, entry points, and runtime helpers. Start with a minimal executable, then grow to the compiler binary.
8. **Compile the closure**
   - Drive `bdc0` over the staged bootstrap workspace until it produces a working `bdc1` on Linux x86-64.
   - Use failing closure compilation diagnostics as the backlog; add focused Zig unit/integration tests for each fixed feature and semantic corner.
9. **Self-host proof and testing**
   - `bdc0` builds Bloody compiler `bdc1`; `bdc1` builds `bdc2` and `bdc2` builds `bdc3` using the Bloody-written Zig backend (R6–R8); verify `bdc2 == bdc3` equality (or the named semantic fallback in the verification plan) and run compiler/tooling test suites on the produced compiler; produce the `bdc-b` bootstrap-profile build.
   - Verify deterministic clean rebuilds, cold cache behavior, unsupported-syntax diagnostics, and that the stored `bdc0` binary matches the source build.
10. **Expand targets and hardening**
    - Add other host targets per D8, CI lanes, fuzzing/regression corpora, and performance/resource bounds sufficient for routine compiler rebuilds.
    - Keep stage-0 source, stored binary, and bootstrap dialect updated as the language and Zig move, using the documented upgrade checklist and update gates (D16).

**Deliverables:** Zig stage-0 compiler `bdc0` at the chosen scope, stage-labeled builds, self-host equality gates, CI lanes, documented supported subset/platforms.

## Phase 4 — Cutover and cleanup

1. Replace seed download/bootstrap glue (`.github/release/seed.json`, `.github/release/seed.sh`, `tools/stage-bootstrap-ws.sh` role, pinned seed lines in skills/docs/workflows) with `zig build` / `bdc0` / `bdc`-driven bootstrap. Keep only the test-only differential oracle lane from D17, for the bounded window (default: 2 releases after cutover), then remove the re-hosted seed archive and all remaining seed references.
2. Update release packaging, installers, setup actions, toolchain management, docs/releasing, docs/compiler-workflow, site, skills, and editor docs for Bloody/`bdc`/`.bd`; use stage names `bdc0`/`bdc1`/`bdc2`/`bdc-b` and complete compilers `bdc`/`bdc-dev` (D4, D16).
3. Remove obsolete upstream-specific workflows, release scripts, external repo references, old seed pins, old caches, and temporary migration scripts. Audit remaining first-party code against the language policy (D12): port/rewrite non-Bloody/non-Zig implementation code to Bloody or Zig (except platform-required formats), using Zig micro toolchains where practical.
4. Rewrite or replace remaining old technical docs/skills as needed (D10); keep `OLD_GUIDELINES.md` as historical archive.
5. Final sweep for stale `.blood`/`blood`/`Blood` references within the agreed exception list.
6. Acceptance gate:
   - Fresh checkout with Zig 0.17.1 + documented host prerequisites builds `bdc` and the Bloody compiler with no prebuilt Blood seed binary.
   - Stage equality (`bdc0 → bdc1 → bdc2`) and the `bdc-b` bootstrap-profile build pass, along with test/drift gates.
   - Repository documentation and metadata describe only the new identity.
   - First-party implementation code follows the Bloody-or-Zig policy with documented exceptions (platform-required formats).

## Validation gates

| Gate | Checks |
|---|---|
| G0 (prep) | Fresh Git history, archived guidelines, license updated, roadmap decisions recorded |
| G1a (user-facing rename) | Zero undocumented stale names in 1a scope; manifests/globs/extension logic updated; full parse/check; clean-store rebuild through the seed bridge; migration report |
| G1b (internal cutover) | Namespace/package/entry/runtime symbols/env/store/tools/URLs renamed; cache/ABI cutoff clean-store rebuild; zero stale hits in 1b scope except approved exceptions; full tests/symbol/gate checks |
| G2 (Zig design) | Architecture decision, bootstrap dialect spec, toolchain pin + trusted base, feature matrix, closure-reduction report, end-to-end spike report, and verification plan with per-slice criteria approved |
| G3 (Zig slice gates) | Each slice meets the quantitative/checkable exit criteria from the Phase 2 verification plan and compares against known behavior |
| G4 (self-host) | `bdc0` builds `bdc1`; `bdc1` builds `bdc2` and `bdc2` builds `bdc3` with the Bloody-written Zig backend (R6–R8); `bdc2 == bdc3` equality (or the W7 named semantic fallback) and compiler test suite pass; `bdc-b` bootstrap-profile build exists |
| G5 (cutover) | Clean-environment seed-free build, release/install smoke tests, stale-name sweep, language-policy audit |

## Risks and mitigations

- **Zig bootstrap is a second compiler implementation.** Biggest risks: scope creep, semantic drift, and dual maintenance as the language and Zig move. Mitigate with an explicit versioned bootstrap dialect spec updated deliberately with stage-0 (D16), closure reduction/pre-expansion (D13), stage-0 feature cut (D9), existing test suite as oracle, stage-0 source + binary in repo with update gates/ownership, and the Phase 2 spike (D14).
- **Complex features dominate the bootstrap.** `@derive` (3,645 sites in compiler), comptime, ownership, effects/services, C ABI/intrinsics/asm, and runtime support are the long poles. Closure reduction with measured targets is an explicit Phase 2 deliverable (D13), not only a mitigation.
- **Rename drift across thousands of files.** Use scripted transforms, the 1a/1b split, inventory/stale-name gates, hardcoded length/suffix fixes, cache clearing, and regeneration instead of manually edited generated artifacts.
- **Staged-workspace seed bridge drift.** The old-name translation can diverge from real manifests/layout. Keep it minimal, tested, limited to Phase 1/1b, and remove it in Phase 4.
- **ABI/cache/symbol cutover.** Phase 1b renames internal namespace/runtime symbols with a planned cutoff; invalidate old stores/object caches deterministically and verify fixed C/ABI symbols and codegen labels.
- **Zig upgrade churn.** Pin 0.17.1 with per-platform SHA-256 and a documented TCB/upgrade checklist; isolate the Zig bootstrap build and tests so each Zig upgrade is a reviewable change; expect stage-0 updates/rewrites as Zig moves (D15, D16).
- **Old infrastructure coupling.** Many scripts/workflows assume `blood`, `.blood`, seed binaries, and upstream repos. Re-host the seed before Phase 1; Phase 1a/1b/4 inventory and rewrite/delete them deliberately, and audit remaining non-Bloody/non-Zig code per D12.
- **Bounded seed oracle dependency.** The test-only seed oracle lane has a default endpoint of 2 releases after cutover; track the removal so the old binary does not linger indefinitely (D17).

## Resolved review items

- [x] Decide D1–D10 and record decisions (date 2026-12-23, owner iResolved / maintainer) — resolved in the Decisions table; added D11–D18 for interview follow-ups.
- [x] Confirm whether "bootstrap in Zig" is option A (stage-0 compiler), option B (full compiler rewrite), or a staged path from A toward B — option A; Bloody remains self-hosted; evaluate a staged path toward B only if it later proves beneficial (D7).
- [x] Confirm initial supported host platform(s) and whether stage-0 must be portable or only build on the development host first — Linux x86-64 first (development host); Linux arm64, macOS arm64, Windows x86-64 later as needed (D8).
- [x] Confirm whether hidden directories/env vars/namespace/runtime symbols are renamed in Phase 1 or deferred — renamed in Phase 1b before Phase 2, with cache/ABI cutoff (D1, D3, D11).
- [x] Confirm policy for old docs/skills/examples/editor grammar and external mirror references — docs/skills updated in place (D10); local editor configs updated and external `tree-sitter-blood` mirror references removed (D5); examples updated in Phase 1a.
- [x] Confirm seed bridge and old-name exceptions — re-host pinned `v0.0.21` seed under new repo; staged-workspace translation for Phase 1; bounded test-only oracle window (D11, D17).
- [x] Confirm closure reduction, end-to-end spike, toolchain trust, stage naming, and slice criteria — D4, D13, D14, D15, D18.
- [x] Complete Phase 1 preflight — seed re-hosted at `awfixer/bloody` `v0.0.21` and `seed.sh` repointed; legacy-name seed bridge implemented and tested; mapping spec and migration tooling added under `migration/`; pre-rename baseline verified (2026-12-23).

**Follow-up parameters:** the exact oracle removal release count (default: 2 releases after cutover) is confirmed during Phase 4; the exact per-token replacement map is in [`migration/MAPPING.md`](migration/MAPPING.md).
