# Agent instructions

## Run long work in CI, not locally

Keep local work minimal. All long tests and expensive builds belong in CI (`.github/workflows/ci.yml`).

- **Do not build the compiler locally.** Compiler builds (stage builds, `bdc build` of the driver, release builds, bootstrap builds, and similar) run remotely in CI.
- **Do not run long test suites, benchmarks, or full validation sweeps locally.** Push a branch or open a pull request; the CI workflow runs `check`, `stage1-build`, `compiler-build`, `compiler-tests`, `k2-stage2`, and the other long jobs remotely.
- To run CI on demand, trigger the workflow remotely and watch it:

  ```sh
  gh workflow run ci.yml --ref <branch>
  gh run watch
  gh run view --log-failed
  ```

- **Local work is limited to fast, targeted tasks:** reading and searching the code, editing files, and lightweight sanity checks.
- **Zig checks are fine locally:** `zig run migration/bloody-migrate.zig -- <plan|apply|audit> ...` and `zig test migration/bloody-migrate.zig` are allowed locally.

Wait for the remote CI result before calling long work done, and inspect the CI logs to diagnose failures instead of reproducing heavy builds on the local machine.

Update this file as work is done; a stale file is worse than no file.

Always commit and push your work using detailed, well-reasoned, well-organized Conventional Commits, so the history of almost every change lives somewhere other than the local machine.
