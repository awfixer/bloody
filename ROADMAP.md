# Bloody Migration Roadmap

**Status:** Draft for review and iteration. No migration work has been executed beyond repository preparation.

**Archive of removed pre-migration guidelines:** [`OLD_GUIDELINES.md`](OLD_GUIDELINES.md)

## Destination

This repository becomes **Bloody** (formerly Blood), with:

- **CLI:** `bdc` (formerly `blood`)
- **Source extension:** `.bd` (formerly `.blood`)
- **Language name:** Bloody (formerly Blood)
- **Compiler bootstrap:** written in **Zig 0.17.1**, upgraded deliberately when a new Zig release is chosen, with no dependency on a prebuilt Blood compiler binary as the source of truth

We are not contributing upstream. Backward compatibility with the old names, seed binaries, release channels, or external repositories is not a requirement unless this roadmap explicitly keeps a compatibility step for migration safety.

## Baseline before migration

Repository snapshot at the start of this plan:

- 7,341 tracked files; 6,003 `.blood` files (~82% of the tree), including 181 `package.blood`, 10 `workspace.blood`, 3,642 production files, and 2,361 tests/specs.
- Production bootstrap closure: ~1,527 files / ~935,000 lines across `compiler/` (1,099 files, 666,820 lines), `std/` (376 files, 243,958 lines), and `pkg/core`, `pkg/binfmt`, `pkg/diff`, `pkg/verify` (52 files, ~24,284 lines).
- Compiler production source uses the language broadly: ~24,000 functions, 1,619 `pub struct` definitions, 3,645 `@derive` uses, 15,471 `match` expressions, 4,247 `needs`, 3,468 `provide`, 766 `comptime` sites, 88 `@intrinsic`, 675 `@llvm`, 331 `asm` sites, and 134 `extern service` declarations.
- Rename surface: ~4,584 `.blood` mentions in non-source files, ~20,500 fixture path mentions in tests, ~84 production extension-logic sites, 89 manifests with `*.blood` globs, ~233,000 lowercase `blood` tokens (dominated by the compiler's `blood.*` namespace in 1,785 files), ~8,871 `BLOOD_*` environment-variable references, ~2,912 capitalized `Blood` occurrences, and 48 non-source files with `blood` in their filename.
- Current bootstrap: no source-level bootstrap compiler exists in the repository. CI downloads a prebuilt seed compiler pinned in `.github/release/seed.json` (`v0.0.21`), verifies its SHA-256, and uses the seed to build `blood.drive.main` from the staged bootstrap closure.

## Scope decisions to resolve before execution

These are review questions, not settled choices. Each should be decided before its dependent phase starts.

| ID | Decision | Options / notes | Blocks |
|---|---|---|---|
| D1 | How deep does the `blood` → `bloody` / `bdc` rename go? | User-facing names (`bdc`, `.bd`, Bloody) are fixed. Decide separately for internal identifiers: `namespace blood.*`, package name `"blood"`, entry `blood.drive.main`, `blood_core`, runtime/codegen symbols (`__blood_*`, `@blood$$`), `BLOOD_*` env vars, hidden `.blood/` store dirs, `~/.blood`, `blood-lang.org`, `anomalyco/blood`, tool names (`blood-dev`, `blood-loc`, `blood-sd`, `blood-suggest`, `blood-swift`, etc.). | Phase 1 |
| D2 | Do manifests change extension too? | Proposed: `package.blood` → `package.bd`, `workspace.blood` → `workspace.bd`; update all manifest loading, discovery caches, gates, and `tools/kaizen-check` rules. | Phase 1 |
| D3 | What happens to hidden store/cache directories and env vars? | Candidates: `.blood/` → `.bd/` or `.bdc/`; `.blood-db/` → `.bd-db/` or `.bdc-db/`; `~/.blood` and `~/.cache/blood`; `BLOOD_*` → `BDC_*` (or keep `BLOOD_*` during Phase 1). | Phase 1 |
| D4 | What is the dev binary name and release asset layout? | Proposed: `bdc` and `bdc-dev` (or `bdc-dev` only if a dev variant remains); release archives named for `bdc`; remove old `blood`/`blood-dev` naming. | Phase 1 / Phase 4 |
| D5 | How are editor grammar/config artifacts handled? | Update local tree-sitter/TextMate/Zed/nvim configs to `.bd` and `source.bloody` / language id `bloody`; regenerate local parser queries; decide whether external `tree-sitter-blood` mirror references are deleted. | Phase 1 |
| D6 | Which old project infrastructure stays, is rewritten, or is removed? | GitHub Actions workflows, release scripts, seed scripts, installers, setup action, site, skills, docs/guides, package-local guides. Current old guidelines and community files are already archived in `OLD_GUIDELINES.md` and removed. | Phase 1 / Phase 4 |
| D7 | What exactly is "bootstrap in Zig"? | (A) Zig stage-0 compiler that compiles Bloody compiler source and replaces the prebuilt seed (**recommended if the goal is seed-free rebuilds**; large effort; freeze a bootstrap dialect); (B) rewrite the compiler itself in Zig (largest one-time port; eliminates dual compiler maintenance); (C) Zig build/CI harness only (small; still requires a Bloody compiler binary to build Bloody code; does not remove seed dependence). | Phase 2 |
| D8 | What is the bootstrap dialect and target matrix? | Freeze the language subset used by `compiler/` + `std/` + bootstrap deps; choose whether to implement current constructs (derives/comptime/ownership/effects) or first refactor compiler source/pre-expand derives to reduce the subset. Choose host targets: Linux x86-64 first, then Linux arm64 / macOS arm64 / Windows x86-64 as needed. | Phase 2 |
| D9 | Which compiler features must the Zig stage-0 implement vs. defer? | Stage-0 can omit product features (LSP, lint, incremental query store, package CLI, rich diagnostics, test runner, sanitizers, debug info, multi-target optimization). It must implement every semantic feature exercised by the source it compiles. Define an explicit feature matrix. | Phase 2 |
| D10 | What happens to old technical documentation and skills? | Keep as migration reference until replaced, or fold into new Bloody docs. Note `docs/guide/examples.bd` and `docs/package.blood` participate in existing CI/workspace machinery. | Phase 1 / Phase 4 |

## Phase 0 — Repository preparation (done)

- [x] Archive pre-migration guidelines and community files into `OLD_GUIDELINES.md`.
- [x] Remove archived root and package-local guidelines, code of conduct, security policy, and contribution/issue templates.
- [x] Add `Copyright (c) 2026 iResolved, LLC` to `LICENSE` while retaining the original MIT license text and copyright notice.
- [x] Remove previous Git history, tags, branches, and remotes; re-initialize Git with a fresh initial commit.
- [x] Start this roadmap document.

**Gate:** clean fresh-history repository containing the codebase, license, old-guidelines archive, and this draft roadmap.

## Phase 1 — Mechanical rename (`.blood` → `.bd`, `blood` → `bdc`, Blood → Bloody)

Mechanical and script-friendly, but broad. Treat it as a standalone migration before touching the bootstrap so failures are attributable.

1. **Inventory and mapping spec**
   - Record each token/path pattern and its replacement from decisions D1–D6.
   - Separate source extension from manifest names, hidden store dirs, env vars, CLI binary, language display name, internal namespace, runtime symbols, repo/tool names, and prose.
   - Keep the scripts deterministic and checked in (for example under a `migration/` directory) until the migration lands.
2. **File and path renames**
   - Rename `.blood` source/test/spec/bench/docs files and manifest files.
   - Rename paths containing `blood` where in scope (`skills/blood`, `editors/zed/languages/blood`, `apps/blood-*`, `tools/blood-*`, `bench/blood-test`, etc.) according to D1/D6.
   - Use `git mv` where practical to preserve rename detection.
3. **Compiler and tooling correctness fixes**
   - Update extension logic sites (suffix checks, `package.bd`/`workspace.bd` protection rules, test-file naming conventions `_tests.bd`, `_test.bd`, `_spec.bd`, `_bench.bd`, `tests.bd`, `_fixtures.bd`).
   - Fix hardcoded length assumptions tied to `.blood` being 6 characters (known sites: `compiler/bir/symbol_id.blood`, `compiler/drive/cli/resolve.blood`, `apps/bdev/gates/shape.blood`; audit for more).
   - Update generated-output suffix conventions such as `.pb.blood` / `.grpc.blood`, file-type maps in tools (`apps/bgrep`, `apps/bbat`, `apps/blood-loc`, etc.), and manifest batch globs.
   - Update `tools/kaizen-check`, `apps/bdev` gates, drift tests, docs-budget/ratchet tables, and CI path filters.
4. **CLI and language name surfaces**
   - `DRIVE_CLI_NAME` and `--version`/help/diagnostic prefixes; binary/install paths; PGO/dev names.
   - Environment variables and hidden directories per D1/D3; cache/store format markers and binary headers only as needed; clear stale caches after cutover.
   - Display strings, docs, editor language IDs/scopes, tree-sitter config, and site references per D5/D6.
5. **Native/FFI/runtime symbol surfaces (if in D1 scope)**
   - Rename compiler namespace/package/entry and codegen/runtime symbols only with a planned cache/ABI cutoff; update export allowlists, blame section names, BIR labels, and symbol tests.
   - If internal names stay `blood` for stability, record that explicitly as a deferral to Phase 4 or permanent exception.
6. **Test fixtures and docs**
   - Rewrite test fixture paths and inline examples to `.bd`/`bdc`/Bloody.
   - Regenerate derived artifacts and guides from source rather than hand-editing generated files.
7. **Verification gates**
   - Fresh clean-store rebuild using the current self-hosted compiler chain (or the existing seed until Phase 4) with zero `.blood`/stale-name hits in scoped surfaces.
   - Full repository parse/check; focused and full test suites as feasible; drift tests, `blood-style`/gate checks, editor drift tests; inspect rename diff for accidental prose/identifier damage.
   - Produce a stale-name exception report for anything intentionally deferred.

**Deliverables:** checked-in migration scripts/decisions, renamed tree, updated manifests/gates/CI/editors/docs, green validation report.

## Phase 2 — Zig 0.17.1 bootstrap design

1. **Confirm architecture (D7)**
   - Preferred path for seed-free rebuilds: a Zig stage-0 compiler implementing a frozen bootstrap dialect that compiles the Bloody self-hosted compiler closure; then the Bloody compiler builds itself for later stages (`zig stage0 → B1 → B2` arbitrary-stage equality).
   - Explicitly document why a full Zig compiler rewrite (option B) is or is not in scope; do not accidentally build two full compilers without deciding ownership of each.
2. **Pin the toolchain**
   - Add `build.zig` / `build.zig.zon` and a version pin for Zig 0.17.1 (and CI setup), with a documented upgrade procedure for future Zig releases.
   - Record OS/toolchain prerequisites (Clang/LLVM/linker/libc needs) and decide whether Zig's bundled toolchain can cover codegen/linking.
3. **Bootstrap dialect specification**
   - Define syntax/semantics subset used by the bootstrap closure based on the feature inventory: packages/batches/visibility, modules/namespaces, generics/traits/impls, derive expansion and attributes, comptime evaluation, ownership/regions, effects/capabilities/services (`needs`, `provide`, layers, `extern service`), failures, closures, C FFI/ABI, intrinsics, inline asm, runtime/entry support.
   - For each feature choose: implement in Zig, pre-expand/generate in source, rewrite compiler/std source to avoid it in bootstrap closure, or exclude (and prove it is not in the closure).
   - Write the rule that keeps compiler/std source inside the bootstrap dialect; changes outside it are allowed only after the Zig bootstrap is updated.
4. **Zig compiler interface and repository layout**
   - Minimal CLI surface for the stage-0 (for example `bdc build <entry> -o <out>` plus required manifest/package resolution flags); decide whether `check` or other verbs are needed for bootstrap diagnostics.
   - Decide code generation strategy: emit LLVM IR and call Clang (port/reuse existing lowering model), emit C and use Zig's C toolchain, or another backend. Document which language constructs/ABI edges require special handling (intrinsics, inline asm, C symbols, TLS, runtime symbols).
   - Define layout for Zig sources, build steps, tests/fixtures, and generated artifacts.
5. **Verification contract**
   - Define stage equality checks, smoke programs, full compiler test-suite runs, deterministic build settings, and a clean-environment reproduction test.
   - Establish the test oracle: existing compiler behavior and test suite, with known intentional differences listed.

**Deliverables:** approved architecture decision record, bootstrap dialect spec, Zig build skeleton with pinned toolchain, feature matrix, and verification plan.

## Phase 3 — Implement the Zig bootstrap compiler

Implement in thin vertical slices, each with a runnable gate. Do not wait for full feature parity to start compiling real closure files.

1. **Skeleton and loader**
   - `zig build` produces a runnable diagnostics stub; parse manifests (`Package`, `Workspace`), members, batches/globs, package roots, and the bootstrap closure file graph.
2. **Lexer and parser**
   - Parse the entire closure and produce spans/AST; add malformed-input tests and ensure full-closure parse coverage before deep checking.
3. **Name resolution and module graph**
   - Namespaces, imports/visibility, generics/traits/impls, prelude/std bindings, compiler trust/realm rules needed to compile the compiler.
4. **Type and layout checking**
   - Types, layouts, ABI classification, operators, pattern matching, failure types, closures, calls, intrinsics declarations, C FFI, attributes.
5. **Ownership and effects**
   - Ownership/borrow/region checks, capability and service/effect resolution (`needs`/`provide`/layers/extern services), exhaustive/totality/CFG rules required by the closure.
6. **Derives and comptime**
   - Compile-time evaluator and derive expansion sufficient for the closure's `@derive` uses (and any other compile-time execution); differential tests against the existing compiler's generated IR/AST where practical.
7. **Lowering, codegen, runtime and linking**
   - Lower checked code to BIR-equivalent form, emit code for the chosen host backend, link with runtime/std artifacts; cover C ABI, TLS, inline asm/intrinsics, entry points, and runtime helpers. Start with a minimal executable, then grow to the compiler binary.
8. **Compile the closure**
   - Drive stage-0 over the staged bootstrap workspace until it produces a working `bdc` B1 on the host target.
   - Use failing closure compilation diagnostics as the backlog; add focused Zig unit/integration tests for each fixed feature and semantic corner.
9. **Self-host proof and testing**
   - Zig stage-0 builds Bloody compiler B1; B1 builds B2; verify equality/semantic equivalence and run compiler/tooling test suites on the produced compiler.
   - Verify deterministic clean rebuilds, cold cache behavior, and diagnostic behavior for unsupported syntax.
10. **Expand targets and hardening**
    - Add other host targets per D8, CI lanes, fuzzing/regression corpora, and performance/resource bounds sufficient for routine compiler rebuilds.

**Deliverables:** Zig stage-0 compiler at the chosen scope, self-host equality gates, CI lanes, documented supported subset/platforms.

## Phase 4 — Cutover and cleanup

1. Replace seed download/bootstrap glue (`.github/release/seed.json`, `.github/release/seed.sh`, `tools/stage-bootstrap-ws.sh` role, pinned seed lines in skills/docs/workflows) with `zig build` / `bdc`-driven bootstrap.
2. Update release packaging, installers, setup actions, toolchain management, docs/releasing, docs/compiler-workflow, site, skills, and editor docs for Bloody/BDC/.bd.
3. Remove obsolete upstream-specific workflows, release scripts, external repo references, old seed pins, old caches, and any temporary migration scripts that are no longer needed.
4. Rewrite or replace remaining old technical docs/skills as needed; keep `OLD_GUIDELINES.md` as historical archive unless a later review decides to delete it.
5. Final sweep for stale `.blood`/`blood`/`Blood` references within the agreed exception list.
6. Acceptance gate:
   - Fresh checkout with Zig 0.17.1 + documented host prerequisites builds `bdc` and the Bloody compiler with no prebuilt Blood seed binary.
   - Stage equality (`zig stage0 → B1 → B2`) and test/drift gates pass.
   - Repository documentation and metadata describe only the new identity.

## Validation gates

| Gate | Checks |
|---|---|
| G0 (prep) | Fresh Git history, archived guidelines, license updated, draft roadmap present |
| G1 (rename) | Zero undocumented stale names; manifests/globs/extension logic updated; full parse/check; renames tested on clean store |
| G2 (Zig design) | Architecture decision, bootstrap dialect spec, toolchain pin, feature matrix approved |
| G3 (Zig slice gates) | Each slice compiles/tests its targeted closure subset and compares against known behavior |
| G4 (self-host) | Zig stage0 builds B1; B1 builds B2; equality and compiler test suite pass |
| G5 (cutover) | Clean-environment seed-free build, release/install smoke tests, stale-name sweep |

## Risks and mitigations

- **Zig bootstrap is a second compiler implementation.** Biggest risk: scope creep and semantic drift. Mitigate with a frozen bootstrap dialect, stage-0 feature cut, existing test suite as oracle, and explicit dual-maintenance ownership.
- **Complex features dominate the bootstrap.** `@derive` (3,645 sites in compiler), comptime, ownership, effects/services, C ABI/intrinsics/asm, and runtime support are the long poles. Inventory early; consider pre-expanding or refactoring compiler/std source to reduce the Zig subset before implementing broad support.
- **Rename drift across thousands of files.** Use scripted transforms plus inventory/stale-name gates, fix hardcoded length/suffix assumptions, clear caches, and avoid manually edited generated artifacts.
- **ABI/cache/symbol cutover.** If internal namespace/runtime symbols are renamed, invalidate old stores/object caches deterministically and verify fixed C/ABI symbols and codegen labels.
- **Zig upgrade churn.** Pin 0.17.1; keep the Zig bootstrap build and tests isolated so each Zig upgrade is a reviewable porting change; document the upgrade checklist.
- **Old infrastructure coupling.** Many scripts/workflows assume `blood`, `.blood`, seed binaries, and upstream repos. Phase 1/4 must inventory and replace or delete them deliberately; don't leave half-renamed automation.

## Open review items

- [ ] Decide D1–D10 and record decisions (with date and owner) in this file or linked ADRs.
- [ ] Confirm whether "bootstrap in Zig" is option A (stage-0 compiler), option B (full compiler rewrite), or a staged path from A toward B.
- [ ] Confirm initial supported host platform(s) and whether stage-0 must be portable or only build on the development host first.
- [ ] Confirm whether hidden directories/env vars/namespace/runtime symbols are renamed in Phase 1 or deferred.
- [ ] Confirm policy for old docs/skills/examples/editor grammar and external mirror references.
