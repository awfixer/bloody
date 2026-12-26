# Upgrading the Zig pin

Stage-0 is pinned to one Zig release (O9), and this checklist is the only way the pin moves. Each
step is reviewable, and the pin, the build check, and the trusted-base text change together
([`TRUST.md`](TRUST.md)).

1. **Read the release notes** for the new version. List every change to `std.Build`, `std.Io`,
   `std.process`, file APIs, the x86-64 backend, and ELF handling. Each change that touches
   `build.zig`, `bootstrap/spike/`, or `migration/bloody-migrate.zig` is a finding for the PR.
2. **Copy the checksums** from <https://ziglang.org/download/index.json> for the new version,
   `x86_64-linux` first. Update `zig-toolchain.json`: `version`, `index_date`, each `archive`,
   `sha256`, and `size`. Keep the other targets "not yet gated" until D8 says otherwise.
3. **Move the pin in the build**: the exact-version check in `build.zig`, and `minimum_zig_version`
   in `build.zig.zon`.
4. **Check the fetch path**: `sh bootstrap/zig-fetch-test.sh` offline, then the `zig-toolchain` job
   in `.depot/workflows/stage0.yml` (real download, digest, `zig version`).
5. **Re-run the closure inventory** (W1) and compare it with the committed snapshot under
   `bootstrap/inventory/`. Explain every difference in the PR.
6. **Re-run the stage-0 unit tests and the spike** (`zig build test`, `zig build spike`) and the
   spike job in CI, which runs the hello-world executable and compares its stdout.
7. **Re-run stage equality** (W7) once stage-0 builds `bdc1` and `bdc2`/`bdc3` exist (R8 fixed
   point is `bdc2 == bdc3`, not `bdc1 == bdc2`). Until then, record that stage equality
   does not apply yet. All `zig build` stage invocations use `-Doptimize=safe` (or
   `-Dtarget=x86_64-linux -Doptimize=safe`) and **`--seed 0`** — Zig 0.17.1's `--seed`
   defaults to `random`, which would break byte comparisons.
8. **Update stored binary and provenance** (`bootstrap/bin/`, W8): because the toolchain
   SHA-256 (`toolchain.manifest_sha256` and `archive_sha256`) is part of provenance, any
   Zig pin change invalidates provenance even when `stage0` source is unchanged. Rebuild
   `bdc0` in CI, commit the new binary and `.provenance.json` pair, and confirm
   `sh bootstrap/bin/verify-stored-bdc0.sh` is green in `.depot/workflows/stored-binary.yml`.
9. **Review the backend assumptions** in `migration/ADR-0001-stage0.md`: the x86-64 encoder subset,
   the ELF writer and linker, and the syscall set (R9).
10. **Record the upgrade** in the history below, with the CI run IDs that passed steps 4 to 6
    and the stored-binary rebuild check from step 8.

## History

- 0.17.1: initial pin, 2026-12-25. Checksums come from the index dated 2026-11-02.
