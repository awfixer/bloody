# Stage-0 trusted base

Status: Phase 2 (W2). This records what stage-0 (`bdc0`) trusts and what it does not. It applies
D15 as narrowed by D19. The pin is in [`zig-toolchain.json`](zig-toolchain.json), and the upgrade
steps are in [`UPGRADE.md`](UPGRADE.md).

## What stage-0 trusts

1. **Zig 0.17.1, and nothing else in the build path.** `zig-toolchain.json` pins the release
   archive for each host with its SHA-256. `zig-fetch.sh` checks the digest before anything is
   unpacked, then requires the unpacked `zig version` to equal the pin. `build.zig` refuses every
   other compiler version at build time.
2. **The fetch glue, only as far as the digest holds.** `zig-fetch.sh`, the `setup-zig` action, and
   the `stage0` CI job can only install the pinned archive. A tampered archive fails the digest
   check. They are not part of the stage-0 product.

## What stage-0 does not trust

- **No Clang, no LLD, no C compiler, and no libc in the stage-0 path** (D19). Stage-0 emits x86-64
  machine code itself, writes the ELF object, links it with its own linker, and produces a static
  executable that makes raw syscalls (R9). The W3 spike is the first proof of that path.
- **No prebuilt compiler.** The pinned `v0.0.21` seed is not an input to stage-0. It stays a Phase 1
  bridge and a bounded oracle (D11, D17), and W2 and W3 do not use it.

## Narrowing from D15

D15 described the trusted base as Zig plus its bundled Clang, lld, and libc. Stage-0 narrows that
to Zig alone (D19). The production compiler is different: `bdc1` and `bdc` still reach LLVM and LLD,
and `BDC_CC` selects the C compiler for them. Those uses go in the W10 ledger
(`bootstrap/backend/LEDGER.tsv`) with their exit conditions (D20). Stage-0 does not read `BDC_CC`.

## Checksums

Source: <https://ziglang.org/download/index.json>, entry `0.17.1` (index date 2026-11-02). The pins
were copied from that file on 2026-12-25. `zig-fetch-test.sh` checks the manifest's shape offline,
and the `stage0` CI job downloads the real x86_64-linux archive and checks its digest and version.

## Gating

Only `x86_64-linux` is gated (D8). `aarch64-macos` and `x86_64-windows` are listed with their
digests and marked "not yet gated". `BDC_ZIG_ALLOW_UNGATED=1` fetches them for local experiments.
CI never sets it.

## Stored binary provenance

Not applicable yet. No stage-0 source exists before the W3 spike, and the stored `bdc0` binary (W8)
is defined after the spike. The rules for it are in W8 of
[`../migration/PHASE-2-PLAN.md`](../migration/PHASE-2-PLAN.md).
