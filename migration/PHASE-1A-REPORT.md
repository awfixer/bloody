# Phase 1a validation and stale-name report

Status: Phase 1a user-facing rename executed on branch `main`.

This report records the Phase 1a execution, validation gates, and the remaining
old-name surfaces that are deliberately deferred to Phase 1b or Phase 4 (or kept
as migration exceptions) per `ROADMAP.md` and `MAPPING.md`.

## What landed

1. **Mechanical core** (`bloody-migrate.zig apply 1a`):
   - 6,013 path renames (`.blood` sources/tests/specs/benches/docs/manifests to
     `.bd`, editor language paths, docs pages/assets) with empty editor
     directories removed.
   - 2,408 files rewritten by the deterministic 1a rules (manifests,
     extension references, CLI command tokens, editor metadata, docs display).
   - Fixed the migration tool's editor prefix rules (`queries/blood`,
     `TSInstall blood`, `parser_config.blood`, `parsers").blood`) to be
     idempotent and added a unit test for repeated application.
   - Removed the now-empty `editors/zed/languages/blood` directory.
   - Repaired mechanical false positives where a `.blood` member access
     (struct field or method such as `s.blood`, `opts.blood`, `ctx.blood`,
     `dl.blood`, `id.blood()`) was treated as a file extension and rewritten to
     `.bd`, plus suffix-length assumptions left over from the 6-byte `.blood`
     extension (`_tests.bd`, `/package.bd`, `/workspace.bd`, and bare file
     stems).
2. **Manual review completed**:
   - Extension logic: suffix lengths/checks updated for `.bd` in
     `compiler/bir/symbol_id.bd`, `compiler/drive/cli/resolve.bd`,
     `compiler/drive_core/workspace/manifest.bd`, `apps/bdev/gates/shape.bd`,
     `tools/kaizen-check`, and every extension-matching script/gate reviewed.
     File-type maps (`apps/bbat`, `apps/bdev/bench/cli/corpus.bd`,
     `bench/scheduler-eval/runner/build.bd`), discovery/walk comments and error
     messages, and test fixtures updated to `.bd`.
   - CLI/display: `DRIVE_CLI_NAME` remains `bdc`; hardcoded `usage: bdc`,
     help/retired-verb hints, `bdc load`/`bdc edit`/`bdc daemon` messages, guide
     titles (`Bloody guide`, `Bloody std`), scaffold/refusal strings, update
     notices, and runtime CLI tests updated.
   - Docs/prose/examples: markdown code fences moved to `bd`; docs/guide/
     skills prose and examples updated to Bloody/`bdc`/`.bd` (including
     `docs/guide/examples.bd`, `docs/guide/testing.md`, `skills/blood`
     examples/references, and generated `errors.md`).
   - Editors (D5): local configs use `.bd`, `source.bloody`, language id
     `bloody`; external `tree-sitter-blood` mirror references removed from
     `editors/zed/extension.toml`, `editors/nvim/README.md`,
     `editors/README.md`, `.gitignore`, and tree-sitter metadata; the external
     mirror sync workflow was deleted. The Zed grammar entry points at the new
     repository's `editors/tree-sitter` directory.
   - CI/gates: `.github/workflows/ci.yml` path filters use `.bd`/`package.bd`/
     `workspace.bd`, dead `README.md`/`AGENTS.md` entries removed; seed-vs-new
     compiler invocations repaired for the staged seed bridge; crypto workflows
     build a Stage-1 compiler through the bridge before running on `.bd`
     sources. `tools/kaizen-check`, `tools/kaizen-check-test.sh`,
     `tools/lint-ratchet.sh`, `tools/ci-select-compiler-tests*.sh`,
     `tools/win-release-smoke.sh`, `apps/bdev/gates/{docs,shape,compat,symbol}.bd`,
     `apps/bdev/ci/pkg_runner.bd` (`.bd:` source-location marker), and
     `pkg/{http,watch}/refusals/check.sh` updated.
   - Site display: visible `Blood` strings in non-vendored site sources and
     metadata updated to `Bloody`; `watch.ts` recognizes `.bd`.
   - Release/install compatibility: expected compiler `--version` prefix
     checks in release/smoke/install tests updated to `bdc` (the new compiler's
     `DRIVE_CLI_NAME`); installer/release archive member/archive renaming is
     tracked below as deferred per the approved 1b manual-review list.

## Validation

Commands run from repository root unless noted:

- `zig test migration/bloody-migrate.zig` — all 5 tests passed.
- `sh migration/bloody-migrate-test.sh` — 1a/1b fixture integration test PASS.
- `zig run -O ReleaseSafe migration/bloody-migrate.zig -- audit 1a` — clean
  (0 path changes, 0 content-changed files).
- `sh tools/stage-bootstrap-ws-test.sh` — PASS (identity, legacy translation,
  delimiter handling, ambiguous/missing manifest refusals).
- `sh tools/install/install_sh_test.sh` — 34/34 PASS.
- `sh tools/check-release-tarball-test.sh` — 167/167 controls behaved
  (1 skipped: no Windows `clang`/`lld-link` toolchain on this host).
- `sh tools/stage-compiler-share-test.sh` — PASS.
- `sh tools/ci-select-compiler-tests-test.sh` — 224 passed, 0 failed.
- `sh tools/kaizen-check-test.sh` — 402 passed, 0 failed.
- `sh tools/kaizen-check` — exit 0 (all hard gates pass; docs drift 28 pages
  clean after regenerating `compiler/drive/guide_data.bd`).
- Fresh seed-bridge compiler build (`tools/stage-bootstrap-ws.sh` → pinned
  `v0.0.21` seed → `/tmp/opencode/bdc-new`): succeeded, reporting
  `bdc 0.0.21 (#f5f3d4b4, store vintage #84dcf744)`.
- Built `bdev` with the new compiler and regenerated
  `compiler/drive/guide_data.bd` via `bdev gen-guide --out`.
- New compiler repo check: `bdc-new check --db … .` — `ok: check` (exit 0).
- Focused compiler tests (`cli_tests`, `cli/new_tests`, `skill_drift_tests`,
  `read_tests`, and profile `asm_diff`/`compare`/`measure`/`render` tests):
  202/204 passed on the first run; both failures were fixed in follow-up
  commits (`std_store_exe_suffix` accepts the `bdc-` development binary
  prefix, and the skill-drift README assertion matches the rewritten README).
  `skill_drift_tests` now passes in full; `cli_tests` passes 58 cases and its
  remaining filesystem test fails only because this NixOS host has no
  `/bin/ln` (the test shells out to `/bin/ln` directly, unrelated to the
  rename).
- Tool test batch:
  - `compiler/drive/read/map_tests.bd` initially exposed one more accidental
    rename (`foo.r#blood` normalized symbol expectation was rewritten to
    `foo.bd`); restored to `foo.blood` and rerun: 18 passed, 0 failed.
  - `apps/blood-tools/blood_tools_tests.bd`: 57/63 passed; the 6 failures are
    host-specific (the tests hardcode `PATH=...:/usr/bin:/bin` and
    `/bin/ln`/`/bin/echo`, which do not exist on this NixOS host, so shim
    fallback/real-tool discovery is disabled).
  - Standalone tool packages (`tools/binsec`, `tools/blood-suggest`,
    `tools/blood-swift`, `tools/ctgrind`) declare their own workspaces without
    `std`, so the root `bdc test` refuses those targets as unknown; their
    sources are covered by the Phase 1a mechanical/manual review and member
    repair, not by this host's standalone test invocation.

## Approved exceptions (both phases)

- `ROADMAP.md` — migration plan describes old and new names.
- `OLD_GUIDELINES.md` — archived pre-migration guidelines.
- `LICENSE`, `UNICODE-LICENSE.txt` — legal text / original copyright notice.
- `README.md` — deliberately credits the old `blood` base/repo.
- `migration/**` — mapping spec, migration tooling, and reports contain old
  tokens by definition.
- `tools/stage-bootstrap-ws.sh`, `tools/stage-bootstrap-ws-test.sh` — seed
  bridge translating the renamed tree to the pinned legacy view; remove in
  Phase 4.
- `.github/release/seed.sh` — fetches/unpacks the pinned old-name `v0.0.21`
  seed archive (literal `blood` binary); remove at Phase 4/oracle end.
- `tools/README.md` seed-bridge line describing the temporary `.bd` → legacy
  `.blood` view.

## Deferred old-name surfaces (Phase 1b / Phase 4)

These are intentionally **not** renamed by Phase 1a per D1/D3/D11 and the 1b
manual-review list in `MAPPING.md`; they are not 1a defects.

- **Internal identifiers/symbols**: `blood.*` namespaces, package `"blood"`,
  entry `blood.drive.main`, `blood_core`, `blood_*`, `__blood_*`, `@blood$$`,
  `@__blood_*`, `@blood_*`, `DepSource.Blood`/`.Blood`, `rt-prefix blood`,
  `libblood_*` runtime names, and corresponding tests/fixtures.
- **Environment and hidden state**: `BLOOD_*`/`B2_*` env vars, `.blood/`,
  `.blood-db/`, `~/.blood`, `~/.cache/blood`, `%LOCALAPPDATA%\blood`, and
  hidden temp/state names (`.blood-rewrite`, `.blood-tmp-*`, `.blood-test`,
  `.blood-bench-corpus`, `.blood-install-*`, `.blood-proof-mtimes`,
  `.blood-profdata`), plus store/cache invalidation constants.
- **Tool names, paths, and flags**: `skills/blood`, `apps/blood-*`,
  `tools/blood-*`, `bench/blood-test`, `.github/actions/setup-blood`,
  `blood-loc`/`blood-sd`/`blood-tools`/`blood-suggest`/`blood-swift`,
  `--blood` tool flags, `blood-lint.json`, and internal tool package names
  (`blood_loc.main`, `blood_sd.main`, etc.).
- **Release/install packaging and automation naming** (listed in the 1b
  manual-review section): compiler archives `blood-<ver>-<target>.*`, archive
  members `blood`/`bdev.exe`, `share/blood/`, install root `~/.blood` /
  `%LOCALAPPDATA%\Programs\Bloody` layout, Windows/Linux installer member and
  archive names, `tools/install/**` scripts/tests, `tools/build-*-compiler-*`,
  `.github/release/*.sh`, setup action name/path, PGO artifact filenames,
  CI stage/artifact names (`blood-stage1`, `blood-pr`, `blood-binsec-receipt`,
  cache keys), and toolchain auto-update archive/member paths in
  `compiler/drive_core/toolchain/{manage,dispatch,update}.bd` and tests.
  Version-prefix expectations for newly built compilers were already moved to
  `bdc` so archives built from this tree pass their own smoke checks.
- **Runtime/diagnostic message prefixes** (`blood failure:`, `blood trap:`,
  `blood blame:`, `blood crash:`, `blood lockdep:`) and their docs/tests:
  `compiler/llvm/llvm_rt_prelude.bd`, `compiler/llvm/llvm_crash_unwind.bd`,
  `compiler/dev_x64/elf.bd`, `compiler/comptime/pipeline.bd`,
  `compiler/drive/scalpel_cli.bd`, `compiler/runner/*`, `std/test`,
  `std/rt` tests, and the corresponding `docs/guide/{effects,traps}.md` /
  `skills/blood/references/{language,traps}.md` lines. Move together with the
  1b display rule and review.
- **LSP identity strings**: `server_name`, `languageId`, diagnostic source
  `"blood"`/`"blood-check"`, hover code-fence info `blood`, and
  `compiler/lsp/*` tests (1b manual-review list).
- **URLs/domains/repos**: `anomalyco/blood`, `blood-lang.org`,
  `anoma.ly/release/blood`, `tools/install` default repo, release workflow
  repository gates, `site/` canonical/redirect hosts and `site/vendor`
  internal assets (`blood_*` wasm symbols, CSS/DOM classes), and site/README
  references (D3/D1 1b).
- **Vendored/UI internals**: `site/vendor/**`, `pkg/ui/**` (`org.bloodlang.ui`,
  `.blood-*` CSS/DOM names), `tools/ui-preview` classes, and `pkg/ui/tokens`
  generated names (1b folder overrides).
- **Docs that describe deferred installer/archive/store surfaces**:
  `docs/releasing.md`, `docs/windows-bootstrap.md`, `docs/guide/packages.md`
  installer/env lines, `skills/blood/SKILL.md` install section, and
  `skills/blood/check-examples` script references. `docs/bloody-*.md`
  `.blood/pkgs` store references remain until the 1b store cutover.
- **Tool/package-local READMEs referencing their own still-old tool names**
  (`apps/blood-*`, `tools/blood-*`, `bench/blood-test`, `skills/blood` paths)
  and `THIRD-PARTY-NOTICES.md` historical attribution.
