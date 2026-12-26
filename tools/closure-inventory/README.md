# Closure inventory (`closure_inventory`)

Phase 2 work package **W1** (`migration/PHASE-2-PLAN.md`, D12 and D13): a first-party Bloody tool that parses the bootstrap closure with the compiler's own surface parser (`bloody` package, `compiler/syntax/`) and measures which language constructs the closure actually uses. It is built with `bdc-final` in Depot CI.

## Scope and parser entry points

- Roots (relative to the checkout-root argument): `compiler`, `std`, `pkg/core`, `pkg/binfmt`, `pkg/diff`, `pkg/verify`.
- Files included: `.bd` files except those ending `_tests.bd` or `_test.bd` — section 3's exact filter. This includes `*_spec.bd` files and `package.bd` manifests (`tools/bootstrap-members.txt` is not consulted).
- Modules are parsed with `bloody.parse`; the six `package.bd` manifests are `Package { ... }` constructor expressions and are parsed with `bloody.parse_data_expr`. Token counts come from `bloody.parse_lex`.
- Every required parser entry point is already `pub` in namespace `bloody` (`parse`, `parse_data_expr`, `parse_lex`, `parse_offset`, `code_name`), and `bloody.intrinsics.id_of` is `pub` in `bloody.intrinsics`, so W1 needed no parser changes and touches no `compiler/**` files.

All seven outputs are generated deterministically in Bloody (`summary.md` includes full definitions, scope reconciliation with `LoadPurpose.Ordinary`, derive families, intrinsic summary, language-surface findings, and reconciliations with section 3 and `ROADMAP.md`):

- `bootstrap/inventory/closure.tsv` — one row per closure file sorted by `path`, with `row_kind` (`module` or `manifest`), `ns`, and per-file `u64` metrics. Module AST columns are `0` on manifest rows, so any AST column sum over the file equals the module sum. `summary.md` also reports `LoadPurpose.Ordinary` AST totals (adding the side-checked `compiler/eval/interp_test.bd` and excluding the 4 `.Test`-batch modules inside the filename set).
- `bootstrap/inventory/derive-families.tsv` — seven columns: `family` (raw written path), `attr_arg_count` (positional `@derive` args; sum equals total `derive_args` / derive arg refs), `stub_count` (`@derive impl ...;` stubs targeting the family; sum equals `derived_impl_items`), `total` (`attr_arg_count + stub_count`; sum is total family refs including stubs), `attr_files` (distinct files where family appears in positional args), `last_segment` (text after last dot), and `canonical_family` (canonical resolve-time family path mapped from the written path for the 33 measured spellings via `canonical_derive_family`, identity for future unmapped spellings so sums never drop), sorted by `attr_arg_count` descending then `family` ascending.
- `bootstrap/inventory/ast-kinds.tsv` — three columns `category`, `kind`, `count` (no spaces or tabs in fields), sorted by `(category, kind)` byte-lexicographically. Exhaustive over every variant of `SurfaceExprKind` (55), `SurfaceItemKind` (15), `SurfacePatKind` (8), and `SurfaceTypeKind` (12) including zero-count variants. Counted on `module` rows only: `item` over `s.items` + `s.members`, `expr` over `Surface.exprs`, `type` over `Surface.types`, `pat` over `Surface.pats`. Cross-checked in the tool against module `items + members`, `expr_arena_nodes`, `type_arena_nodes`, and `pat_arena_nodes` sums.
- `bootstrap/inventory/attributes.tsv` — two columns `attr_path`, `attr_count` (exact `SurfaceAttr.path` string), sorted by `attr_path` ascending, counted on `module` rows only across item `it.attrs` (`s.items` + `s.members`, including `DerivedImpl`), `Fn`/`Sig`/`Layer`/`Test` `SurfaceParam.attrs`, `Struct` field attrs, and `Enum` variant and variant-field attrs (`SurfaceClosureParam` has no `attrs` field). Sum of `attr_count` equals module `attr_nodes` sum (cross-checked in tool). Note parser folds `indirect`, `c_symbol`, and `objc` binding attributes out of extern op `it.attrs` into `extern_binding` (`compiler/syntax/parse/attr.bd:51-80`, `item.bd:510`), so `attributes.tsv` shows `0` for them by parser design — use `ffi-kinds.tsv` for those.
- `bootstrap/inventory/ffi-kinds.tsv` — two columns `key`, `count`, sorted by `key` byte-ascending, always emitting all eight keys including zeros. Counts come from `module` rows only (over `s.items` + `s.members` `extern_binding` for op buckets; `Service` items for service buckets) using canonical compiler classifier `bloody.ffi_binding` (`compiler/syntax/surface.bd:482`): `ffi:plain` (`Plain`), `ffi:indirect` (`Indirect`, `indirect:` prefix), `ffi:c_symbol` (`Address`, `c_symbol:` prefix), `ffi:objc` (`ObjcMsg`/`ObjcSuper`/`ObjcClass`/`ObjcBlock`), `ffi:variadic` (`variadic_from` = `Some`), `ffi:ptr_param_ops` (`ptr_params` != 0), `ffi:shareable_extern_services`, and `ffi:nonshareable_extern_services`. Cross-checked in tool: the four binding-kind buckets sum to `extern_ops` sum, and shareable + nonshareable extern services sum to `extern_services` sum.
- `bootstrap/inventory/intrinsics.tsv` — columns `intrinsic_name`, `decl_count`, `in_registry` (`bloody.intrinsics.id_of` membership), sorted by `decl_count` descending then name ascending; sum of `decl_count` equals `intrinsic_decls`.
- `bootstrap/inventory/summary.md` — Markdown summary, method, `summary.md` cross-checks, W5/R5 findings, and reconciliation tables. It contains no timestamps, hostnames, or absolute temporary paths.

## Running and baseline updates (CI only)

Per repository `AGENTS.md`, never build `bdc` or run this tool locally. `.depot/workflows/closure-inventory.yml` does all of the following on Depot CI (`depot-ubuntu-24.04-4`):

1. Builds `bdc-final` with `./.depot/actions/build-bdc-final` and installs `clang-23`/`lld-23`/`libclang-rt-23-dev` with `./.depot/actions/install-clang-23`.
2. Stages a disposable workspace under `$RUNNER_TEMP/inv-ws` containing `std`, `compiler`, `pkg/{core,binfmt,diff,verify}`, and `tools/closure-inventory` plus a `workspace.bd` listing those seven members, and deliberately no root `package.bd` (so `compiler` is not a root entry package and loads with `LoadPurpose.Ordinary`, skipping `.Test` batches).
3. Builds `closure_inventory.main` with `bdc-final` (`build --dev`) and runs it as `<binary> <checkout-root> <fresh-output-dir>`. Shell in CI only orchestrates checkout, staging, build, run, artifact upload, and diff.
4. Uploads artifact `closure-inventory-output` with `if: always()` (the tool writes all seven files before returning non-zero if any parse error occurs).
5. Verifies the output directory holds exactly the seven expected regular files, runs the binary a second time to a second fresh directory and requires `diff -r` to be empty (determinism gate), and requires `diff -u` against each of the seven committed files in `bootstrap/inventory/` to be empty.

To seed or update the committed baseline after changing the tool or closure sources:

1. Push a branch (the workflow triggers on relevant path changes on branch pushes and on pull requests).
2. Download the `closure-inventory-output` artifact from that commit's CI run (produced by this tool in CI, never by hand-editing numbers).
3. Copy its seven files verbatim into `bootstrap/inventory/`, commit with a Conventional Commit citing the CI run ID, and push.
4. Confirm the subsequent CI run passes both the determinism check and the committed-baseline `diff -u` gate, and that the job's log and summary show zero parse errors on all closure files.

The tool exits with status `2` on wrong CLI usage or filesystem/UTF-8 I/O failure, and status `1` if any closure file fails `parse`/`parse_data_expr`/`parse_lex`, any `interp_test` side-check fails to parse, or any internal cross-check fails. Parse errors are findings, never skipped rows.
