# Stored `bdc0` binary (W8)

This directory holds the stored stage-0 compiler binary and its provenance record (D16,
[`PHASE-2-PLAN.md`](../../migration/PHASE-2-PLAN.md) W8). Policy and the size budget are
machine-readable in [`policy.json`](policy.json); the trusted-base rules are in
[`../TRUST.md`](../TRUST.md#stored-binary-policy-and-provenance-w8).

## Files

| Path | What it is | Committed when |
|---|---|---|
| `bootstrap/bin/bdc0-x86_64-linux` | Built stage-0 compiler executable (`x86_64-linux`, static, no libc in stage-0 output, raw syscalls per R9) | Only on a commit whose `stage0/` tree or `build.zig` / `build.zig.zon` stage-0 build recipe changes from the last stored binary |
| `bootstrap/bin/bdc0-x86_64-linux.provenance.json` | Strict schema-v1 provenance record for the binary beside it | In the same commit as the binary |
| `bootstrap/bin/policy.json` | Size budget (`max_binary_bytes` = 33,554,432 = 32 MiB), canonical build args, fixed paths | Reviewed policy change only |
| `verify-stored-bdc0.sh` | Provenance, budget, source-correspondence, and clean-rebuild verifier | Policy code change |
| `verify-stored-bdc0-test.sh` | Offline unit tests for the verifier (stand-in `zig`, no compiler run) | With verifier changes |
| `zig-clean-rebuild-smoke.sh` | CI-only proof that two isolated-cache `zig build` runs of a fixture with pinned flags are byte-identical | With build recipe changes |

## Before Phase 3 (now)

No `bdc0` binary is stored yet: no stage-0 source exists before Phase 3 (G2 criterion 9
explicitly permits the rebuild job to be defined without a stored binary). CI runs
`.depot/workflows/stored-binary.yml`, which executes all 14 offline unit tests, builds the
small `zig-clean-rebuild-smoke.sh` fixture twice with two empty caches on real pinned Zig
0.17.1 and compares SHA-256 (plus a tamper negative control), and runs the policy check of
`verify-stored-bdc0.sh` in pre-Phase-3 mode.

## Phase 3 obligation

As soon as `stage0/` contains any `.zig` source file, `verify-stored-bdc0.sh` requires both
the stored binary and its provenance file and checks that a clean rebuild from the current
tree equals the stored bytes. `build.zig` must therefore:

- install the stage-0 executable under the name `bdc0` via `b.addInstallArtifact` on the
  default `install` step (so `zig build -Dtarget=x86_64-linux -Doptimize=safe -Dstrip=true --seed=0`
  installs `<prefix>/bin/bdc0`), and declare
  `b.option(bool, "strip", "Omit debug symbols")` passed to the module's `.strip` field so
  `-Dstrip=true` is accepted;
- keep every stage-0 Zig source module under `stage0/` (so `git rev-parse HEAD:stage0`
  binds the full stage-0 source input set);
- keep `build.zig` and `build.zig.zon` in sync with the binary (`build_zig_blob` and
  `build_zon_blob` are checked).

Never run `verify-stored-bdc0.sh` or a compiler build locally to produce the stored binary
(AGENTS.md): build and verify in CI, then commit the CI-produced binary and provenance.
Never force-push binary rewrites to `main`.
