# Phase 2 execution: summary of work

**Date of record:** 2026-12-26
**Branch:** `migration/phase-2-execute` (PR #6 into `main`)
**CI record:** head `d7a4f8bec91c`. The commits after it change documentation only (`migration/` and `ROADMAP.md`), so the code tested there is the code on this branch.
**Merge:** the owner merges. The agent has not merged anything.

## Where it stands

PR #6 is **not ready to merge**:

- One check fails on the head: the Linux x86_64 compiler archive on Depot.
- One diagnostic fails on the head: the alloc test file has a second failing case.
- The standard C3 run, the derive run, the pull-request `ci / compiler-tests` run, and the Windows cold-bootstrap link had no result recorded at the last snapshot.
- C3 is not closed.

The PR is `MERGEABLE` against `main` at `83231772`. Its check state is `UNSTABLE`: one check failed and some were pending.

## Items and their state

| Item | State | Evidence | Notes |
| --- | --- | --- | --- |
| C1 `compiler-tests` on the standard runner | Done | `ps_drlhl0hlx0` on `main`: 1,242 passed | `PHASE-1B-REPORT.md` |
| C2 tool releases through the bridge | Done | Depot `xgmmdj7sd4`: 22 tool jobs finished without failure (merge commit `5c343b20`). GitHub `51921096110` (`4f0bf5b4`): 41 succeeded. `51924003867` (`b219aae0`): success | Fixes `1bb29091`, `666677d8`, `06844048` |
| C3 1a finish suites on the PR head | Open | `main` baseline `61tkrk0m11`. Head: standard list `cvsv53kzz0` (no result recorded), alloc `kq3sl51fdc` (failed), derive `krqljr7mv9` (no result recorded) | See "C3" below |
| C4 audits in CI | Done | `migration-audit` green in `d76tn498v4`. `audit 1a` and `audit 1b` clean locally | `ci.yml` |
| C5 variant rename, hash and cache check | Done | `PHASE-1B-REPORT.md` | |
| C6 `blood` residue classified and enforced | Done | `PHASE-1-RESIDUE.md`. Audit 1b fails on a bare `blood` word outside its exemptions | |
| C7 report wording | Partial | The runner section was rewritten. The rest was not reviewed | |
| C8 `bdc-final` built twice, byte-identical | Done, with caveats | `wqt2sp6bfh`: both builds 122,231,648 bytes, SHA-256 `d65853410dda425e1f338a1c1279c71625a5aad0cdc680c0b2455a350a81a1d1` | Caveats: a branch head, not `main`; one runner |
| W0 freeze rule and tracking table | Done | `PHASE-2-PLAN.md` section 5 | |
| W2 Zig 0.17.1 pin | Done | `zig-toolchain` green in `ps_059flj1750` | |
| W3 Zig-native hello spike | Done | `spike` green in `ps_059flj1750`. `PHASE-2-SPIKE.md` | Built once locally before the local-versus-CI rule existed (disclosed) |
| Depot routing for pull-request Linux and macOS checks | Done | `36a7d02d`, `4f0bf5b4`. GitHub release jobs skip on pull requests, except plan and Windows | |
| `build-bdc-final` publish split | Done | `933a3991` | Pull requests publish nothing |
| Depot crypto gates | Passing on the head | BINSEC build, six shards and the aggregate. ctgrind build and six matrix jobs. Wycheproof. Limbo | Gaps listed below |
| Linux x86_64 compiler archive on Depot | **Failing** | `tm5l2xt1qn` (run `3bp370cnmx`): `gen-std-sig produced no signatures for std` at `tools/stage-compiler-share.sh:811` | Cause not determined |
| Linux arm64 compiler archive on Depot | Not run | Skipped on the head | |

## Work done, in order

1. **Tool releases (C2).** `release-tool.yml` and `tool-windows-release.yml` stage their workspace through `tools/stage-tool-ws.sh`, which calls `tools/stage-bootstrap-ws.sh` (decision O7). The pinned v0.0.21 seed reads `BLOOD_` names, so the seed-facing settings went back to those names (`666677d8`). The Windows smoke test reads the `bdc` key (`06844048`). Checked on Depot and GitHub.
2. **Routing.** Linux and macOS build and test checks for pull requests run on Depot: `release-tool-check.yml` and `compiler-release-check.yml`. The GitHub release workflows skip their Linux, macOS, crypto and publish jobs on pull requests. Plan and Windows still run (`36a7d02d`, `4f0bf5b4`).
3. **Publishing.** `build-bdc-final` is split. The build job is read-only and uploads nothing on pull requests. `publish-bdc-final` runs only on push or dispatch by the owner (`933a3991`).
4. **Crypto gates on Depot.** The GitHub pull-request crypto gates were ported to Depot. The Linux pull-request paths of `compiler-release.yml` (24 of its 26; the two Windows paths stay on GitHub) are in all four Depot gates, checked by script. BINSEC and ctgrind build the stage-1 compiler once and fan out (`4ac271ce`, `209b9e77`). Wycheproof and Limbo gained the same paths (`c9a336fa`). The READMEs describe the new layout (`20e36e15`).
5. **Phase 1a runner.** `phase1a-suites.yml` (dispatch only) runs a commit's suites against that commit's `bdc-final-<sha12>`. It runs every suite before it fails (`b219aae0`) and takes an optional `flags` input (`385273a5`).
6. **Test fixes.** `cli_tests.bd` had a stale `BDC_` spelling (`85e53b26`). The alloc predicate and the derive VM guard were fixed (`f57159c2`). TLS audit labels print the `BDC_` knob names (`c1233286`).
7. **Docs.** `AGENTS.md` routing (`26539a8c`). `PHASE-1B-REPORT.md` gained the C2 section, the runner configuration and the pre-existing failures.
8. **C3 diagnosis.** See the next section.
9. **PR body.** Rewritten on GitHub to match CI. The old body said C2 and C3 had not started and named tags that no longer exist.

## C3: what the runs show

- **Baseline on `main`** (`61tkrk0m11`, `bdc-final-832317726fc2`): `cli_tests.bd` fails one case, the stale spelling fixed in `85e53b26`. The `apps/bterm/args_tests.bd` group printed `listed=0 picked=59 executed=59 passed=58 failed=1`. That line is `cli_tests.bd`'s receipt: the file has 59 test blocks, 58 passed and one failed. The line landed in the args group. The mechanism is not traced.
- **`args_tests.bd` alone** passes 12 of 12 in three runs on `main`: `f3z65slwk4` (`--json`), `rfww22skp2` (default output) and `p9z1spt324` (`--show-output`).
- **Derive** (`std_derive_vm_parity_tests.bd`) failed on `main` at line 1386 (`0 <= 0`), probe `1xz4x0n39l`. The guard now runs only outside `Mode.Vm` (`f57159c2`). Run `krqljr7mv9` on the head has no result recorded.
- **Alloc** (`alloc_tests.bd`): after the rename, the `pa_has_u64_site` predicate looked for `.bdc:`, so the positive asserts could not pass. It now looks for `.bd:` (`f57159c2`). The run on `main` that showed this is not recorded. On the head, run `kq3sl51fdc` fails one case: `standalone project with sealed std-store resolves std DWARF frames without user project prefix` at line 1299 (14 picked, 13 passed). That case is not investigated.
- **Standard list on the head:** run `cvsv53kzz0`. No result is recorded here.

## Open items

1. **Linux x86_64 archive (`tm5l2xt1qn`).** Read `share.log` (artifact `bdc-linux-x86_64-logs` on run `3bp370cnmx`) to find which input `gen-std-sig` reads. The PR changes `.github/release/build.sh` and `plan.sh`, and four std test files. The failing script, `tools/stage-compiler-share.sh`, is not one of them. The cause is not known.
2. **Alloc DWARF case (`alloc_tests.bd:1299`).** Determine whether this branch causes it.
3. **C3 results.** Read `cvsv53kzz0` and `krqljr7mv9`. If the standard list is green, record it in `PHASE-1A-REPORT.md` under "Open validation work".
4. **Pending PR checks.** `ci / compiler-tests` and the Windows cold-bootstrap link had no result at the last snapshot.
5. **Linux arm64 archive.** Not run. It depends on item 1.
6. **Derive in Native mode.** The VM guard means un-stubbed derivers are not exercised in default mode. A Native-mode run is the follow-up.
7. **Crypto gates versus the shipping archive.** Depot gates test a stage-1 compiler built from the commit. GitHub's release gate tested the shipping archive, and it no longer runs on pull requests.
8. **Branch protection.** The crypto check names changed: `ctgrind (cpu=..., lto=...)` and new `build` checks. Required-check entries were not checked.
9. **Owner publishing.** Every push publishes `bdc-final-<sha12>`. `build-bdc-final` has no path filter on `push`. Decide whether to restrict publishing to `main`.
10. **Prerelease cleanup.** 29 `bdc-final-pr-*` releases exist. Three are from PR #6, created before `933a3991` landed on the branch. Nothing has been deleted.
11. **Base freshness.** `origin/main` moved to `83231772` (PR #5 merged, then the CODEOWNERS and README commits). The PR is mergeable now. Re-check before the merge.
12. **Roadmap status line.** `ROADMAP.md` line 3 still describes the Phase 1 status. Phase 1 is not closed.

## Decisions for the owner

- Items 1, 2, 8, 9 and 10 above.
- Whether PR #6 should wait for C3 to be green on the head.

## Agent actions and disclosures

- Cancelled GitHub run `51919489377` without asking first. The release-tool runs `51916882326`, `51917965587`, `51918291604` and `51918341157` were cancelled by later pushes.
- Depot diagnostics `t5pz8jpt50` and `xn5m7f4q39` were cancelled.
- Run `9tjsw0gv4s` was created with a placeholder SHA and failed at once (`Job "migration-audit" not found`).
- The spike was built and run once locally before the local-versus-CI rule existed (`PHASE-2-SPIKE.md` section 4).
- The earlier Depot run `xgmmdj7sd4` also had a `ci.yml` `compiler-build` failure on an older merge commit: a 30-second timeout in one `dev_x64` peer test. It passes on the current head.
- I stopped my local waiter for run `krqljr7mv9` at the owner's request. Its status is unknown to me.
- Every push publishes a prerelease. This document's push adds `bdc-final-<new sha12>`. 54 sha-tagged prereleases existed before it.
- The PR head moves with this document's commits. The CI results above describe `d7a4f8bec91c`.

## How to check the open items

- `gh pr checks 6 --repo awfixer/bloody`
- `depot ci status cvsv53kzz0`, `depot ci status krqljr7mv9`, `depot ci status kq3sl51fdc`
- `depot ci logs tm5l2xt1qn`
- `gh release list --repo awfixer/bloody`
