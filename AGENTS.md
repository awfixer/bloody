# Agent instructions

## Run long work in CI, not locally

Keep local work minimal. All long tests and expensive builds belong in CI (`.depot/workflows/ci.yml`, run by Depot CI).

- **Do not build the compiler locally.** Compiler builds (stage builds, `bdc build` of the driver, release builds, bootstrap builds, and similar) run remotely in CI.
- **Do not run long test suites, benchmarks, or full validation sweeps locally.** Open a pull request to run the path-scoped jobs (`check` runs on every non-draft pull request), or dispatch the full suite on a branch as described below. Pushes to `main`, the daily schedule, and dispatches run every job, including `check`, `stage1-build`, `compiler-build`, `compiler-tests`, `k2-stage2`, and the other long jobs.
- To run the full suite on demand, dispatch `ci.yml` on a branch and watch it. `--workflow` takes the file's basename:

  ```sh
  depot ci dispatch --repo awfixer/bloody --workflow ci.yml --ref <branch>
  depot ci status <run-id> --wait
  depot ci diagnose --run <run-id>
  ```

  Do not use `depot ci run --workflow .depot/workflows/ci.yml` for this. It starts an API run, and `ci.yml`'s `scope` job only runs for pull requests, pushes, schedules, and dispatches, so most jobs would not run. `ci.yml` is also about 107 KB, over Depot's 65 KB inline limit.

- To check that two `bdc-final` builds of one commit are byte-identical (plan C8), dispatch the dispatch-only `bdc-final-determinism.yml` the same way, with `--workflow bdc-final-determinism.yml`. It builds twice, compares the binaries, and publishes nothing.
- `audit 1b` fails on a bare `blood` word in a tracked file that no exemption list covers (`migration/PHASE-1-RESIDUE.md`). Do not add one to a non-exempt file, and do not add an exemption without a reason in that file.
- The Windows and release workflows still run on GitHub Actions from `.github/workflows/` (`windows.yml`, `tool-windows-release.yml`, `compiler-release.yml`, `release-tool.yml`). Depot CI has no Windows runners, and it does not enforce the `release` environment's protections. Trigger those with `gh workflow run <file> --ref <branch>`. `windows.yml`'s PR check also runs on pushes to `main` when a path it watches changes.

- **Local work is limited to fast, targeted tasks:** reading and searching the code, editing files, and lightweight sanity checks.
- **Zig checks are fine locally:** `zig run migration/bloody-migrate.zig -- <plan|apply|audit> ...`, `zig test migration/bloody-migrate.zig`, `zig build --help`, `zig fmt --check <files>`, and `zig test bootstrap/spike/src/main.zig` (the W3 spike's unit tests, a few seconds) are allowed locally.
- **Stage-0 builds are CI-only:** do not run `zig build spike`, `zig build test-spike`, `bootstrap/spike/run-hello.sh`, or any stage build locally. `.depot/workflows/stage0.yml` runs them (path-scoped to `build.zig*`, `bootstrap/**`, and the pinned Zig action).

Wait for the remote CI result before calling long work done, and inspect the CI logs to diagnose failures instead of reproducing heavy builds on the local machine.

Update this file as work is done; a stale file is worse than no file.

Always commit and push your work using detailed, well-reasoned, well-organized Conventional Commits, so the history of almost every change lives somewhere other than the local machine.
