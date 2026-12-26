# Closure inventory (`closure_inventory`)

Phase 2 work package **W1** (`migration/PHASE-2-PLAN.md`, D12 and D13): a first-party Bloody tool that parses the bootstrap closure with the compiler's own surface parser (`bloody` package, `compiler/syntax/`) and measures which language constructs the closure actually uses. It is built with `bdc-final` in Depot CI.

## Scope and parser entry points

- Roots (relative to the checkout-root argument): `compiler`, `std`, `pkg/core`, `pkg/binfmt`, `pkg/diff`, `pkg/verify`.
- Files included: `.bd` files except those ending `_tests.bd` or `_test.bd` — section 3's exact filter. This includes `*_spec.bd` files and `package.bd` manifests (`tools/bootstrap-members.txt` is not consulted).
- Modules are parsed with `bloody.parse`; the six `package.bd` manifests are `Package { ... }` constructor expressions and are parsed with `bloody.parse_data_expr`. Token counts come from `bloody.parse_lex`.
- Every required parser entry point is already `pub` in namespace `bloody` (`parse`, `parse_data_expr`, `parse_lex`, `parse_offset`, `code_name`), and `bloody.intrinsics.id_of` is `pub` in `bloody.intrinsics`, so W1 needed no parser changes and touches no `compiler/**` files.

All four outputs are generated deterministically in Bloody (`summary.md` includes full definitions, scope reconciliation with `LoadPurpose.Ordinary`, derive families, intrinsic summary, language-surface findings, and reconciliations with section 3 and `ROADMAP.md`):

- `bootstrap/inventory/closure.tsv` — one row per closure file sorted by `path`, with `row_kind` (`module` or `manifest`), `ns`, and per-file `u64` metrics. Module AST columns are `0` on manifest rows, so any AST column sum over the file equals the module sum. `summary.md` also reports `LoadPurpose.Ordinary` AST totals (adding the side-checked `compiler/eval/interp_test.bd` and excluding the 4 `.Test`-batch modules inside the filename set).
- `bootstrap/inventory/derive-families.tsv` — columns `family` (raw written path), `arg_count` (positional `@derive` args; sum equals total `derive_args`), `attr_files`, `stub_count` (`@derive impl ...;` stubs targeting the family; sum equals `derived_impl_items`), `total_refs`, `last_segment`, sorted by `arg_count` descending then `family` ascending.
- `bootstrap/inventory/intrinsics.tsv` — columns `intrinsic_name`, `decl_count`, `in_registry` (`bloody.intrinsics.id_of` membership), sorted by `decl_count` descending then name ascending; sum of `decl_count` equals `intrinsic_decls`.
- `bootstrap/inventory/summary.md` — Markdown summary, method, `summary.md` cross-checks, W5/R5 findings, and reconciliation tables. It contains no timestamps, hostnames, or absolute temporary paths.

## Running and baseline updates (CI only)

Per repository `AGENTS.md`, never build `bdc` or run this tool locally. `.depot/workflows/closure-inventory.yml` does all of the following on Depot CI (`depot-ubuntu-24.04-4`):

1. Builds `bdc-final` with `./.depot/actions/build-bdc-final` and installs `clang-23`/`lld-23`/`libclang-rt-23-dev` with `./.depot/actions/install-clang-23`.
2. Stages a disposable workspace under `$RUNNER_TEMP/inv-ws` containing `std`, `compiler`, `pkg/{core,binfmt,diff,verify}`, and `tools/closure-inventory` plus a `workspace.bd` listing those seven members, and deliberately no root `package.bd` (so `compiler` is not a root entry package and loads with `LoadPurpose.Ordinary`, skipping `.Test` batches).
3. Builds `closure_inventory.main` with `bdc-final` (`build --dev`) and runs it as `<binary> <checkout-root> <fresh-output-dir>`. Shell in CI only orchestrates checkout, staging, build, run, artifact upload, and diff.
4. Uploads artifact `closure-inventory-output` with `if: always()` (the tool writes all four files before returning non-zero if any parse error occurs).
5. Verifies the output directory holds exactly the four expected regular files, runs the binary a second time to a second fresh directory and requires `diff -r` to be empty (determinism gate), and requires `diff -u` against each committed file in `bootstrap/inventory/` to be empty.

To seed or update the committed baseline after changing the tool or closure sources:

1. Push a branch (the workflow triggers on relevant path changes on branch pushes and on pull requests).
2. Download the `closure-inventory-output` artifact from that commit's CI run (produced by this tool in CI, never by hand-editing numbers).
3. Copy its four files verbatim into `bootstrap/inventory/`, commit with a Conventional Commit citing the CI run ID, and push.
4. Confirm the subsequent CI run passes both the determinism check and the committed-baseline `diff -u` gate, and that the job's log and summary show zero parse errors on all closure files.

The tool exits with status `2` on wrong CLI usage or filesystem/UTF-8 I/O failure, and status `1` if any closure file fails `parse`/`parse_data_expr`/`parse_lex`, any `interp_test` side-check fails to parse, or any internal cross-check fails. Parse errors are findings, never skipped rows.
