# Phase 1a finish checklist

Status: Phase 1a is **not complete** under `ROADMAP.md` as written. The
mechanical core, manifest/path renames, seed bridge, and much of the manual
review landed, but the gaps below are still open. Each item is written as an
actionable change plus the check that proves it fixed.

Authority: `ROADMAP.md` (Phase 1a, G1a) and `migration/MAPPING.md`. Where they
disagree (release/install naming), resolve the decision explicitly before
closing 1a.

## 1. Fix language extension registries and their tests

### 1a. `bbat`

- `apps/bbat/detect.bd:34` still declares:
  - `name: "Blood"` → should be `"Bloody"` (user-visible
    `--list-languages`, `-l`, and `parse_lang_name`).
  - `extensions: "blood,b2"` → must include `bd` (decide whether legacy `b2`
    stays; default: `"bd,b2"`).
- Tests already expect `.bd`:
  - `apps/bbat/bbat_cli_render_tests.bd:965` (`package.bd`)
  - `apps/bbat/bbat_cli_render_tests.bd:975` (`a.bd`)
- Add/adjust assertions so `--list-languages`/`parse_lang_name` use `Bloody`
  and `.bd` resolves to `Lang.Blood`.
- Check: `bdc --db <tmp> test apps/bbat/bbat_cli_render_tests.bd` passes.
  Confirmed failure on review: the suite fails at
  `apps/bbat/bbat_cli_render_tests.bd:975`
  (`all twenty-four registered extensions map to their language`) with the
  current registry.

### 1b. `blood-loc`

- `apps/blood-loc/lang.bd:61` still declares:
  - `name: "Blood"` → `"Bloody"`
  - `exts: "blood"` → `"bd"`
- `apps/blood-loc/lang.bd:143` still keys the packed extension table with
  `0x626c6f6f64u64` (`"blood"`) → must be the packed key for `"bd"`
  (`0x6264u64`). The comment `// blood` follows.
- Tests to align:
  - `apps/blood-loc/loc_tests.bd:132` still checks `"main.BLOOD"`; change to
    the new-vocabulary form or drop the old-extension case.
  - `apps/blood-loc/loc_tests.bd:385` already expects `"a.bd"` but still lists
    `"a.BLOOD"`; update to `"a.BD"` if case-insensitivity should be tested.
  - `apps/blood-loc/loc_tests.bd:274`/`:276` still expect display `"Blood"` and
    `-t blood,rs`; update to `Bloody`/`bd,rs` (or keep a deliberate alias and
    document it).
- Check: `bdc --db <tmp> test apps/blood-loc/loc_tests.bd` passes and
  `blood-loc` counts `.bd` files by extension.
  Confirmed failure on review: the suite reports 45 executed / 38 passed /
  7 failed with the current registry, including `spec_of` failures on `.bd`
  paths (`apps/blood-loc/loc_tests.bd:7`), the packed-extension test at
  `apps/blood-loc/loc_tests.bd:398`, and the real-walk count at
  `apps/blood-loc/loc_tests.bd:224` (`1 != 2`).

### 1c. `bgrep` type alias (decide)

- `apps/bgrep/walk/types.bd:78` is now `("blood", "*.bd")`. The glob is right;
  the user-facing type name is still `blood`.
- Decide: rename the type to `bloody` (and update
  `apps/bgrep/output_tests.bd` and `walk_tests.bd`), or keep `blood` as an
  intentional alias and record it as an exception. Backward compatibility is
  not required by the roadmap.

## 2. Fix tree-sitter grammar identity (D5)

- `editors/tree-sitter/grammar.js:47` still has `name: 'blood'`.
- `editors/tree-sitter/src/scanner.c:48`–`:102` still exports
  `tree_sitter_blood_external_scanner_*`.
- `editors/tree-sitter/tree-sitter.json:5` and
  `editors/zed/extension.toml` (`[grammars.bloody]`) already declare the
  grammar name `bloody`.
- Change the grammar name to `bloody` and rename all scanner entry points to
  `tree_sitter_bloody_external_scanner_*`. Regenerate the parser locally with
  `npx tree-sitter generate` and update any generated-name references.
- Add a drift test (or extend `compiler/syntax/editor_drift_tests.bd`) that
  checks `grammar.js` `name`, scanner symbol prefix, `tree-sitter.json`
  `name`, and Zed `grammar = "..."` all agree on `bloody`.
- Check: local tree-sitter parse/highlight works for `.bd`; Zed/Neovim config
  matches generated symbols; editor drift tests pass.

## 3. Complete the user-facing display sweep (`Blood` → `Bloody`)

These are user-visible strings not covered by the `.md`/`.txt`/`.tsv` rule and
not listed as deferred in the report.

### Compiler / guide output

- `compiler/diag/render/human.bd:2237` hardcodes the guide heading
  `"Blood Guide"` even though the source heading is now `"Bloody guide"`.
- `apps/bdev/skill/guide.bd:26` and `:28` define
  `GUIDE_LIST_OVERVIEW_TITLE = "Blood Guide"` and
  `GUIDE_LIST_STD_TITLE = "Blood Std"`.
- Regenerate `compiler/drive/guide_data.bd` after fixing the generator source
  (currently lines 51–52 still contain `"Blood Guide"` / `"Blood Std"`).
- Check: `bdc guide`, `bdc guide std`, `bdc guide list`,
  `bdc guide list --json`, and the human renderer all say `Bloody`;
  `bdc guide list --json` titles use `Bloody`.

### Apps / tools

- `apps/bbat/detect.bd:34` (`name: "Blood"`; also in item 1a).
- `apps/blood-loc/lang.bd:61` (`name: "Blood"`; also in item 1b).
- `apps/bfd/main.bd:13` usage text: `"a file finder in Blood"`.
- `apps/bgrep/cli/parse.bd:732` help text: `"... written in Blood."`.
- `apps/bterm/args.bd:48` (`Blood Light` / `Blood Dark`),
  `apps/bterm/args.bd:299` and `apps/bterm/chrome.bd:1826` /
  `:1999` (`Blood Terminal`), `apps/bterm/themes.bd:8`–`:9`, plus the
  corresponding bterm tests.
- `apps/bdev/release.bd:24`, `:29`, `:34`, `:39`, `:44`, `:49`, `:54`,
  `:59`, `:109`, `:120` descriptions and `.github/release/tools.json`
  summaries: `"written in Blood"`.
- `apps/bfd/package.bd`, `apps/bbench/package.bd`, `apps/bwc/main.bd`,
  `apps/bgrep/main.bd`, `apps/bjq/package.bd`, `apps/bhash/main.bd`, and
  other package/help prose that names the language as `Blood` (comments are
  lower priority; `--help`/usage/description strings are user-facing).
- `apps/bdev/bench/cli/suite.bd:15` help text still names the old compiler
  default (`BLOOD  blood compiler CLI (default: blood, then ~/blood-head)`).

### Docs / site

- `docs/guide/examples.bd:1` says `"The Blood code ..."`.
- `site/vendor/landing-base/src/landing/FeatureSections.tsx:506` shows
  `"$ blood edit pkg/csv/parse.bd"` on the landing page. Either update it or
  explicitly record why a visible landing command is deferred to 1b.
- `site/Home.tsx:32` still shows `$HOME/.blood/bin` in the install snippet
  (hidden-state rename is 1b, but the visible install command is user-facing;
  update together with release/install naming or mark as the 1b cutover).
- Check: grep for `\bBlood\b` in user-facing string literals and markdown
  prose; remaining hits must be either internal identifiers, runtime/LSP
  prefixes documented as 1b, or approved exceptions.

## 4. Fix script/tool defaults that still invoke `blood`

Roadmap 1a manual review calls for shell variable/function names to move with
the CLI rename. These currently default to `blood`, so they break with a
`bdc` compiler unless `BLOOD` is set:

- `examples/easyracer/build.sh:12`
- `examples/llm-gateway/build.sh:12`
- `bench/concurrency-arena/build.sh:12`
- `bench/scheduler-eval/run.sh:8`
- `bench/bsqlite/build.sh:25`, `:118`
- `bench/bsqlite/run.sh:601`
- `bench/tui-stack/run.sh:18`, `:51`
- `site/airlock/build.sh:5`
- `site/derive/build.sh:5`
- `pkg/http/refusals/check.sh:62`
- `pkg/watch/refusals/check.sh:11`
- `pkg/bsqlite/oracle/sync.sh`
- `bench/README.md:104` (docs for the same default)
- `bench/tui-stack/run.sh:496` selftest still expects `"blood 0.0.12"`.

Also fix version parsing:

- `bench/scheduler-eval/runner/build.bd:212` matches `"blood "`; the new
  compiler prints `"bdc ..."`. Match `bdc ` (and optionally accept `blood `
  only for seed/oracle runs if explicitly needed).

Tool defaults that should be fixed or explicitly recorded as 1b:

- `apps/bdev/main/env.bd:5-29` `default_blood_bin` returns `blood`/`blood.exe`.
- `apps/bdev/bench/cli/exec.bd:256` searches `blood` on `PATH` (and help text
  at `apps/bdev/bench/cli/exec.bd:248`).
- `apps/bdev/bench/run/exec.bd:207` searches `blood` on `PATH`.
- `apps/bdev/bench/run/exec.bd:184` help says `BLOOD:-blood`.
- `apps/bdev/ci/pkg_runner.bd:7` / `apps/bdev/ci/seed_check.bd:195` default to
  `blood[.exe]`.
- `tools/blood-swift/src/derive.bd:148` runs `"blood ${args[0]}"` (also
  covered by the 1b tool rename if that is where the tool moves).

Note: `--blood` flags and tool binary names (`apps/blood-*`, `tools/blood-*`,
`bench/blood-test`, `blood-loc`, etc.) are listed for Phase 1b in
`MAPPING.md`; keep those deferred only if the roadmap/MAPPING contradiction in
item 5 is resolved. At minimum, the **compiler binary default** should be
`bdc` after 1a.

## 5. Resolve release/install naming scope vs roadmap

Conflict:

- `ROADMAP.md` Phase 1a (around lines 111–112) explicitly assigns
  `binary/install paths; release/PGO/dev naming (bdc, bdc-dev); release
  packaging names per D4` to **Phase 1a**.
- `migration/MAPPING.md` puts release archive/member/install naming under the
  **Phase 1b manual review**, and `PHASE-1A-REPORT.md` defers it there.

Current state still ships/installs `blood`:

- `tools/install/install.sh:410` downloads `blood-$ver-$host.tar.gz`.
- `tools/install/install.sh:490`, `:492`, `:581`–`:596` expect/install/symlink
  `blood` and `blood-dev`; `.github/actions/setup-blood/action.yml:221` uses
  `~/.blood` and line 229 runs `"$bin_dir/blood"`.
- `.github/workflows/compiler-release.yml:1226`, `:1270-1273` build/archive
  member `blood` (plus `bdc-dev`).
- `tools/build-linux-compiler-release.sh:320` expects seed version prefix
  `blood `; `:871` runs `$work/bin/blood`; `:882`, `:999`, `:1005` stage and
  archive `blood`.
- `.github/release/compiler-{plan,publish,release-head,seed-pr,verify}.sh`
  and `.github/workflows/windows.yml` still reference `blood-*` archives,
  `BloodExe`, `blood.exe`, `share/blood/`.
- `tools/install/install_sh_test.sh` and
  `tools/check-release-tarball-test.sh` were partially updated for `bdc`
  prefixes while the archive contract is still `blood`; verify the tests
  match the intended final contract.
- `docs/releasing.md`, `docs/windows-bootstrap.md`, `skills/blood/SKILL.md`
  install section, `docs/guide/packages.md` env/store lines still document the
  old surface.

Decision required (record in `ROADMAP.md` if changed):

- **Option A (roadmap as written):** finish binary/install/archive naming in
  1a: package member `bdc` (or `bdc` + `bdc-dev`), archive
  `bdc-<ver>-<target>.*`, install root `~/.bdc`, setup action/installer
  rename per D4, update tests/docs/CI. Note: the pinned `v0.0.21` seed archive
  stays old-name and is handled by `seed.sh`/oracle exception.
- **Option B:** formally amend `ROADMAP.md` to move release/install packaging
  to 1b, record the reason and the user-facing consequence, and add it to the
  1b checklist. Until then G1a's “binary/install paths / release naming” line
  is unmet.

## 6. Minor mechanical residue

- `apps/bfzf/bfzf_tests.bd:407` still writes a `.blood` fixture
  (`"compiler/check/mod_" ... ".blood\n"`); change to `.bd`.
- Check for other bare `"blood"` extension tokens in source/config outside
  the approved hidden-state/internal-identifier lists:
  ```sh
  git grep -n -E 'exts?[:=].*blood|extensions[:=].*blood|"blood,b2"|"blood"'
  ```
  Review each hit as either renamed or explicitly deferred.
- `compiler/drive/cli_tests.bd:75` comment still says the product is named
  `"Blood"` (cosmetic; test asserts `Bloody guide`).
- `apps/bdev/ci/clean_room.bd:90` comment example still shows
  `blood 0.0.19 (#...)` for `bdc --version` output (cosmetic).
- `app bterm` / other tests may assert old `Blood` display strings after the
  display sweep; update them with the source changes.

## 7. Validation gates to rerun after fixes (G1a)

Run from a clean tree and update `migration/PHASE-1A-REPORT.md` with results:

1. `zig test migration/bloody-migrate.zig` and
   `sh migration/bloody-migrate-test.sh` (Zig 0.17.1).
2. `zig run -O ReleaseSafe migration/bloody-migrate.zig -- audit 1a` clean.
3. `sh tools/stage-bootstrap-ws-test.sh`.
4. Fresh clean-store compiler rebuild through the pinned `v0.0.21` seed
   bridge (`tools/stage-bootstrap-ws.sh`), then rebuild `bdev`/`bdc-dev` and
   regenerate `compiler/drive/guide_data.bd`; verify the rebuilt binary reports
   `bdc ...`.
5. Full feasible repository check and tests with the rebuilt compiler,
   explicitly including the previously missed suites:
   - `apps/bbat/bbat_cli_render_tests.bd` (extension/name detection)
   - `apps/blood-loc/loc_tests.bd` (packed extension lookup)
   - `compiler/syntax/editor_drift_tests.bd` plus a new grammar-name/z
     scanner drift check
   - `compiler/drive/cli_tests.bd` / guide tests and a direct
     `bdc guide list` / `bdc guide overview` output check
   - `apps/bgrep` type tests, `bench/scheduler-eval` version parse test if
     present, bterm/app help tests touched
   - install/tarball tests after resolving item 5
6. `sh tools/kaizen-check`, `sh tools/kaizen-check-test.sh`,
   `sh tools/ci-select-compiler-tests-test.sh`, release/install tests as
   appropriate.
7. Stale-name sweep:
   - zero `.blood` source/manifest files;
   - no stale extension/display/CLI-name hits in 1a scope outside the
     documented exceptions (updated exception report must list every
     remaining old-name surface with its owning phase).
8. Inspect the final diff for accidental member-access/identifier damage and
   ensure no mechanically renamed test expectation is left inconsistent with
   a still-old source token (the `bbat`/`blood-loc` pattern in item 1).

## Definition of done for Phase 1a

- All items in sections 1–4 fixed (or explicitly moved to 1b by a recorded
  roadmap decision for item 5/related tooling surfaces).
- Rebuilt `bdc` binary reports `bdc`, `bdc guide`/`guide list` display
  `Bloody`, and `.bd` files are detected/highlighted/counted by the shipped
  editors and tools.
- Scripts/help/defaults invoke `bdc`, not `blood` (except documented seed /
  oracle / 1b-deferred surfaces).
- Green validation report from a fresh clean-store build covering the full
  feasible test suites, with no inconsistent test/source extension pairs.
- `ROADMAP.md`, `MAPPING.md`, and `PHASE-1A-REPORT.md` agree on what is 1a
  scope and what is deferred to 1b/4.
