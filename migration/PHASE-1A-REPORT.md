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

### Open validation work (closed 2026-12-26, plan C3)

All Phase 1a finish suites from `PHASE-1A-FINISH.md` section 7 and plan C3 ran
in Depot CI on the `bdc-final` artifact **built and published from `main`** by
`build-bdc-final.yml` at commit `7453557abf4b0074801fab91c651c93367a65c1f` (merge of PR #7).

- Published release tag: `bdc-final-7453557abf4b` (assets `bdc-final-linux-x86_64` and
  `bdc-final-linux-x86_64.sha256`; release URL
  `https://github.com/awfixer/bloody/releases/tag/bdc-final-7453557abf4b`).
- Build provenance on `main`: Depot umbrella run `ps_k55kpclxhf` (commit `7453557abf4b0074801fab91c651c93367a65c1f`),
  `build-bdc-final` attempt `gt0chcl28b` and `publish-bdc-final` attempt `95xhgxbfv5`
  (both `success`). Binary reports `bdc 0.0.21 (#12ef2890, store vintage #b3c8c409)` and binary SHA-256 is
  `d65853410dda425e1f338a1c1279c71625a5aad0cdc680c0b2455a350a81a1d1` — identical to C8's measured SHA-256 (section C8 in the 1b report).
- **Every C3 run below downloaded and checksum-verified that published asset**:
  step `Download this commit's bdc-final` has conclusion `success` in all four
  runs, log contains `bdc-final-linux-x86_64: OK` (`sha256sum -c` pass), and every
  `Build bdc-final in-workflow` fallback sub-step has conclusion `skipped`
  (no in-workflow fallback build ran in any of the four runs).
- Lane environment: `BDC_JOBS=2`, `BDC_THREADS=2`, `BDC_TEST_TIMEOUT_MS=120000`
  (`phase1a-suites.yml` job env), default VM comptime unless marked `native`;
  lane deliberately does not run `bdc load .` (per workflow comment `run t5pz8jpt50`).

| Suite / gate | Depot CI run (attempt) | Published compiler / mode | Result |
|---|---|---|---|
| `bdc guide list --json` (jq JSON type check), `bdc guide list`, `bdc guide overview` | `h0q4jpcdzn` (`qr73jg5fpr`) | tag `bdc-final-7453557abf4b`, VM | all 4 commands exit 0 (`Guide list and overview` conclusion `success`) |
| `apps/bbat/bbat_cli_render_tests.bd` (extension/name detection) | `h0q4jpcdzn` (`qr73jg5fpr`) | VM default | **118/118 passed** (0 failed, 0 skipped, 0 refused) |
| `apps/bdc-loc/loc_tests.bd` (renamed from `apps/blood-loc`) | `h0q4jpcdzn` (`qr73jg5fpr`) | VM default | **45/45 passed** (0 failed, 0 skipped, 0 refused) |
| `compiler/syntax/editor_drift_tests.bd` (incl. grammar-name drift case) | `h0q4jpcdzn` (`qr73jg5fpr`) | VM default | **8/8 passed** (0 failed, 0 skipped, 0 refused) |
| `compiler/drive/cli_tests.bd` | `h0q4jpcdzn` (`qr73jg5fpr`) | VM default | **59/59 passed** (0 failed, 0 skipped, 0 refused) |
| `apps/bgrep/types_tests.bd` (`bloody` type rename, item 1c) | `h0q4jpcdzn` (`qr73jg5fpr`) | VM default | **3/3 passed** (0 failed, 0 skipped, 0 refused) |
| `apps/bterm/args_tests.bd` | `h0q4jpcdzn` (`qr73jg5fpr`) | VM default | **12/12 passed** (0 failed, 0 skipped, 0 refused) |
| `apps/bterm/main_tests.bd` | `h0q4jpcdzn` (`qr73jg5fpr`) | VM default | **13/13 passed** (0 failed, 0 skipped, 0 refused) |
| **C3 default 7-suite subtotal** | `h0q4jpcdzn` (`qr73jg5fpr`) | tag `bdc-final-7453557abf4b` | **258/258 passed** |
| Default run guide checks (also run in each of the 4 runs) | `extra` `nw9nsgmtd4`, `native` `1t302db5p2`, `skill` `gfxbcmcns3` | tag `bdc-final-7453557abf4b` | `Guide list and overview` conclusion `success` in all three too |

### Additional display/help, Phase 1b regression, and VM-derive sweep (outside plan C3's 7 named suites)

Also dispatched `tests` override on the same published `bdc-final` tag `bdc-final-7453557abf4b` (initial run
`nw9nsgmtd4`, attempt `w7pg8cf8pb`, VM mode):

| Suite | Result in initial run `nw9nsgmtd4` |
|---|---|
| `apps/bterm/chrome_tests.bd` | 17/17 passed (0 failed, 0 skipped, 0 refused) |
| `apps/bterm/cli_cmds_tests.bd` | 11/11 passed (0 failed, 0 skipped, 0 refused) |
| `apps/bgrep/cli_path_fidelity_tests.bd` | 5/5 passed (0 failed, 0 skipped, 0 refused) |
| `apps/bfd/output_tests.bd` | 32/32 passed (0 failed, 0 skipped, 0 refused) |
| `apps/bdev/bench/cli/suite_tests.bd` | **failed in initial run** (`fail cases=1` at `suite_tests.bd:134`, stale filename hash — see below); with fix on PR #17 branch head **21/21 passed** in run `ttt3p022d3` (attempt `953xk7qx48`, byte-identical binary `d6585341...`) |
| `compiler/drive/std_derive_vm_parity_tests.bd` | 2/2 passed (0 failed, 0 skipped, 0 refused) |
| `compiler/drive/profile/alloc_tests.bd` | 14/14 passed (0 failed, 0 skipped, 0 refused) |
| `std/rt/buf_tests.bd` | 130/130 passed (0 failed, 0 skipped, 0 refused) |
| `std/rt/guard_tests.bd` | 21/21 passed (0 failed, 0 skipped, 0 refused) |
| `std/rt/lockdep_tests.bd` | 30/30 passed (0 failed, 0 skipped, 0 refused) |

The 9 other extra suites all passed (`262/262` cases across them) and the lane's
fail-at-end step (`set -u`, not `set -e` inside loop) still ran every suite and wrote `suite-results.tsv`,
then failed the job at end (`Phase 1a finish suites` conclusion `failure`, run status `failed`) solely
because of `apps/bdev/bench/cli/suite_tests.bd`. That single failure was **caught by this sweep, root-caused
and fixed** (pre-existing Phase 1a rename omission in a test no CI lane ran):

- `suite_tests.bd:134` expected `names == "5457079e17fd4337223bab4da202b6309663d9680e91a705afcc7aac8115fbe3"`
  while `cli_gen_tree` produced names hashing to `a8f4096ec8104c66f5fe6d19e6a200e9e0d26d16cc1c2baf6c8b41a8f78c9209`.
- Python reproduction of `cli_tree_rel` over all 10,000 files (local, no compiler run) proved byte-for-byte:
  `.bd` extensions hash to `a8f4096e...` (exact actual), and the legacy pre-1a 5-letter extension hashes to
  `5457079e...` (exact old constant). `cli_tree_ext` in `corpus.bd` maps 20% to `bd` and its doc comment and
  `cli_tree_ext(708) == 'bd'` assert were updated in Phase 1a; only the hash literal was missed.
- Fix: PR **#17** (`migration/phase-1b-suite-hash-fix`, commit `50c77359`) updates only that one hash literal
  (PR #17 is open for maintainer merge at the time of writing). Green CI verification of the full
  `suite_tests.bd` file: `phase1a-suites.yml` run **`ttt3p022d3`** (job attempt **`953xk7qx48`**) on branch
  head `50c77359` (tree = `main` `7453557a` plus only that one test expectation line) → **21/21 passed**
  (`ok listed=0 picked=21 executed=21 passed=21 failed=0 skipped=0 refused=0`, `Phase 1a finish suites`
  conclusion `success`, `Guide list and overview` `success`). Because branch commits have no published
  release tag, `ttt3p022d3` built `bdc-final` in-workflow (`Download this commit's bdc-final` `skipped`,
  fallback `Build bdc-final` `success`), and its built binary reported the **exact same SHA-256**
  `d65853410dda425e1f338a1c1279c71625a5aad0cdc680c0b2455a350a81a1d1` as `main`-published
  `bdc-final-7453557abf4b` — so the fixed `suite_tests.bd` was verified against a byte-identical
  `main` compiler binary (and `ttt3p022d3` is a fourth independent build matching C8's hash).
  PR #17's own `ci.yml` checks on `50c77359` are also green (10 pass / 0 fail, `suite_tests.bd` outside
  closure roots so `check`/`migration-audit`/selected `compiler-tests` cover it).


- Native-comptime derive run: `1t302db5p2` (attempt `z0dmnsqv5v`),
  input `comptime=native`; log records `comptime input: 'native' (BDC_COMPTIME_NATIVE=1, BDC_COMPTIME_DIFF=unset)`;
  `compiler/drive/std_derive_vm_parity_tests.bd` **2/2 passed** (asserts `pure_count > 0`
  in `Mode.Native` and byte-for-byte parity). Guide checks also green in that run.
- `gen-std-sig` skill run: `gfxbcmcns3` (attempt `z3ng7j0dxv`),
  `tests=apps/bdev/skill/skill_tests.bd`, `flags=-k gen-std-sig` → **21/21 passed**
  (includes live byte-for-byte `std/` and `pkg/` parity against `sh skills/bloody/gen-std-sig`,
  `--exclude-from` rule tests, and `bdev` CLI `gen-std-sig` parse tests). Guide checks green too.
- Comptime input lines recorded by lane: default `comptime input: 'vm' (BDC_COMPTIME_NATIVE=unset, BDC_COMPTIME_DIFF=unset)`;
  extra `comptime input: 'vm' (BDC_COMPTIME_NATIVE=unset, BDC_COMPTIME_DIFF=unset)`; skill `comptime input: 'vm' (BDC_COMPTIME_NATIVE=unset, BDC_COMPTIME_DIFF=unset)`.

Supplemental pre-merge runs on the exact same tree or PR head (cross-reference):

- PR #7 merge tree equality: PR #7 head commit `7771998e` and `main` merge commit `7453557a`
  have the **identical git tree hash** `99f41cd38de038a89d5301971beb3d0c9b136a5a`
  (`git rev-parse 7771998e^{tree}` == `git rev-parse 7453557a^{tree}`). So every PR #7 CI run
  on `7771998e` executed on the exact tree that landed on `main`.
- PR #7 head `58725a3f` pre-merge runs (same source tests, same 7 suites): default 7 suites
  `1m4gs81rs1` (attempt `scd60h0f53`, 258/258 + guide checks); alloc/buf/guard/lockdep
  `0kbdvrfp29` (attempt `7jd0381574`, 195/195 across 14+130+21+30); Native derive `0g4n95f4vq`
  (attempt `0btvwpwjmw`, 2/2); VM derive `krqljr7mv9` (2/2); `gen-std-sig` live parity on earlier
  `main` `b87b0d37` published `bdc-final` `ftsx3bcqgh` (attempt `1wwnbl696j`, 21/21).

Grammar-name drift check (`PHASE-1A-FINISH.md` section 2): the dedicated test case
`editor drift: tree-sitter grammar identity agrees with tree-sitter.json and Zed` in
`compiler/syntax/editor_drift_tests.bd:269` is inside the 8/8 passing `editor_drift_tests.bd`
run above on `main`-published `bdc-final`. It verifies `editors/tree-sitter/grammar.js`
`name: 'bloody'`, scanner export symbols `tree_sitter_bloody_external_scanner_*`,
`editors/tree-sitter/tree-sitter.json` grammar name `bloody`, and Zed `[grammars.bloody]`
`grammar = "bloody"`. Tree source confirmed directly: `grammar.js` line 47 `name: 'bloody'`,
`scanner.c` lines 48–102 `tree_sitter_bloody_external_scanner_*`.

`bench/scheduler-eval` version parse test: **not present** (plan C3 "if present"
condition satisfied by recorded method). Method: `git grep -i version --
bench/scheduler-eval/runner/runner_tests.bd` returns 0 matches; `bench/scheduler-eval/bloody/`
has no test files; `version` fields in `runner/build.bd` record tool `--version` strings
scrubbed for private tokens, not a parsed-version assertion.

Remaining `PHASE-1A-FINISH.md` section 7 gates and item 5 release/install/tarball gates:

- **Zig tool tests and migration self-tests (items 1, 2, 3):** on PR #16 commit `c4f00fec`,
  `migration-audit` run `4wvqs9p3j3` (attempt `rnbmckhvwn`) ran `audit 1a` and `audit 1b`
  (both clean, 0 changes, 0 residue), `zig test migration/bloody-migrate.zig` (**All 7 tests
  passed**, Zig 0.17.1), `sh migration/bloody-migrate-test.sh` (**PASS**: 1a and 1b apply/audit
  fixtures ok), and the new hermetic negative self-test (deliberate whole-word `blood` token in
  a temp git repo caused `audit 1b` to exit `1` with `residue: probe.txt` and `word/display: 1/0`,
  proving C4's negative check permanently in CI). Locally verified before push with the same
  allowed commands: `zig version` 0.17.1, `All 7 tests passed`, `bloody-migrate-test: PASS`.
  These tests also now run on every non-draft PR in `migration-audit`.
- **`ci.yml` on `main` at `7453557abf4b0074801fab91c651c93367a65c1f` (Depot umbrella run `ps_k55kpclxhf`, all jobs below `success`/`finished`)**:
  - `check` (attempt `4vspz4sw62`): `kaizen-check --strict` (includes docs-drift check 18 verifying
    `compiler/drive/guide_data.bd` matches guide sources — closes item 4 guide-table freshness),
    seed manifest check, `install_sh_test.sh` (**34/34**), `kaizen-check-test.sh` (**402 passed, 0 failed**),
    `ci-select-compiler-tests-test.sh` (**223 passed, 0 failed**), `release-readme-test.sh` (**70 checks ok**),
    `smoke-real-pkg-test.sh` (**21 passed, 0 failed**), `stage-bootstrap-ws-test.sh` (**PASS**),
    `stage-tool-ws-test.sh` (all cases ok).
  - `migration-audit` (attempt `3z2czkg0w0`): `audit 1a: clean` and `audit 1b: clean (mechanical rules and residue)`.
  - `compiler-tests` (attempt `zxr0490slr`): focused 1,242/1,242 (74 + 850 + 163 + 154 + 1),
    `std service-wiring regression` step completed success (1m42s); PR-touched step ran 0 files on push.
  - `compiler-build` (`0p6fjpnccg`), `k2-stage2` Linux (`3lxfrgjd4k`), `k2-stage2` macOS arm64 (`q1ps7hx89l`),
    `stage1-build` (`wb3gk06886`), `apps-check` (`bmk8f1fbpt`), `ui-preview` (`lg0prpcws7`),
    `everyday-bench` (`51ztltcp9g`), `install-test-macos` (`pjwwzvv18k`), `skill-drift` (`xhfnp17fss`, 23/23 passed),
    `warm-apt-cache` (`48wlctdtsr`) — all `finished` (success). `ci-merge-gate` is `skipped` on `push`
    because its `if:` explicitly requires `github.event_name == 'pull_request'`; all 12 jobs in its `needs` list succeeded.
- **Clean-store compiler rebuild through pinned seed bridge (item 4):** performed fresh on `main`
  push `7453557a` by `build-bdc-final` (`gt0chcl28b` inside `ps_k55kpclxhf`, which runs `stage-bootstrap-ws.sh`
  and builds with pinned seed in a fresh `--db` store) producing `bdc 0.0.21 (#12ef2890, store vintage #b3c8c409)`,
  SHA-256 `d65853410dda425e1f338a1c1279c71625a5aad0cdc680c0b2455a350a81a1d1`, and publishing tag `bdc-final-7453557abf4b`. On PR #7's `7771998e`
  (tree-identical to `main` merge), release builds also rebuilt `bdev`/`bdc-dev` and sealed `std-store`.
- **Stale-name sweep and residue enforcement (item 7):** tracked `.blood` / `package.blood` /
  `workspace.blood` file count is **0** (`git ls-files -- '*.blood' 'package.blood' 'workspace.blood' | wc -l` → 0);
  `audit 1a` and `audit 1b` clean (`3z2czkg0w0`); residue method and owning phases documented in
  `PHASE-1-RESIDUE.md` (42 files / 374 lines measured vs plan's 39 explained there) and exception lists below.
- **Release / tarball / cold-bootstrap gates after item 5** (all on tree-identical PR #7 head `7771998e`):
  - Depot run `bxkw9q9c29`: `release-tool-check.yml` **23/23 jobs `finished`** (plan + 22 Linux/macOS tool
    archive jobs building through bridge and gating), `compiler-release-check.yml` **3/3 jobs `finished`**
    (`plan`, `build` Linux x86_64 compiler archive attempt `mckwvztw6p`, `linux-arm64` cross compiler archive
    attempt `1033cd6dnf` passing strict `check-release-tarball` with `--max-glibc 2.27` and 4-distro arm64 smoke),
    and `ci.yml` all 14 non-main-only jobs `finished` (incl. `compiler-tests` attempt `l09hn5qnt5` with
    **1,871/1,871 passed** = 1,242 focused + 615 + 14 PR-touched, and `ci-merge-gate` `pass`).
  - GitHub Actions on PR #7 head `7771998e` (tree-identical to `main` merge): `Compiler release archives`
    run `51978767134` conclusion **success** (20 jobs, non-skipped all `success`, including both Windows cold
    bootstrap jobs `Cold Bootstrap — Emit Win64 IR (Linux)` and `Cold Bootstrap — Link B0 & 3-Stage B2 == B3
    (windows-2025)`); `Windows Native CI` `51978766931` conclusion **success** (all non-skipped jobs success);
    `Release a tool` `51978767143` conclusion **success** (47 jobs, all non-skipped `success`).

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
