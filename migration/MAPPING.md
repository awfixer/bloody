# Bloody migration mapping spec

Status: Phase 1a and Phase 1b executed and validated; release/install packaging was explicitly moved to Phase 1b by the ROADMAP scope amendment recorded 2026-12-24. Validation and stale-name exception reports are in [`PHASE-1A-REPORT.md`](PHASE-1A-REPORT.md) and [`PHASE-1B-REPORT.md`](PHASE-1B-REPORT.md). Decisions D1–D18 in [`ROADMAP.md`](../ROADMAP.md) govern this document.

Phase 1 is split into:

- **Phase 1a — user-facing rename:** `.blood` → `.bd`, manifests →
  `package.bd`/`workspace.bd`, CLI `bdc`/`bdc-dev`, editor/doc/display names,
  temporary legacy-name seed bridge.
- **Phase 1b — internal / ABI / state cutover:** namespace/package/entry,
  runtime/codegen symbols, env vars, hidden state dirs, tool paths/names, URLs,
  cache/ABI cutoff.

`migration/bloody-migrate.zig` implements the deterministic mechanical core;
`plan` and `audit` are read-only, `apply` requires a clean tree (or `--force`).
Anything not covered by the mechanical core is listed under each phase's
**Manual review** section and is reported by the Phase validation gates.

## Exceptions (both phases)

These files intentionally keep old-name strings and are excluded from
mechanical rewrites:

| Path | Reason |
|---|---|
| `ROADMAP.md` | Migration plan itself describes old names |
| `OLD_GUIDELINES.md` | Archived pre-migration guidelines |
| `LICENSE`, `UNICODE-LICENSE.txt` | Legal text / copyright notice |
| `README.md` | Deliberately credits the old `blood` base/repo |
| `migration/**` | Mapping spec and tooling contain old tokens |
| `tools/stage-bootstrap-ws.sh`, `tools/stage-bootstrap-ws-test.sh` | Seed bridge translates renamed trees back to `.blood` for the pinned seed; remove in Phase 4 |
| `.github/release/seed.sh` | Fetches and unpacks the pinned old-name seed archive (old binary is literally `blood`); env vars updated manually in Phase 1b |
| Seed-facing tokens in release/CI scripts | `tools/build-linux-compiler-release.sh`, `.github/release/build.sh`, and workflows keep literal `blood` seed-binary/entry/archive-member names (and mirror `BLOOD_*` env for the seed) until Phase 4 removes the seed window |
| Legacy `.blood` forbidden segments | Post-1b cache/store guards forbid the legacy `.blood` name (case-folded) fail-closed so pre-1b stores are never adopted; test fixtures deliberately exercise it |

Additional Phase 1a exceptions: `tools/install/**` and the release/install
packaging contract (`blood-<ver>-<target>.*` archives, `blood`/`bdev` archive
members, `~/.blood`/Programs/Blood layout, `share/blood/`, `setup-blood` action,
release/install workflows and tests) are explicitly moved to Phase 1b by the
scope amendment recorded in `ROADMAP.md` (2026-12-24); extensions/manifests
inside installer tests still follow the mechanical rules. Historical examples
inside test fixtures are rewritten consistently with the product source;
anything intentionally kept gets added here with a reason.

## Phase 1a mapping

### Paths

| Rule | From | To |
|---|---|---|
| Source/manifest extension | any tracked path ending `.blood` | same path ending `.bd` |
| Zed language dir | `editors/zed/languages/blood/` | `editors/zed/languages/bloody/` |
| TextMate grammar | `editors/textmate/blood.tmLanguage.json` | `editors/textmate/bloody.tmLanguage.json` |
| Neovim ftdetect | `editors/nvim/ftdetect/blood.lua` | `editors/nvim/ftdetect/bloody.lua` |
| Docs pages | `docs/blood-defaults.md`, `docs/blood-style.md`, `docs/assets/blood.svg` | `docs/bloody-defaults.md`, `docs/bloody-style.md`, `docs/assets/bloody.svg` |

All other paths containing `blood` (`skills/blood`, `apps/blood-*`,
`tools/blood-*`, `bench/blood-test`, `setup-blood`, etc.) wait for Phase 1b.
Empty directories left by editor path moves are removed before committing.

### Content rules (ordered)

Applied to every tracked UTF-8/non-NUL file except exceptions above:

1. **Docs/editor path references** (longest first):
   `docs/blood-defaults.md` → `docs/bloody-defaults.md`,
   `docs/blood-style.md` → `docs/bloody-style.md`,
   `docs/assets/blood.svg` → `docs/assets/bloody.svg`,
   `blood-defaults.md` → `bloody-defaults.md`,
   `blood-style.md` → `bloody-style.md`,
   `blood.svg` → `bloody.svg`,
   `blood.tmLanguage.json` → `bloody.tmLanguage.json`,
   `ftdetect/blood.lua` → `ftdetect/bloody.lua`,
   `languages/blood/` → `languages/bloody/`,
   `source.blood` → `source.bloody`.
2. **Manifests:** `package.blood` → `package.bd`,
   `workspace.blood` → `workspace.bd` (including globs, path literals,
   tests, docs, and error strings).
3. **CLI surfaces:** `DRIVE_CLI_NAME: str = "blood"` → `"bdc"`;
   `blood-dev` → `bdc-dev`; command token `blood` → `bdc` when it is a
   command word followed by whitespace and a known verb (`new check test build
   run lint map show profile bench pkg toolchain guide lsp cache update fmt
   list`) or a `-`/`--` flag. Shell variable references (`$blood`) and
   `tools/install/**` are manual-review (see below).
4. **Extension scanner:** `.blood` → `.bd` when it is a source-extension
   reference: after a filename/glob character (`foo.blood`, `*.blood`,
   `package.blood/`, `a.pb.blood/`), or a standalone token on a line whose
   context marks it as a file extension (`ends_with`, `endsWith`,
   `extensions`, `path_suffixes`, docs prose, etc.). It is **not** changed
   when it is the hidden state directory/name (`.blood/`, `~/.blood`,
   `.blood-db`, `.blood-install-*`, `.blood-*`), an internal identifier
   (`.blood_alloc`, `.bloody`), or an ambiguous standalone `.blood` in
   code/config (left for Phase 1b/audit review).
5. **Editors:** inside `editors/**` additionally translate
   `[".blood"]` → `[".bd"]`, `path_suffixes = ["blood"]` → `["bd"]`,
   `blood = "blood"` → `bd = "bloody"` (Neovim), language ids/keywords
   `"blood"` → `"bloody"`, `source.blood` → `source.bloody`, scope-name
   suffixes `.blood"` → `.bloody"`, `[grammars.blood]` →
   `[grammars.bloody]`, `grammar = "blood"` → `grammar = "bloody"`,
   `id = "blood"` → `id = "bloody"`, `parser_config.blood` /
   `parsers").blood` → `...bloody`, `queries/blood` → `queries/bloody`,
   `TSInstall blood` → `TSInstall bloody`, `blood.nvim` → `bloody.nvim`,
   display `Blood` → `Bloody`.
6. **Docs/display:** in `.md`/`.txt`/`.tsv` files (except exceptions),
   word-boundary `Blood` → `Bloody` (existing `Bloody` and identifiers such
   as `NeoBlood` are not touched by this rule).

### Phase 1a manual review (bounded)

- Remove/retarget `anomalyco/tree-sitter-blood` mirror references in
  `editors/zed/extension.toml` and `editors/nvim/README.md` per D5; the tool
  intentionally leaves these URLs for review instead of inventing a repo.
  Regenerate local parser queries if the grammar changes.
- `tools/install/**`: installer paths, variables, and tests still encode the
  old `blood` binary/toolchain names; update in the Phase 1a installer pass
  (or Phase 4 if deferred), keeping the archive-name/checksum contract clear.
- Ambiguous standalone `.blood`/`"blood"` in code/config that the extension
  scanner conservatively left alone: review with
  `zig run migration/bloody-migrate.zig -- audit 1a` after applying, plus
  `git grep -n '\.blood'` on non-exempt source/config. Hidden state names stay
  until Phase 1b; extension suffix constants/tests must become `.bd`.
- Shell variable/function names named `blood` in scripts/workflows (e.g.
  `blood=...`, `$blood`, `blood-pr`): update alongside CLI rename; do not
  partially rename.
- Lowercase prose `blood` not covered by the command/extension rules: update
  language references to `Bloody` and CLI references to `bdc`; leave internal
  identifiers for Phase 1b.
- `compiler/drive/cli_guide.blood` and other docs/tests with inline command
  examples must have no stale `blood <verb>` invocations after apply.

### Phase 1a seed bridge

`tools/stage-bootstrap-ws.sh` stages the compiler closure for the pinned
`v0.0.21` seed. Pre-rename trees are copied unchanged. When the source root
has `package.bd` and `.bd` sources, the script produces a legacy old-name view
for the seed:

- every staged `.bd` file is renamed `.blood` (`package.bd` →
  `package.blood`), refusing collisions;
- root/member `package.blood` manifests are rewritten
  `.bd` (before quote/backtick/space/paren or line end) → `.blood`, leaving
  `.bdc` and other identifiers untouched;
- generated `workspace.blood` keeps the old name and member list;
- both builds of the same tree (pre-rename identity and post-rename
  translation) are tested by `tools/stage-bootstrap-ws-test.sh`.

The bridge is temporary scaffolding; remove the translation and its test in
Phase 4 when the seed-free bootstrap replaces the pinned seed.

### Phase 1a seed re-host (done)

The pinned `v0.0.21` archives (`linux-x86_64`, `linux-arm64`, `macos-arm64`)
have been re-hosted under `awfixer/bloody` tag `v0.0.21` with the original
filenames and SHA-256 digests from `.github/release/seed.json`.
`.github/release/seed.sh` now falls back to `awfixer/bloody` (or
`$BLOOD_RELEASE_REPO` override) instead of `anomalyco/blood`.

## Phase 1b mapping

### Paths

| Rule | From | To |
|---|---|---|
| Actions setup | `.github/actions/setup-blood` | `.github/actions/setup-bdc` |
| Tool app dirs | `apps/blood-loc`, `apps/blood-sd`, `apps/blood-tools` | `apps/bdc-loc`, `apps/bdc-sd`, `apps/bdc-tools` |
| Tool helper dirs | `tools/blood-suggest`, `tools/blood-swift` | `tools/bdc-suggest`, `tools/bdc-swift` |
| Bench suite | `bench/blood-test` | `bench/bdc-test` |
| Skill dir | `skills/blood` | `skills/bloody` |
| Grammar header | `pkg/grammar/include/blood_grammar.h` | `pkg/grammar/include/bloody_grammar.h` |
| UI source paths | any `blood`/`Blood` under `pkg/ui/**` | same path with `bloody`/`Bloody` |
| Site paths/assets | any `blood`/`Blood` under `site/**` | same path with `bloody`/`Bloody` |
| Other remaining paths | any remaining `blood`/`Blood` in path | `bloody`/`Bloody` |

### Content rules (ordered)

Applied to all tracked non-NUL files except exceptions above and the per-folder
rules noted:

1. **Known path/tool/url tokens** (longest first):
   `setup-blood` → `setup-bdc`, `blood-loc` → `bdc-loc`, `blood-sd` →
   `bdc-sd`, `blood-tools` → `bdc-tools`, `blood-suggest` → `bdc-suggest`,
   `blood-swift` → `bdc-swift`, `blood-test` → `bdc-test`, `blood-dev` →
   `bdc-dev`, `blood-style` → `bloody-style`, `blood-defaults` →
   `bloody-defaults`, `blood.svg` → `bloody.svg`, `blood-lang.org` →
   `bloody.dev` (target domain confirmed 2026-12-24),
   `anomalyco/blood` → `awfixer/bloody`.
2. **Symbols:** `__blood_` → `__bloody_`, `@blood$$` → `@bloody$$`.
3. **Identifiers:** `blood_` → `bloody_` (package `blood_core` →
   `bloody_core`, runtime helpers `blood_alloc` → `bloody_alloc`, etc.).
4. **Environment/constants:** `BLOOD_` → `BDC_` (env vars, `BLOOD_VERSION`
   constants, workflow inputs); short aliases `B2_` → `BD_` (decision
   recorded 2026-12-24, e.g. `B2_CC` → `BD_CC`, `B2_JOBS` → `BD_JOBS`),
   applied manually alongside the `BLOOD_` rule. `seed.sh` env vars updated
   manually because
   its archive/executable names remain old for the oracle window.
5. **Namespace/entry/package qualifier:** `blood.` → `bloody.` (gives
   `namespace bloody`, entry `bloody.drive.main`, `blood.drive.main` docs
   updated consistently).
6. **Hidden state names:** remaining `.blood` token → `.bdc`
   (`.blood/` → `.bdc/`, `.blood-db/` → `.bdc-db/`, `~/.blood` → `~/.bdc`,
   `.blood-install-*` → `.bdc-install-*`, `~/.cache/blood` handled via
   path/tool tokens; standalone `.blood` string literals included).
7. **Remaining tool prefixes:** `blood-` → `bdc-` (stage/artifact labels,
   remaining helper names; exact stage release naming `bdc0`/`bdc1`/`bdc2`/
   `bdc-b`/`bdc`/`bdc-dev` is applied to release/CI scripts in the Phase 1b
   manual review).
8. **Remaining words/display:** word-boundary lowercase `blood` → `bloody`
   (preserves `bloody`, identifiers with lowercase tails, and `bdc-*`);
   word-boundary `Blood` → `Bloody`.
9. **Folder-specific overrides:** under `site/**` and `pkg/ui/**`,
   replace all lowercase `blood` → `bloody` and `Blood` → `Bloody`
   (covers vendored asset names, CSS/DOM classes, Java/ObjC classes such as
   `org.bloodlang.ui.BloodView` → `org.bloodylang.ui.BloodyView`). Do not run
   the `blood-` → `bdc-` step there.

### Phase 1b manual review

- Stage/release/CI artifact names not identical to tool names:
  `blood-stage1`, `blood-pr`, `blood-dev-arm64`, `blood-linux-x86`, PGO
  outputs, release archive names → D4 naming (`bdc0`/`bdc1`/`bdc2`/`bdc-b`/
  `bdc`/`bdc-dev`); keep the old pinned seed asset names unchanged for the
  re-hosted seed/oracle.
- Release/install packaging moved from 1a (ROADMAP scope amendment,
  2026-12-24): compiler archive `bdc-<ver>-<target>.*` and archive members
  `bdc`/`bdc-dev`; install root `~/.bdc` / Windows `Programs/Bloody` and
  `share/bdc/`; `setup-blood` → `setup-bdc`; `tools/install/**`,
  `tools/build-*-compiler-*`, `.github/release/*`, release/windows workflows,
  installer/release tests, and docs/site install snippets; keep the pinned
  seed archive/member names as the seed/oracle exception.
- `seed.sh` env vars (`BLOOD_RELEASE_REPO`, `BLOOD_SEED_DIR`,
  `BLOOD_RELEASE_REPO` overrides) → `BDC_*` while preserving old archive
  member names (`blood`, `blood-dev` inside the v0.0.21 archive) and remove
  the script at Phase 4 / oracle-window end.
- `compiler/drive/cli_guide.blood`, `compiler/drive/guide_data.blood`, LSP
  `server_name`/language id/diagnostic source strings, runtime trap/blame/
  crash message prefixes, and test expectations must move together in the
  same change (mechanical core updates literal tokens; review the diff).
- Tool package/entry identifiers (`blood_loc.main`, `blood_sd.main`, etc.):
  choose `bdc_*` or `bloody_*` consistently with tool names/path renames and
  update docs/harnesses relying on them (the mechanical `blood_` rule yields
  `bloody_*`; review and adjust tool package names explicitly).
- External mirror references (`tree-sitter-blood`), old `blood-lang.org`
  target domain, third-party notice names, installer/test fixtures still
  embedding old release archive member names, and site/editor release docs:
  review via `git grep` and the stale-name exception report.
- Remove stale caches/stores (`.blood/`, `.blood-db/`, `~/.blood`,
  `~/.cache/blood`) and invalidate cache/ABI markers deterministically after
  the cutover; CI cache keys (`blood-ci-stage1-*`) use new `bdc` naming.

## Tooling

Run from repository root:

```sh
# Read-only plans
zig run migration/bloody-migrate.zig -- plan 1a
zig run migration/bloody-migrate.zig -- plan 1a --verbose
zig run migration/bloody-migrate.zig -- plan 1b

# Execute (requires clean tree unless --force); does not commit
zig run migration/bloody-migrate.zig -- apply 1a
zig run migration/bloody-migrate.zig -- audit 1a

# Unit tests for path/content rules
zig test migration/bloody-migrate.zig

# Integration test (temp git repo: 1a/1b apply + audit idempotence)
sh migration/bloody-migrate-test.sh
```

For the full tree, pass `-O ReleaseSafe` to `zig run` for a faster binary.
The integration/unit tests cover the mechanical rules; they do not execute
Phase 1a on this repository.

`plan`/`audit` return non-zero if mechanical work remains for the phase.
`apply` renames files (creating parent dirs), rewrites content in place, runs
`git add -A` so the index carries the renames, and prints remaining counts; it
never commits. After Phase 1a apply, remove empty directories left by editor
moves and complete the manual review list before running the Phase 1a gates
in `ROADMAP.md`.
