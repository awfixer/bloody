# Oracle exports (`oracle_export`)

Phase 2 work package **W1a** (`migration/PHASE-2-PLAN.md` section `W1a`, decision `Q11`, owner decision `O2`).
Named owner: **iResolved**.

This package builds a deterministic export tool with `bdc-final` in Depot CI and commits its 13 output
files under `bootstrap/oracle/exports/`. Phase 3 slices 1–6 use these files as their primary oracles
(`migration/PHASE-2-PLAN.md` per-slice exit criteria table, slice rows 1, 2, 3, 4, and 6).

Per repository `AGENTS.md`, never build `bdc` or run this tool locally. Everything that compiles or
runs Bloody runs in Depot CI only.

## Owner and CI lane

- Package: `tools/oracle-export/` (package name `oracle_export`, namespace `oracle_export`, entry `oracle_export.main`).
- Owner: `iResolved` (decided in O2 of `PHASE-2-PLAN.md` section 9).
- CI workflow: `.depot/workflows/oracle-export.yml`, job key `oracle-export`, runner `depot-ubuntu-24.04-4`.
- Baseline directory: `bootstrap/oracle/exports/` (never `bootstrap/oracle/DIFFS.md`; W7 owns `DIFFS.md`).

## CLI

Run in CI as:

```
oracle-export <closure_root> <out_dir> <db_dir>
```

`std.os.args()` (`std/os.bd`, returns arguments after the program's own name, reading `std.sys.Env.arg(i)`
from `i = 0`) therefore yields 3 elements (`args.len() == 3`). The tool also accepts `args.len() == 4`
when element 0 is an `oracle-export` program name (for callers whose environment includes `argv[0]`).
Any other argument count prints usage on stderr and returns exit code `2`.

- `<closure_root>`: a virtual-workspace directory whose `workspace.bd` lists exactly the 6 closure
  members (`std`, `compiler`, `pkg/core`, `pkg/binfmt`, `pkg/diff`, `pkg/verify`) and which has **no**
  root `package.bd`. With no root `package.bd`, checkout discovery has no root manifest and loads with
  `LoadPurpose.Ordinary` (`compiler/drive_core/workspace/discover.bd` `pkg_checkout_purpose` / `pkg_resolve_purpose`).
- `<out_dir>`: fresh non-existent output directory (CI passes a new path per run). The tool calls
  `std.sys.Fs.make_dir_all(out_dir)` and writes **exactly the 13 files** below and nothing else.
- `<db_dir>`: K2 store and query cache root for this run (fresh per run in CI). `parse_args` is called
  with `["--db", db_dir, "check"]` so `inv.db` is `db_dir`, K2 store is `<db_dir>/k2`, and query/close
  caches are `<db_dir>/k2-cache` (`compiler/drive/qv2/capture.bd` `k2_store_dir` / `k2_cache_dir` leaves
  `"k2"` and `"k2-cache"`, and `compiler/query/session.bd` `QuerySession.open`). No cache or `.bdc`
  directory is written under `<closure_root>`.

Exit status:

- `0`: all 13 files written and every row of the `## Cross-checks` table in `summary.md` is `PASS`.
- `1`: all 13 files written (`summary.md` last), but at least one cross-check failed (or a pass failed).
- `2`: wrong CLI usage, or an unrecovered filesystem I/O / UTF-8 failure while reading/writing outputs.

## Exact 13 output files (sorted byte-lexicographically, `LC_ALL=C`)

The single source of truth in Bloody is `expected_export_files()` in `src/textutil.bd`; CI repeats the
same sorted list in shell and compares `find` output against it.

1. `ast-files.tsv`
2. `ast-items.tsv`
3. `expansion-sites.tsv`
4. `expansions-sources.txt`
5. `expansions.tsv`
6. `layout-hashes.tsv`
7. `layout-omissions.tsv`
8. `manifest-batches.tsv`
9. `manifest-claims.tsv`
10. `manifest-packages.tsv`
11. `module-graph.tsv`
12. `summary.md`
13. `workspace-manifest.tsv`

`summary.md` is written last so every run that reaches the writer leaves all 13 files on disk for
`actions/upload-artifact` even when a cross-check fails.

### Shared text conventions

- Encoding UTF-8, LF line endings only. Before every `write_text` the tool checks that the text ends
  with `\n` and contains zero `\r` bytes; violations are counted and fail the cross-check table.
- Every `.tsv` file is verified before writing by a byte-level scanner (`validate_tsv` in `src/textutil.bd`):
  exact tab count `cols - 1` on every line including the header, exact data-row line count, no empty
  interior lines, no `\r`, trailing `\n`.
- Every `str` field placed into a TSV cell passes through `tsv_escape`: `\` → `\\`, tab → `\t` (two ASCII
  characters), LF → `\n` (two ASCII characters), CR → `\r` (two ASCII characters). Unambiguous and
  reversible; paths, namespaces, labels, and names in this closure contain none of these escapes in
  practice (verified by the validator).
- Determinism: no timestamps, durations, hostnames, process ids, pointer addresses, or absolute
  checkout/db/temp paths are ever written into any file (durations and progress go to stderr only).
  The tool also checks each file body for occurrences of `closure_root`, `out_dir`, and `db_dir` before
  writing; CI additionally runs `! grep -rF "$RUNNER_TEMP" out1` on the output directory. Maps are
  never emitted by iteration order: rows or keys are collected into vectors and sorted with explicit
  `std.Ordering` comparators before emitting.

### 1. `workspace-manifest.tsv` (3 columns)

Header: `index	member	is_default`

Decoded from `<closure_root>/workspace.bd` via `bloody.drive_core.pkg_workspace_decode`
(`compiler/drive_core/workspace/manifest/parse.bd:998`). One row per `WorkspaceManifest.members` entry
in written order; `index` is 0-based written position; `is_default` is `1` if the member string is in
`WorkspaceManifest.default` else `0`. CI writes the 6 closure members in the order
`std`, `compiler`, `pkg/core`, `pkg/binfmt`, `pkg/diff`, `pkg/verify`, so 6 rows are expected.

### 2. `manifest-packages.tsv` (11 columns)

Header: `path	name	trust	src	entry	version	caps	test_caps	ffi_symbols	deps	test_deps`

For each `member` in `workspace.bd` `members`, reads `<closure_root>/<member>/package.bd` and decodes it
with `bloody.drive_core.pkg_decode` (`manifest/parse.bd:921` — `bdc`'s own manifest schema decoder, not
a hand parser). Sorted by `path` ascending.

- `path`: `<member>/package.bd` (checkout-relative, e.g. `compiler/package.bd`, never an absolute path).
- `trust`: `user`, `compiler`, or `std` for `bloody.PackageTrust.User` / `.Compiler` / `.Std` (`compiler/ir/trust.bd:10`).
- `caps` / `test_caps`: `none` when `Option.None`; otherwise comma-joined `bloody.drive_core.pkg_cap_word`
  (`manifest/parse.bd:272`) of each `Cap` in **written order**. `caps: []` in a manifest decodes to
  `Option.Some([])` and renders as an empty cell (distinct from `none`, preserving Model B written-empty
  vs omitted distinction). Cross-check: zero commas inside individual `pkg_cap_word` strings.
- `ffi_symbols`: comma-joined `ffi.symbols` if `ffi` is `.Some`, else `-` (empty `.Some` symbol list → empty cell).
- `deps` / `test_deps`: comma-joined `DepSpec.name` in written order.

### 3. `manifest-batches.tsv` (9 columns)

Header: `package_path	batch_index	batch_name	marks	is_test_mark	include	exclude	include_count	exclude_count`

Decoded `PackageManifest.batches` (`manifest/parse.bd:97` `Batch`). `package_path` sorted ascending as in
`manifest-packages.tsv`; `batch_index` is 0-based written order within that package.

- `marks`: comma-joined variant words `Early`, `Group`, `Leaf`, `Test` (`ManifestMark` in
  `compiler/drive_core/workspace/manifest.bd:22`) in written order.
- `is_test_mark`: `1` if `ManifestMark.Test` is in `marks` else `0` (same predicate as
  `manifest_batch_is_test`, `manifest.bd:65`, computed directly on `Batch.marks`). Cross-checked against
  `ManifestFile.is_test` on `LoadPurpose.Test` `pkg_discover_for` claims for every claimed file claimed by
  an explicit batch (`manifest.bd:188–194` sets `ManifestFile.is_test = manifest_batch_is_test(b)`).
  Packages without `batches` (`pkg/core`, `pkg/binfmt`, `pkg/diff`) use loader-implicit and inferred
  batches (`pkg_plan` `manifest.bd:1796–1814`) which have no `Batch` row in `package.bd`; their claimed
  file counts and `is_test` counts are reported in `summary.md` rather than expected in `manifest-batches.tsv`.
- `include` / `exclude`: comma-joined `b.include` / `b.exclude` strings in written order (checked to
  contain no `,` so comma-splitting recovers the exact list), `include_count` = `b.include.len()`,
  `exclude_count` = `b.exclude.len()`. Cross-check re-splits emitted `include`/`exclude` fields and
  compares lengths with `include_count`/`exclude_count`.

### 4. `manifest-claims.tsv` (5 columns)

Header: `path	package_root	package_name	batch	is_test`

Rows are `LoadPurpose.Ordinary` claims from `bloody.drive_core.pkg_discover_for` (`discover.bd:494`,
called with `mut disk` from `bloody.drive_core.system_disk()`), defensively filtered to files under the
6 `workspace.bd` member directories (each path must match exactly one non-empty member prefix).
`package_root` is the member directory (e.g. `compiler`), `package_name` is that member's decoded
`PackageManifest.name` (e.g. `bloody` for `compiler`, `bloody_core` for `pkg/core` — directory root and
package name are distinct concepts). `is_test` is `ManifestFile.is_test` (`0` for every Ordinary row;
cross-checked `0` in tool). Sorted by `path` ascending.

In parallel the pass also calls `pkg_discover_for` with `LoadPurpose.Test` to build in-memory
`path → (batch, is_test)` maps used for `ast-files.tsv` columns `batch` and `is_test_batch` and for the
`.Test` mark cross-check above. Both maps are also used to reconcile `Ordinary` vs the 1,529 filename set
in `summary.md` with exact sorted symmetric-difference path lists.

### 5. `ast-files.tsv` (20 columns, exactly 1,529 rows)

Header: `path	row_kind	batch	is_test_batch	in_ordinary	parse_ok	ns	scopes_count	items	members	items_plus_members	exprs	types	pats	derive_attrs	unattributed_members	attr_nodes	contracts	size_bytes	diag_count`

File set is W1's filename filter over the 6 roots (`std.sys.Fs.list` recursive walk skipping non-files;
`.bd` suffix and not `_tests.bd` and not `_test.bd` — `tools/closure-inventory/src/main.bd` walk rule):
1,523 module `.bd` files plus the 6 `package.bd` manifests = **1,529** rows, sorted by `path` ascending.

- `row_kind`: `module` or `manifest` (`package.bd`).
- Modules are parsed with `bloody.resolve.parse_for_unit_with_scratch(path, batch, text, mut scratch)`
  (`compiler/resolve/names.bd:70` — the loader's own wrapper, applying `unit_default_ns` so namespace-less
  `std/` modules inherit `"std"`), with one recycled `bloody.parse_scratch_new()` scratch
  (`compiler/syntax/parse.bd:184,194,406` — `scratch.surface` is reused on success only after recycling,
  and already reused internally on refusal, so `parse_scratch_recycle(mut scratch, move tree)` is called
  on success only and strictly after every field and item has been extracted). `batch` passed to parse
  is Test-claims `batch` (equal to Ordinary `batch` for all Ordinary-claimed files).
  `parse_data_expr(text)` (`compiler/syntax/parse.bd:625`) parses the 6 `manifest` rows (`s.ns` recorded
  verbatim — `""` for data expressions — and arena counts read from `s`; `items`/`members` are `0`).
- `batch` (`module`): Test claims `batch` (`-` only if absent from both Test and Ordinary claims, which is
  also counted). `batch` (`manifest`): `-`. `is_test_batch` (`module`): `1` if Test claims
  `ManifestFile.is_test` else `0` (`manifest`: `0`).
- `in_ordinary`: `1` if `path` is in Ordinary `pkg_discover_for` file claims else `0` (manifest rows are
  `0` because manifests are data files, not claimed modules).
- `derive_attrs`: count of `a.path == "derive"` across `it.attrs` of `s.items` and `s.members` only.
- `attr_nodes`: sum of `it.attrs.len()` across `s.items` and `s.members` only (matches `ast-items.tsv`
  `attr_count` sum — parameter/field/variant attributes are not in `it.attrs` and are intentionally not
  mixed in so the cross-file sum identity holds).
- `contracts`: sum of `it.contracts.len()` across `s.items` and `s.members` (matches `contract_count` sum).
- `size_bytes`: `text.len` (UTF-8 byte length). `diag_count`: `0` when `parse_ok == 1`, else `diags.len()`
  from `bloody.Rejected`. First error codes are printed to stderr when a parse fails.

`summary.md` also reports an AST summary side-check of `compiler/eval/interp_test.bd` (excluded from the
1,529 filename set by its `_test.bd` suffix, but claimed by production batch `eval` under
`LoadPurpose.Ordinary`).

### 6. `ast-items.tsv` (21 columns, module rows only)

Header: `path	bucket	index	owner_index	kind_index	kind	ns	name	name_lo	name_hi	span_lo	span_hi	head	vis	private_item	generic_arity	attr_count	derive_arg_count	member_count	contract_count	fields_or_variants`

One row per `SurfaceItem` in `s.items` (`bucket = item`) and per `SurfaceItem` in `s.members`
(`bucket = member`) for every `row_kind == module` file. Emitted sorted by `path` ascending (files
already sorted), `bucket` with `item` before `member`, and numeric `index` ascending.

- `index`: 0-based position in `s.items` or `s.members`.
- `owner_index`: `-1` for `item` rows; for `member` rows the owning `s.items` index computed by resolving
  `SurfaceMemberId` via `bloody.Ordinal.index(mid)` (`surface.bd:34–38`) across the `members` lists of
  `Trait`, `Service`, `Layer`, `Impl` top-level items.
- `kind_index` / `kind`: identical 15-variant table and order to W1 `tools/closure-inventory/src/astscan.bd`
  (`item_kind_names` / `item_kind_index`): `Fn`(0), `Struct`(1), `Enum`(2), `Const`(3), `Test`(4), `Sig`(5),
  `Trait`(6), `Service`(7), `Layer`(8), `LayerLet`(9), `Bundle`(10), `Impl`(11), `DerivedImpl`(12),
  `Alias`(13), `Cleanup`(14).
- `ns`: `it.ns` (namespace in effect for that item, `surface.bd` field doc); `name`: `it.name`.
- `name_lo`/`name_hi`: `it.name_span.lo`/`.hi`; `span_lo`/`span_hi`: `it.span.lo`/`.hi`; `head`: `it.head`.
- `vis`: `bare` / `pub` / `priv` from `Vis.Bare` / `Vis.Public` / `Vis.Private`.
- `generic_arity`: kind `generics.len()` for `Fn`, `Sig`, `Trait`, `Impl`, `DerivedImpl`; `it.generics.len()`
  for `Struct` and `Enum` (where `SurfaceItem` holds type parameters per `surface.bd` `generics` doc);
  `0` otherwise.
- `attr_count`: `it.attrs.len()`; `derive_arg_count`: sum of `a.args.len()` for `a.path == "derive"` in
  `it.attrs`; `member_count`: `members.len()` for `Trait`/`Service`/`Layer`/`Impl` else `0`;
  `contract_count`: `it.contracts.len()`; `fields_or_variants`: `fields.len()` for `Struct`,
  `variants.len()` for `Enum`, else `0`.

Internal cross-checks (fail run on nonzero): per-file `sum(member_count) == s.members.len()`,
`unattributed_members == 0`, duplicate/dangling `SurfaceMemberId` owner references `== 0`, owner member
list counts matching `member_count`, `span_lo <= span_hi <= text.len` and `name_lo <= name_hi <= text.len`,
global per-kind sum == `ast-items` row count == sum of module `items_plus_members`, `ast-items` row count
== sum over all rows of `items_plus_members` (manifest `items_plus_members` is `0`), `attr_count` sum ==
`attr_nodes` sum, `contract_count` sum == `contracts` sum, and `derive_arg_count` sum == `raw_arg_count` sum.

### 7. `expansion-sites.tsv` (9 columns)

Header: `site_id	path	bucket	item_index	span_lo	span_hi	families	raw_arg_count	stub_ids`

One row per `a.path == "derive"` attribute in `it.attrs` over `s.items` and `s.members` of every module
row in `ast-files.tsv` (1,523 module files; manifest rows have no `it.attrs` items and contribute `0`).
`site_id` is sequential `0..N-1` in `(path, bucket(item before member), item_index, written attr order)`
order. Cross-checked: `N == sum(derive_attrs)` in `ast-files.tsv` and `sum(raw_arg_count) ==
sum(derive_arg_count)` in `ast-items.tsv`.

- `span_lo`/`span_hi`: `a.span.lo` / `a.span.hi`.
- `families`: comma-joined dotted paths extracted with W1's pure `derive_expr_path`
  (`tools/closure-inventory/src/astscan.bd` `Path` / `Field` / `Applied` cases). Non-path arguments render
  as `~expr` (counted in summary as `non_path_derive_args`). When `a.args.len() == 0` on a `DerivedImpl`
  item, falls back to the `trait_ty` path name (`SurfaceTypeKind.Path`); if still empty, `-`.
- `stub_ids`: comma-joined matching `stub_id` values from `expansions.tsv` (ascending, `-` when empty).

Stub matching: a site's candidate stubs are first those in `expansions.tsv` with the same target file
`path` and `target_label` equal to the site's item `name` (or its last dotted segment; for `DerivedImpl`
with empty item name, `for_ty` path leaf is used). When that local candidate set is empty, a global
candidate lookup by `target_label` is tried (recorded as `sites_matched_via_global_label` so cross-file
`DerivedImpl` forms are visible). Candidates are then filtered to stubs whose derived trait name matches
at least one family token: token equals `trait.label`, token equals `declared_join(trait.ns, trait.label)`,
or full trait dotted name ends with `"." + token` (dot-boundary suffix match so `bind.Pack` and `std.Json`
match their full paths). Site `stub_ids` are sorted ascending and verified in-range and duplicate-free.

`Copy` (`Copy` / `std.Copy` on struct/enum heads) and `Clone` (`Clone` / `std.Clone`) are skipped before
stub creation (`compiler/ingest/frozen_bind.bd` claim extraction skips `derive_copy_marker` on nominal
heads and `derive_clone_marker`, `compiler/resolve/items.bd`); `@derive(Copy)` also sets the ownership
`Copy` bit in resolve (`compiler/resolve/items.bd` `derive_copy_marker` / `nominal_ownership`) rather
than running a deriver. Therefore pure `Copy`/`Clone`-only `@derive` sites legitimately have **0** stubs.
This is reported, never treated as a cross-check failure. Instead conservation is cross-checked:
`linked_stubs_unique + unlinked_stubs == total stubs M`, plus union-count vs backlink-count agreement.

### 8. `expansions.tsv` (8 columns) and 9. `expansions-sources.txt`

Header of `expansions.tsv`: `stub_id	file	target_name	derive_site_key	part_count	payload_bytes	content_hash_hex	linked_site_count`

What one row is: one **primary derive stub** in the admitted catalog (`entries` from `pin.entries()`):
a bound member whose `DefKind` is `Impl` with `derive_site: .Some(site)`, `!derive_site_is_companion(site)`
(i.e. not a `~comp:` placeholder), and `ops.len() == 0`. This is the exact predicate `stage_expand`
(`compiler/query/stage/expand.bd` `expand_stub_trait` and `stage_expand`) uses to decide whether a
`Phase.Expand` product runs `derive_impl` and answers `.Generated`:
- `~comp:` companion placeholders (`companion_stub_of`) resolve their single entry out of the primary
  stub's `GeneratedBatch` (`stage/expand.bd` and `compiler/query/ingest.bd` `resolve_companion_content`),
  so they are counted (`companion_placeholder_stubs`) and their generated parts are already present in
  their primary stub's decoded parts — they are not duplicated as separate primary rows.
- `Impl` definitions with `derive_site: .Some` but `ops.len() != 0` make `expand_stub_trait` return `None`
  and `stage_expand` answer `expand_nothing()` (`.Diagnostics` only, no `.Generated`); they are counted
  (`derive_site_nonzero_ops_impls`) and excluded from `.Expand` products so none appear as fake missing
  products.

Scope of committed stub rows: to keep `expansions.tsv` and `expansion-sites.tsv` on the same file set
and keep test-only fixture strings out of committed files, committed primary stubs are those declared
in the 1,523 filename-set module files (`decl_path` in `ast.module_paths`). Primary stubs declared only
in other `.Test`-batch files are counted as an integer (`excluded_non_filename_stub_defs_integer_only`)
in `summary.md`; their source text is never written to committed files.

Stub rows are sorted by `(file, target_name, derive_site, trait_full, id.hi, id.lo)` before `stub_id`
`0..M-1` is assigned (`DefId` allocation is deterministic: `compiler/store_v2/model.bd` `allocate` sorts
`DraftId` handles before assigning sequential ids from `writer`, and store tests assert serial/parallel
identical snapshot ids). `file` is the target nominal's declaring file (via `attached_target` port on
`self_type` → `d.types` → `.Named { def }` → `d.refs` `.External { slot }` → `slot_ids`, matching
`compiler/drive/read/model.bd` `k2_attached` and `compiler/query/ingest.bd` `attached_target_of`),
`target_name` is `bloody.declared_join(target.ns, target.label)`, `derive_site_key` is the verbatim
`derive_site` string (`tsv_escape`d; tabs/newlines escaped), `part_count` is number of decoded output
parts, `payload_bytes` is sum of part byte lengths, `content_hash_hex` is
`compiler.layout_hex(compiler.layout_hash_bytes(payload), 64)` (`compiler/bir/layout_hash.bd:13,18` —
structural hash domain `"bloody.layout.v2"`), and `linked_site_count` is how many `expansion-sites.tsv`
rows list this `stub_id`.

Products are fetched with `pin.expand(base_request, batch_products)` — verbatim
`PinnedCheckout.expand` (`compiler/query/session/observe.bd:77`) — in batches of 512 `Phase.Expand`
products (`bloody.query.member_product(stub_id, bloody_core.Phase.Expand)`), the exact call
`compiler/drive/read/show.bd` `k2_expanded` makes at `show.bd:1006–1007`. `PinnedCheckout.expand` scopes
`request` to `.Roots(products)` and runs the read-only query wave (`stage_expand` + the in-process BIR VM
deriver runner, `Mode.Vm` by default and pinned by `BDC_COMPTIME_NATIVE: "0"`, `BDC_COMPTIME_DIFF: "0"`),
reads `cs.generated(product)` and closes its session. No LLVM or Clang subprocess runs at tool runtime.
Each product is decoded once. If a batch ever faults, it is bisected recursively so unrelated products
still succeed and individual faulting products are counted; missing products and refused parts are
counted and fail cross-checks (`missing_products == 0`, `refused_parts == 0`) with top reasons listed in
`summary.md` for diagnosis.

Each stub's `bytes` (`Vec<u8>`) are formatted with ports of `show.bd` `k2_expanded_source` (`:952–985`),
`k2_expanded_one` (`:919–938`), `k2_expanded_companion_row` (`:940–950`), and `model.bd`
`k2_def_presentation` / `k2_print_def` / `k2_display` (`compiler/drive/read/model.bd:74,78–101`), using only
`pub` callees:
1. `bloody_core.unpacked<bloody_core.DefContent>(bytes)` and `bloody.query.decode_generated_contents(content)`
   (`compiler/query/ingest.bd:419`) give ordered `(Option<output_index>, DefContent)` parts (primary as
   `.None`, companion entries as `.Some(index)`). The legitimate empty batch `~outs:0:` with `0`
   companions yields `0` parts (`show.bd:963–967`); any other empty contents is a refused part.
2. Each part `content` is decoded via `bloody.query.decode_form(owner_name, content)`
   (`compiler/query/ingest.bd:356`) — `owner_name` is the stub's `DefName` for `.None` parts and the
   companion's `DefName` for `.Some(want)` parts, looked up by the companion `DefId` found through
   `parse_primary_derive_site(site).companions` `(declared_idx, trailing_slot)` → `stub_slots[trailing_slot]`
   (where `stub_slots` is `[as_id(lineage) for Follow, zero DefId for Pinned]` over the stub's
   `MemberInput.targets`, matching `compiler/drive/read/lazy.bd:97–101`).
3. `bloody.ingest.hydrate_slot_draft(member.form, member.targets)` hydrates the generated `Def`, open
   nodes, and slots. `slots` presentation strings map `Target.Follow` via `DefId` → `display`
   (`declared_join(ns, label)` from catalog `entries`, with fallback cache) or `""` on miss, and
   `Target.Pinned` via `bloody.drive_core.short_hash(def)` (`show.bd:927–933`).
4. `bloody.print.print_open(draft.def, pres, draft.open)` (`compiler/print/print.bd:64`) formats each
   definition deterministically (4-space indents, `;`-free canonical text) with `Presentation`
   (`docs`, `locals`, `type_params`, `member_docs` from `FormSidecar`; `locals` flattened from
   `side.op_params` when `Trait`/`Service` has `defaults: .None`, exact `model.bd:90–93`). Part text is
   `printed.text` verbatim (not prefixed with `// @derive` headers — parts and `part_count` make each
   item explicit and byte-addressable).

`expansions-sources.txt` is a length-framed binary-safe text format (line feeds are structural; part
payload bytes are exact and may themselves contain newlines). Exact byte layout:

1. File magic line: `ORACLE_EXPORT_EXPANSIONS_V1\n`
2. For each stub in `stub_id` order `0..M-1`:
   - Header line: `STUB <stub_id> <part_count> <total_payload_bytes>\n` (single spaces, decimal `u64`)
   - Lengths line: `<len0> <len1> ... <len_{part_count-1}>\n`, or `-\n` when `part_count == 0`
   - Payload: the exact concatenation of the `part_count` part texts with **no** separator bytes added
     between parts (total byte count `total_payload_bytes`, equal to `sum(len_i)`), immediately followed
     by `\nEND\n` (5 bytes: `0x0A` `'E'` `'N'` `'D'` `0x0A`).

Before `expansions-sources.txt` is written, the tool parses every constructed block back out of its byte
buffer using `parse_u64_dec` and byte slicing and verifies that:
- `total_payload_bytes` equals `sum(len_i)` and equals `payload.len` (`str.len` is UTF-8 byte length);
- re-slicing the payload with cumulative offsets reproduces every `parts[i]` byte-for-byte (`==`);
- re-concatenating the framing lines around the sliced payload reproduces the block byte-for-byte.
Cross-checks require `0` framing round-trip failures, `written_payload_bytes` equal to the sum of
`payload_bytes` in `expansions.tsv`, and `expansions-sources.txt` block count equal to `M`.

### 10. `module-graph.tsv` (4 columns)

Header: `edge_kind	from	to	count` (`count` decimal `u64`), sorted by `(edge_kind, from, to)` ascending.
`edge_kind` is one of `file`, `namespace`, `package` (byte-sorting puts `file`, then `namespace`, then
`package`). All `count` values are aggregated integer sums (duplicates collapsed by key before emit).

Bloody has no `import` statement; cross-file dependencies are resolved symbol/namespace references.
`module-graph.tsv` exports three explicit edge families:

- `package`: package dependency edges from `LoadPurpose.Ordinary` `PkgProgram.dependencies`
  (`compiler/drive_core/workspace/discover.bd:519–526` pushes `(pkgs[i].id, pkgs[j].id)` while iterating
  `f.manifest.deps` of package `i` and matching dependency `j` — so tuple element 0 is the **dependent /
  importer** package and element 1 is the **dependency** package). Names are resolved through
  `PkgProgram.names` (`Map<PackageId, str>`). Convention: `from` = dependent/importer package `name`,
  `to` = dependency package `name`, `count` = number of `dependencies` pairs for `(from, to)` (aggregating
  repeated pairs). Cross-check: `sum(count)` over `package` rows equals the filtered `dependencies` pair
  count and zero package-name lookup misses occur.
- `file` and `namespace`: resolved proven definition-use edges computed with the same `Def.refs` use-graph
  model as `bdc`'s `map` (`compiler/drive/read/graph_map.bd` `k2_use_graph` and `k2_ref_row`):
  - Source definitions: admitted catalog `entries` (`pin.entries()`) whose `DefName` maps through `decls`
    (`V2Decl.name` → `d.path`) to a path in `LoadPurpose.Ordinary` module file claims. Note `DefId`
    association uses `DefEntry.id` matched by `DefName` and slot targets: `V2Decl.lineage` is ingest
    lineage, whereas in K2 `MemberInput.targets` `Target.Follow { lineage }` is constructed by `decode_form`
    as `as_lineage(content.slots[next])` (`compiler/query/ingest.bd:340–352`), so `as_id(lineage)` on a
    member target recovers the exact target `DefId` (matching `lazy.bd:97–101`). `V2Decl.lineage` is never
    mistaken for a K2 `DefId`.
  - Each source member `m = pin.member(id)` is hydrated once (`hydrate_slot_draft`), and `slot_ids` are
    `m.targets` follow `as_id(lineage)` or zero `DefId` for pinned targets (`lazy.bd:97–101`).
  - Per-ref `bits: Vec<u8>` start at `K2_USE_BODY` (`4u8`) and OR in `K2_USE_CALL` (`1u8`) for `.Call`
    `callee`, `K2_USE_BODY` for `.Def` `target`, and `K2_USE_IFACE` (`2u8`) for `.StructInit`/`.EnumInit`
    `ty` and `.Named` `types` entries — verbatim `graph_map.bd:79–91`. Only `DefRef.External { slot }`
    entries resolve (`graph_map.bd:19–24`), with non-external refs, out-of-bounds slots, zero pinned
    slots, and zero-mask refs counted separately.
  - Per source definition `src_id`, targets are deduplicated in a `Set<DefId>` (equivalent to
    `k2_graph_add` merging a `(from_def, to_def)` key once, `graph_map.bd:26–31`), self-edges skipped,
    and the proven mask `K2_USE_CALL | K2_USE_IFACE | K2_USE_BODY | K2_USE_DOT` (`1|2|4|8 = 15u8`,
    `graph_map.bd:6–12, 471`) applied. Scope note: the extra open-dot-site pass of `map`
    (`graph_map.bd:96–126`, which adds routed single-target `K2_USE_DOT` edges from `dot_sites`/`dots`)
    is not added from `Def.refs` alone; `summary.md` records total `draft.dots` candidates seen so W7
    can account for that difference class if slice 3's chosen edge definition wants it listed.
  - `to_path` resolution: `file_of_def` (target `DefId` → declaring `d.path`), else target `DefName` via
    `pin.name(tid)` looked up in `decls` name→path map, else unresolved (counted, never guessed). Target
    namespace `to_ns` comes from `DefName.ns` (cached `DefId → DefName`), or unknown (counted).
  - For each distinct proven `(src_def, tid)` pair exactly one disjoint bucket is incremented, giving
    exact conservation invariants verified in the cross-check table:
    `distinct_pairs == cross_file_pairs + same_file_pairs + unresolved_file_pairs` and
    `distinct_pairs == cross_ns_pairs + same_ns_pairs + unknown_ns_pairs`. Only cross-file edges
    (`from_path != to_path`) are emitted with `edge_kind = "file"`, and only cross-namespace edges
    (`from_ns != to_ns`) with `edge_kind = "namespace"`; `same_file_pairs` and `same_ns_pairs` are
    reported in `summary.md` so conservation holds visibly. `count` is the number of distinct proven
    source→target definition pairs for that `(from, to)` key (per-pair counting as in `graph_map.bd:480`).

What `MemberInput.targets` means (quoted precisely, not overclaimed as a call graph):
`compiler/query/ingest.bd` documents `MemberInput` as holding "the decoded slot form and the slot
targets", and `pkg/core/store.bd` `DefContent` documents its slots: "Each slot names a definition; only
the snapshot selects its body. Slots are in semantic use order, including repeats, never sorted."
`Def.refs` entries reference slots by index and our file/namespace counts aggregate proven `Def.refs`
external refs (deduplicated per target definition per source definition, with `k2_use_graph`'s `bits`
type flags) rather than counting `m.targets` occurrences directly, so multi-use slots never inflate pair
counts.

### 11. `layout-hashes.tsv` (3 columns) and 12. `layout-omissions.tsv` (2 columns)

Header of `layout-hashes.tsv`: `nominal_name	layout_id_hex	layout_hash_hex`
Header of `layout-omissions.tsv`: `layout_id_hex	reason`

How closed nominal layouts are obtained:
1. `qv2_prepare` (`compiler/drive/query_v2.bd:546`) binds the staged 6-member workspace at an exact
   `PinnedCheckout` (`prep.pin`) and `QueryRequest` (`prep.request`) — the same preparation `show` uses.
   Manifest discovery, AST parse, graph, and expansion passes read through this pin. A full `.Workspace`
   `pin.accept` over all test-bearing modules was measured to take ~789 s per run in CI, so the full
   `.Workspace` publication check is intentionally avoided.
2. Root products are exact `member_product(id, Phase.Link)` products built from `DefId`s selected from
   bound-pass `layout_cands` (`bloody.drive.main` matched by `full_name` for its exact `DefId`, plus up to
   32 evenly spaced non-generic `Fn` candidates, deduplicated by `DefId` — no ambiguous `ns.label`
   re-resolution). `req` is `base_req.clone()` (`Qv2Prepared.request`, which already carries
   `close_target_key` runtime roots, `pkg_meta` parameters, `domains`, `ban`, `cache_dir`, and
   `copy_answers = false`) with:
   - `req.parameters.insert(bloody.query.close_root_mode_key(), bloody_core.packed<bloody.query.LinkRootMode>(.FunctionCone))`
   - `req.scope = .Roots(products.clone())`, `req.copy_answers = false`, and default `req.index` (as in
     `query_prove`).
   Setting `close_root_mode_key()` is essential: `qv2_request` never inserts it, and `copy_parameters`
   (`compiler/query/wave.bd:142–146`) defaults it to `.BinaryEntry`, under which `entry_link_root_check`
   (`compiler/query/stage/entry_needs.bd:564–583`) enforces `"a binary entry must be pub"` on private
   functions with `needs` and fails the session (`entry_needs.bd:543,554–556`). `FunctionCone` skips
   that binary-entry authorization (`entry_needs.bd:580`, doc at `:563`), matching `query_prove`
   (`compiler/drive/profile/query_prove.bd:394–414,435–439`).
3. Because `qv2_prepare` staged on an in-memory cursor and `QuerySession.open` (`recover_tip`) opens the
   on-disk branch tip, a scoped `pin.accept(req)` over ONLY those bounded `.FunctionCone` `.Link` roots
   runs `QuerySession.check` on them and publishes their snapshot when clean (fast — small cone, not
   `.Workspace`). Then `QuerySession.open(store_dir)` + `owner.checkout(stamp.snapshot)`
   (`compiler/store_v2/disk/admit.bd:412`, `pub`) + `Snapshot.id` root digest equality verification
   guarantees the reopened `Session` is at that exact snapshot, and `QuerySession.inspect(move owner, req)`
   (`observe.bd:226`) opens the read-only session whose `cs.selected` holds all scope products
   (`observe.bd:233–237`). Per-run `store_dir` is `"$db_dir/k2"` for the exact per-run `db_dir` passed to
   that invocation (`k2` leaf at `compiler/drive/qv2/import.bd:20,24`).
4. The session's `cs.is_clean()` and `cs.result.issues.len()` are recorded (`session.bd:295`). If unclean,
   up to 20 issue `why` strings via `bloody.drive_core.render_why_human` are reported and layout fails
   fast after `cs.close()` instead of calling `cs.closed` on an unsettled wave. When clean,
   `cs.closed(product)` (`close.bd:758`) is called for each product **on the same `cs`** (as in
   `query_prove.bd:435–439`), with start/finish progress and exact `QueryFault` tag names on stderr for
   every root, then `cs.close()`. `cs.closed` also enforces `live_fence` `is_clean()` and empty pending
   wave (`session.bd:390–399`). Overlap cross-check keys in both `sample_map` and `row_hash_by_lid` are
   `lid_hex_of` strings, and separate cross-check rows assert `overlap_missing == 0` and
   `overlap_hash_mismatches == 0` in addition to the combined check.
5. For each returned `ClosedBundle`, the pass merges `prog.nominals` into a union
   `Map<LayoutId, NominalLayout>` (cloning a `NominalLayout` only on first insertion of its `LayoutId`)
   and `union_order` (`LayoutId` deduplicated, order-independent union), then releases the bundle each
   iteration so peak memory stays bounded. Labels use the `prof_k2_def_row_label` recipe
   (`compiler/drive/labels/nominal.bd:5–11`): `prog.def_rows` lookup of `layout_id_hash(lh)` → row `r` →
   `prog.sigs.names[r.to_u64()]` cleaned by `bloody.ingest.vis_label` (`name_key.bd:100`); when a
   `LayoutId` is labeled in multiple bundles, the lexicographically smallest non-empty label wins.
   Unlabeled `LayoutId`s fall back to `~unlabeled-<layout_hash_hex>` and are counted in `summary.md`.
5. `bloody.link.nominal_structural_hashes(union_nominals, union_order_sorted.view_of())`
   (`compiler/link/prepare_direct/finish.bd:251`, wrapper over `compiler.compute_nominal_layouts` at
   `finish.bd:239` and `compiler/bir/layout_hash.bd:416`) is called once on the deduplicated union with
   `union_order` sorted by `layout_id_hex` (`bloody.Hash.hex(bloody.link.layout_id_hash(lh))`,
   `compiler/ir/hash.bd:53`, `compiler/link/prepare.bd:123`). `layout_hash_hex` is
   `compiler.layout_hex(sh, 64)` (64 hex digits). One row per hashed `LayoutId` in `layout-hashes.tsv`,
   sorted by `(nominal_name, layout_id_hex)` ascending; omitted `LayoutId`s (present in `union_order` but
   absent from the returned map) get a row in `layout-omissions.tsv` with a reason string. As an
   independent cross-check, per-bundle `nominal_structural_hashes` results from the first 4 closed
   bundles are compared by `LayoutId` against the union hash result (overlap count must be > 0 and hash
   disagreements and missing overlaps must be 0).

**Generic / monomorphization policy:** `BirTypeNode` (`compiler/bir/types.bd`) has no type-parameter
variant — its cases are concrete structural shapes (`Unit`, `Bool`, `Scalar`, `Struct`, `Enum`, `Tuple`,
`Array`, `Slice`, `Str`, `Buf`, `Fn`, `Closure`, `Simd`, `View`, `Mut`, `RuntimeCell`). `layout_hash` is
structural, target-independent, content-hash independent, and defined **only on closed (fully
substituted, monomorphized) nominals** (`layout_hash.bd` module contract and `nominal_structural_hashes`
FailClosed interning). Therefore `layout-hashes.tsv` exports hashes of closed monomorphized nominal
layouts present in the closed bundles (every non-generic nominal that appears in closure cones has its
canonical layout hash; generic nominals appear under their concrete instantiations' `LayoutId` and row
label). Uninstantiated generic type declarations have no parametric `layout_hash` in `layout_hash.bd` —
that is a property of the compiler's `layout_hash` surface and is documented here and in `summary.md`
for W7 (`DIFFS.md` candidate note if slice 4 also wants per-uninstantiated-generic source rows, which
can be joined against `ast-items.tsv` `Struct`/`Enum` rows with `generic_arity > 0`).

**Strict layout cross-checks:** union hash call succeeds, `layout-hashes.tsv` row count equals the
`nominal_structural_hashes` result map size, `hashed_rows + omitted_rows == union_order_count`,
`omitted_rows == 0` (`layout-omissions.tsv` header-only file emitted when 0 omissions), `layout_rows > 0`,
`layout_id_hex` values unique, hex widths 64 chars, and overlap consistency checks pass.

### 13. `summary.md`

Deterministic Markdown containing:
- Method table (each oracle's entry points and `file:line` citations) and generic layout policy.
- Export inventory (all 13 filenames and their measured row/block counts, read from the pass counters).
- `Ordinary` vs `1,529` filename-set reconciliation: exact measured counts, `in_ordinary`/`is_test_batch`
  table, and full sorted path lists of every difference direction (both module-to-module and including
  manifests), plus the `interp_test.bd` side-check AST summary.
- Check/session wave cleanliness (`true`/`false` from `cs.is_clean()`, issue count; issue samples when unclean).
- Derive expansion summary: stub/placeholder counts, products fetched/missing/wave calls, parts and
  payload byte totals, `sites_with_stubs` vs `sites_without_stubs`, marker-only `Copy`/`Clone` 0-stub count
  and non-marker 0-stub count, excluded non-filename stub integer count, 0-stub breakdown by `families`
  (top 25 with counts, plus distinct group count), up to 25 non-marker 0-stub samples, non-path arg count,
  unlinked stub count and sample unlinked stubs, top refused-part reasons if any.
- Graph summary: per-`edge_kind` row counts and `count` sums, all conservation counters, ref/slot/hydration
  diagnostics, and the edge-definition explanation.
- Layout summary: candidate names, roots in scope, roots closed, close fault tags, stop reason, union
  `LayoutId` count, hashed/omitted/unlabeled rows, overlap comparison count, and monomorphization note.
- `## Cross-checks` table (`name`, `expected`, `actual`, `status` `PASS`/`FAIL`) — the single source of
  truth for the exit code (`0` iff every row is `PASS`).

## Verified CI measurements recorded so far

Measured from earlier CI runs of this tool (also cited as fixed reference notes in generated `summary.md`;
live tables always carry current counters):

- Manifest pass (commit `406dfbdd` run 1, 69 ms): `ws_rows=6`, `pkg_rows=6`, `batch_rows=61`, Ordinary
  `ord_claims=1520` (exact 1,520 `LoadPurpose.Ordinary` module claims), `test_claims=2911`, `errors=0`.
- AST pass (2.6 s): `files=1529`, `modules=1523` (+6 manifests), `items_rows=62572`, derive sites `4231`,
  `parse_err=0`.
- Bound pass (8.7 s over all 108,685 catalog entries including test entries): `graph_hydrate_faults=0`.
- Expansion pass scoped to the 1,523 filename module set (commit `24f594c8` run 1): **78.3 s** (down from
  326 s before scoping), `stubs=3582`, `fetched=3582`, `none=0`, `refused_parts=0`, `parts_sum=3602`,
  `linked_stubs_unique=3582`, `unlinked_stubs=0`, `sites_with_stubs=2201`.
- Zero-stub `@derive` sites in that run were **100% `Copy` markers**:
  `sites_without_stubs=2030` = `marker_only_zero_stub_sites` **2,030**, `non_marker_zero_sites` **0**,
  broken down by `families` as **`Copy` = 2,029** and **`std.Copy` = 1** (2,029 + 1 = 2,030). Every
  non-marker family produced stubs. This confirms the 2026-12-26 maintainer hybrid-derive ruling that
  `Copy` is a native ownership marker producing zero impl outputs (skipped in stub claims at
  `compiler/ingest/frozen_bind.bd` via `derive_copy_marker` and applied as `DeclOwnership.Copy` in
  `compiler/resolve/items.bd`).
- `Copy` marker background: W1's `derive-families.tsv` counts 3,251 `Copy` and 2 `std.Copy` positional
  `@derive` args; `sites_with_stubs=2,201` and `sites_without_stubs=2,030` partition the 4,231 `@derive`
  sites cleanly (`2,201 + 2,030 = 4,231`, cross-checked by `expansion_sites_match_derive_attrs_sum`).

## CI workflow behavior

`.depot/workflows/oracle-export.yml` (`oracle-export` job on `depot-ubuntu-24.04-4`):

1. Builds `bdc-final` via `./.depot/actions/build-bdc-final` and installs `clang-23`/`lld-23`/`libclang-rt-23-dev`
   via `./.depot/actions/install-clang-23` (clang links the tool binary).
2. Stages `$RUNNER_TEMP/oec-build-ws` with the 6 closure members plus `tools/oracle-export` (7 `workspace.bd`
   members, no root `package.bd`) and builds `oracle_export.main` with `bdc-final` (`build --dev` — native
   dev-backend binary; non-`--dev` `build` rejects at `[lower]` `stage_ids` with unbound compiler stage
   root `bloody.query.conduct_close_full` when an external tool links `bloody`). Measured in CI under
   `--dev`: manifest pass ~0.07s, AST pass over 1,529 files ~2.6s, bound graph/stub pass ~8.7s — `--dev`
   is native code, not an interpreter; batch wave setup dominated expansion time and is reduced by
   scoping to closure stubs and 512-product batches.
3. Stages **two separate fresh source trees** `$RUNNER_TEMP/closure-ws-1` and `$RUNNER_TEMP/closure-ws-2`
   (each containing only the 6 closure packages and the 6-member `workspace.bd`, no root `package.bd`,
   and verified free of `.bdc`), and runs the binary once into fresh `<out>` with a fresh `<db>` for each
   run. Because run 1 and run 2 have different `closure_root` paths and different `db` paths and both
   outputs must be byte-identical (`diff -r`), the determinism gate also proves outputs contain no
   source-tree or database absolute paths.
4. Uploads artifact `oracle-exports-output` (`if: always()`) with `out1`, `out2`, and run logs.
5. Reproducibility gate (`id: repro`): exact 13 regular files in `out1` and `out2`, zero `$RUNNER_TEMP`
   substrings, `diff -r out1 out2` empty, and both tool exit codes `0`.
6. Committed-baseline drift gate (`if: always()` so it always reports): per-file `diff -u` against
   `bootstrap/oracle/exports/<name>` for all 13 files, printing exact regeneration instructions on drift.

To seed or update the baseline: download artifact `oracle-exports-output` from a CI run whose `repro`
step succeeded, copy the 13 files from `out1` verbatim into `bootstrap/oracle/exports/` (never hand-edit
numbers), commit with a Conventional Commit naming the CI run id, push, and confirm both `repro` and the
baseline diff gate pass alongside `ci / check`, `ci / migration-audit`, `ci / ci-merge-gate`, and
`kaizen-check`. Never merge from this workflow.
