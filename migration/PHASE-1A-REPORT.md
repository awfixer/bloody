# Phase 1a validation and stale-name report

Status: Phase 1a user-facing rename completed on branch `main`, including the
finish-checklist items (language registries, tree-sitter grammar identity,
display sweep, script/tool defaults, and the release/install scope decision).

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
2. **Language registries and extension pairs (finish checklist item 1)**:
   - `apps/bbat/detect.bd`: language display name `Bloody`, extensions
     `bd,b2`; `parse_lang_name` and `--list-languages` tests now assert
     `Bloody`/`.bd` -> `Lang.Blood`.
   - `apps/blood-loc/lang.bd`: display name `Bloody`, extension `bd`, packed
     extension key `0x6264` (`bd`); tests updated for `main.BD`, `a.BD`,
     `Bloody` display, and `-t bd,rs`.
   - `apps/bgrep/walk/types.bd`: user-facing type renamed from `blood` to
     `bloody` (`*.bd`); output/walk tests updated. `apps/bfd` and `apps/bproto`
     uppercase-extension fixtures (`BLOOD`, `PB.BLOOD`) also moved to `.BD`.
3. **Tree-sitter grammar identity (D5, finish checklist item 2)**:
   - `editors/tree-sitter/grammar.js` grammar name is `bloody`.
   - `editors/tree-sitter/src/scanner.c` exports
     `tree_sitter_bloody_external_scanner_*`; parser regenerated locally with
     `npx tree-sitter generate` (generated `parser.c` exposes
     `tree_sitter_bloody` and references the matching scanner symbols).
   - `compiler/syntax/editor_drift_tests.bd` has a grammar-identity drift test
     checking `grammar.js`, scanner prefix, `tree-sitter.json`, and Zed
     `extension.toml`/`config.toml` all agree on `bloody`; stale TextMate
     display expectations (`Blood`/`blood`) were updated to `Bloody`/`bloody`.
4. **User-facing display sweep (finish checklist item 3)**:
   - Compiler/guide output: `compiler/diag/render/human.bd` guide heading uses
     `Bloody Guide` and help title uses `bdc`; `apps/bdev/skill/guide.bd`
     defines `Bloody Guide`/`Bloody Std`; `compiler/drive/guide_data.bd` and
     `skills/blood/references/errors.md` regenerated from source.
   - Apps/tools: all `.bd` display/diagnostic/help prose moved from `Blood` to
     `Bloody` (bbat, blood-loc, bfd, bgrep, bterm themes/title/help/tests,
     bdev release catalog and `.github/release/tools.json` summaries, bduct,
     bwc, bhash, bjq, package prose, etc.); `apps/bdev/bench/cli/suite.bd` help
     names the `bdc` compiler default. `apps/bterm` app icon metadata and macOS
     package display names use `Bloody Terminal`.
   - Docs/site: `docs/guide/examples.bd`, `docs/assets/bloody.svg`, and
     landing-page command (`$ bdc edit pkg/csv/parse.bd`) updated. The visible
     `site/Home.tsx` `$HOME/.blood/bin` install snippet is explicitly marked as
     the Phase 1b cutover (see scope amendment below).
   - Markdown guide fences use `bd`; `apps/bdev/kaizen/docs_drift.bd` and its
     tests now check `bd`/`bloody` fences so guide examples are gated.
5. **Scripts and tool defaults (finish checklist item 4)**:
   - Compiler default/search/help moved to `bdc` in example/bench/site scripts,
     `pkg/http`, `pkg/watch`, `pkg/bsqlite`, `pkg/grammar`, `site/universe`,
     `skills/blood/check-examples`, `tools/ui-preview`, `tools/lint-ratchet`,
     `tools/tls-*`, `tools/bsqlite-trust`, `tools/verify/windows-abi`, and
     `bench/wasm/resolver-probe`.
   - `bench/scheduler-eval` runner version parsing matches `bdc ` and its help
     default is `bdc`; `bench/tui-stack/run.sh` parses `bdc`, validates
     `blood_version` with the `bdc ` prefix, and its selftest expects `bdc`.
   - `apps/bdev` compiler defaults (`default_blood_bin`,
     `bootstrap_exe_name`, bench cli/run PATH search, usage help), `apps/bdev`
     CI package/seed default, `tools/binsec`/`ctgrind` help, and
     `tools/blood-swift/src/derive.bd` invocation now name `bdc`; tool CLI
     defaults in `tools/blood-suggest`, `tools/blood-swift`, and
     `tools/diff-fuzz` are `bdc`.
   - Compiler CLI diagnostic prefixes in toolchain dispatch/update/manage,
     host exec paths, runner guard notices, and `emit/native/dev` now print
     `bdc:` (runtime trap/failure/blame prefixes remain deferred to 1b).
6. **Release/install naming scope decision (finish checklist item 5)**:
   - Resolved the `ROADMAP.md` vs `MAPPING.md` conflict in favor of moving
     release/install packaging to **Phase 1b**, recorded in the
     `ROADMAP.md` Phase 1a scope amendment (2026-12-24) and reflected in
     `MAPPING.md`. Reason: archive/member/install-root/setup-action naming
     shares one contract with deferred 1b hidden-state (`~/.blood` -> `~/.bdc`),
     tool-name (`bdev`/`blood-*` -> `bdc-*`), and Windows layout changes; the
     pinned `v0.0.21` seed archive/bridge remains an old-name input until
     Phase 4. User-facing consequence: releases/installers still use
     `blood-<ver>-<target>.*` archives, `blood`/`bdev` members, `setup-blood`,
     and `~/.blood/bin` until the Phase 1b cutover. The Phase 1b checklist now
     explicitly includes this cutover.
7. **Minor residue (finish checklist item 6)**:
   - `apps/bfzf/bfzf_tests.bd` `.blood` fixture changed to `.bd`.
   - `compiler/drive/read/map_tests.bd` raw-identifier test uses
     `foo.r#bloody -> foo.bloody` so no stale `.blood` extension token remains
     and `audit 1a` is mechanical-clean.
   - Cosmetic comments in `compiler/drive/cli_tests.bd` and
     `apps/bdev/ci/clean_room.bd` updated.

## Validation

Commands run from repository root unless noted:

- `zig test migration/bloody-migrate.zig` (Zig 0.17.1) — all 5 tests passed.
- `sh migration/bloody-migrate-test.sh` (Zig 0.17.1) — 1a/1b fixture
  integration test PASS.
- `zig run -O ReleaseSafe migration/bloody-migrate.zig -- audit 1a` — clean
  (0 path changes, 0 content-changed files).
- `sh tools/stage-bootstrap-ws-test.sh` — PASS (identity, legacy translation,
  delimiter handling, ambiguous/missing manifest refusals).
- Local tree-sitter generate/parse/highlight for `.bd` — parser/scanner compile
  and expose `tree_sitter_bloody`/`tree_sitter_bloody_external_scanner_*`;
  `tree-sitter parse`/`highlight` succeed on `docs/guide/examples.bd`.
- `sh tools/kaizen-check-test.sh` — 402 passed, 0 failed.
- `sh tools/ci-select-compiler-tests-test.sh` — 224 passed, 0 failed.
- `sh tools/tui-stack/run.sh --selftest` — selftest ok.
- `sh tools/install/install_sh_test.sh` — 34/34 PASS.

### Rebuilt compiler and test sweep

- Fresh clean-store seed-bridge build (`tools/stage-bootstrap-ws.sh` -> pinned
  `v0.0.21` seed -> `/tmp/opencode/bdc-final`): succeeded; the rebuilt binary
  reports `bdc 0.0.21 (#093e3ef3, store vintage #84dcf744)`.
- `bdc-final guide`, `guide std`, `guide list`, `guide list --json` checked:
  headings/list JSON titles use `Bloody`; `apps/bdev` rebuilt with the new
  compiler and regenerated `compiler/drive/guide_data.bd` and
  `skills/blood/references/errors.md`.
- Focused tests on the rebuilt compiler:
  - `apps/blood-loc/loc_tests.bd` — 45 executed, 45 passed.
  - `compiler/syntax/editor_drift_tests.bd` — 8 executed, 8 passed.
  - `apps/bbat/bbat_cli_render_tests.bd` — 117/118 initially; the one failure
    was a host-specific `/usr/bin/true` path assumption on NixOS (the test was
    changed to `/bin/sh -c 'exit 0'`/`'exit 1'`, not rerun locally).
- Local validation was stopped by the maintainer due host resource
  constraints; the full repository check/test sweep is intended to run via CI.
- New `.github/workflows/build-bdc-final.yml` builds `bdc-final` through the
  seed bridge on push and same-repo pull requests (owner-triggered only), using
  only local actions under `.github/actions/`, and uploads
  `bdc-final-linux-x86_64` plus its `.sha256` to a downloadable prerelease
  asset (`bdc-final` on push, `bdc-final-pr-<N>` on PRs).

### Open validation work

- Run the full feasible repository check/test sweep against a freshly built
  `bdc-final` in CI (including the bbat/loc/editor-drift/guide/bgrep/bdev/
  scheduler/install/tarball and gate suites listed in the finish checklist).

## Approved exceptions (both phases)

- `ROADMAP.md` — migration plan describes old and new names.
- `OLD_GUIDELINES.md` — archived pre-migration guidelines.
- `LICENSE`, `UNICODE-LICENSE.txt` — legal text / original copyright notice.
- `README.md` — top-level project README listed in `isHistoricalOrMeta` with `ROADMAP.md` and `OLD_GUIDELINES.md` (currently contains 0 whole-word retired-name tokens and links `ROADMAP.md`).
- `migration/**` — mapping spec, migration tooling, and reports contain old
  tokens by definition.
- `tools/stage-bootstrap-ws.sh`, `tools/stage-bootstrap-ws-test.sh` — seed
  bridge translating the renamed tree to the pinned legacy view; remove in
  Phase 4.
- `.github/release/seed.sh` — fetches/unpacks the pinned old-name `v0.0.21`
  seed archive (literal `blood` binary); remove at Phase 4/oracle end.
- `tools/README.md` seed-bridge line describing the temporary `.bd` -> legacy
  `.blood` view.

## Deferred old-name surfaces (Phase 1b / Phase 4)

These are intentionally **not** renamed by Phase 1a per D1/D3/D11, the 1a
release/install scope amendment, and the 1b manual-review list in `MAPPING.md`;
they are not 1a defects.

Update (plan C5): the language-enum variants named in the list below (`Lang`, `CFamKind`,
`SretAccess`, `ServiceCost`, `NativeEntry`, `DepSource`) are `Bloody` in the tree. They were
renamed in `3f1691dd`, the 1b checkpoint. See [`PHASE-1B-REPORT.md`](PHASE-1B-REPORT.md), C5.

- **Internal identifiers/symbols**: `blood.*` namespaces, package `"blood"`,
  entry `blood.drive.main`, `blood_core`, `blood_*`, `__blood_*`, `@blood$$`,
  `@__blood_*`, `@blood_*`, `DepSource.Blood`/`.Blood`, `rt-prefix blood`,
  `libblood_*` runtime names, language-enum internal variants (`Lang.Blood`,
  `CFamKind.Blood`, `ServiceCost.Blood`, `SretAccess.Blood`, `NativeEntry.Blood`,
  `pkg/syntax/syntax.bd`), and corresponding tests/fixtures.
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
- **Release/install packaging and automation naming** (moved from 1a to 1b by
  the ROADMAP scope amendment, 2026-12-24; includes the old 1b manual-review
  list): compiler archives `blood-<ver>-<target>.*`, archive members
  `blood`/`bdc-dev`/`bdev.exe`, `share/blood/`, install root `~/.blood` /
  `%LOCALAPPDATA%\Programs\Blood` layout, Windows/Linux installer member and
  archive names, `tools/install/**` scripts/tests, `tools/build-*-compiler-*`,
  `.github/release/*.sh`, setup action name/path, PGO artifact filenames, CI
  stage/artifact names (`blood-stage1`, `blood-pr`, `blood-binsec-receipt`,
  cache keys), and toolchain auto-update archive/member paths in
  `compiler/drive_core/toolchain/{manage,dispatch,update}.bd` and tests.
  Version-prefix expectations for newly built compilers were already moved to
  `bdc` so archives built from this tree pass their own smoke checks.
  Docs/site install snippets still on the old surface until this cutover:
  `docs/releasing.md`, `docs/windows-bootstrap.md`, `skills/blood/SKILL.md`
  install section, `docs/guide/packages.md` env/store lines, `site/Home.tsx`
  (`$HOME/.blood/bin`, marked with a 1b cutover comment), `site/build.ts` /
  `site/worker.ts` URLs, and `bench/README.md`/`pkg/bsqlite/compat/README.md`
  remaining old-name path examples where they describe the deferred contract.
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
  `.blood-*` CSS/DOM names, native shell display strings/tests),
  `tools/ui-preview` classes, and `pkg/ui/tokens` generated names (1b folder
  overrides).
- **Historical benchmark receipts/notes**: `bench/receipts/**`,
  `bench/manifest.json`, and sibling source-comment twins under `bench/`
  (records of earlier runs and non-user-facing benchmark sources).
- **Docs that describe deferred installer/archive/store surfaces**:
  `docs/releasing.md`, `docs/windows-bootstrap.md`, `docs/guide/packages.md`
  installer/env lines, `skills/blood/SKILL.md` install section, and
  `skills/blood/check-examples` script references. `docs/bloody-*.md`
  `.blood/pkgs` store references remain until the 1b store cutover.
- **Tool/package-local READMEs referencing their own still-old tool names**
  (`apps/blood-*`, `tools/blood-*`, `bench/blood-test`, `skills/blood` paths)
  and `THIRD-PARTY-NOTICES.md` historical attribution.
