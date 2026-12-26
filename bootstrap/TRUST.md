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

## Stored binary policy and provenance (W8)

Decision basis: D16 (source + built binary in repo), Q2 (`bootstrap/bin/`, committed only on
stage-0 source change), Q3 (plain git blob, no Git LFS), O5 (size budget set after the spike),
and G2 criterion 9 (the rebuild job is defined and green before a stored binary exists).
Machine-readable policy is [`bin/policy.json`](bin/policy.json); the verifier is
[`bin/verify-stored-bdc0.sh`](bin/verify-stored-bdc0.sh) and its job is
`.depot/workflows/stored-binary.yml` (job key `stored-binary`).

### Location, naming, and commit frequency

- Binary: `bootstrap/bin/bdc0-x86_64-linux`. Provenance:
  `bootstrap/bin/bdc0-x86_64-linux.provenance.json`. Both are ordinary git blobs, never
  LFS pointers (`.gitattributes` marks `bootstrap/bin/bdc0-* binary` so line endings are
  never rewritten).
- Commit rule: commit a new binary and provenance pair **only** in a commit that changes
  the `stage0/` git tree, `build.zig`, or `build.zig.zon` relative to the last stored
  binary. CI runs never push a rebuilt binary to `main` (`stored-binary.yml` has
  `contents: read`).
- Storage rules: never commit `zig-out/`, `.zig-cache/`, intermediate `.o` files, or build
  logs. Build outputs and caches live under the build prefix and cache dirs only.

### Size budget (Q3, O5 — set after the W3 spike)

`max_binary_bytes` is **33,554,432 bytes (32 MiB)** per stored binary, uncompressed.

Method and rationale:
- W3 spike output (`PHASE-2-SPIKE.md` section 1) is a 8,206-byte `ET_EXEC` binary for one
  function with a 19-instruction encoder and no register allocator or SSA.
- The self-hosted Bloody compiler built in C8 (`wqt2sp6bfh` and `main` run `89ldhb634t`) is
  122,231,648 bytes (~116.6 MiB), because `bdc-final` carries LLVM IR lowering, caches,
  runner, LSP, package manager, and statically linked runtime support. It is not a proxy
  for a pure-Zig `bdc0` binary size, but gives an upper reference point in the tree.
- A pure-Zig `bdc0` linking Zig std and no LLVM/Clang is expected to be far smaller than
  `bdc-final`; 32 MiB gives large headroom (~4,000x the spike ELF) while bounding git
  history growth. With stage-0 committed only on stage-0 source/build changes, even 100
  stored revisions at a typical ~5–15 MiB remain bounded; CI enforces the 32 MiB ceiling on
  every run.
- If Phase 3 measurements approach the budget, raise `max_binary_bytes` in
  `policy.json` in a reviewed PR with measured before/after sizes and rationale rather than
  silently exceeding it. Lowering the budget when Phase 3 slice 1 measures the real stub is
  encouraged (record the measured stub size in the PR).

### Provenance schema (`schema_version: 1`)

Strict JSON object; unknown or missing keys fail verification. Hex strings are lowercase.

| Key | Type / format | Meaning |
|---|---|---|
| `schema_version` | integer `1` | Schema version |
| `binary` | string | Must be `bootstrap/bin/bdc0-x86_64-linux` |
| `target` | string | Must be `x86_64-linux` (gated target per D8) |
| `source_commit` | 40-hex git commit | Commit whose checkout built the binary; must be an ancestor of `HEAD` |
| `stage0_tree` | 40-hex git tree ID | `git rev-parse <source_commit>:stage0` — must also equal `HEAD:stage0` |
| `build_zig_blob` | 40-hex git blob ID | `git rev-parse <source_commit>:build.zig` — must also equal `HEAD:build.zig` |
| `build_zon_blob` | 40-hex git blob ID | `git rev-parse <source_commit>:build.zig.zon` — must also equal `HEAD:build.zig.zon` |
| `toolchain` | object | Exactly `{zig_version, manifest_sha256, archive_sha256}` for `x86_64-linux` |
| `build_command` | string | Canonical human-readable command (`"zig " + join(policy.build_args, " ")`) |
| `binary_sha256` | 64-hex SHA-256 | Must equal SHA-256 of the stored file and of the clean rebuild |
| `binary_bytes` | positive integer | Byte size of the binary; must equal file size and be `<= max_binary_bytes` |
| `ci_run_id` | string `[A-Za-z0-9_]+` | CI run ID that produced and verified the binary (Depot `ps_...` or numeric job/run ID) |
| `ci_workflow` | relative path string | Workflow that produced it (no leading `/` and no `..`) |

Why tree IDs instead of only a commit SHA: a commit cannot contain its own SHA-1 (the
commit hash depends on the binary blob), so `source_commit` is the build commit (typically
the parent commit when the binary is committed on top, or an amended build commit whose
tree matches). Checking `HEAD:stage0` and `<source_commit>:stage0` both equal `stage0_tree`
(and likewise the two build-file blobs) avoids any self-reference paradox while proving
the binary was built from the exact current stage-0 source. The verifier also checks
`git status --porcelain --untracked-files=all` is empty for `stage0/`, `build.zig`, and
`build.zig.zon` so no uncommitted or untracked `.zig` input enters a rebuild.

### Canonical rebuild recipe and determinism knobs

Canonical command (in `policy.json` `build_args`):

```
zig build -Dtarget=x86_64-linux -Doptimize=safe -Dstrip=true --seed=0
```

The verifier adds `--cache-dir <fresh-dir>` and `--prefix <fresh-dir>`, sets
`ZIG_GLOBAL_CACHE_DIR=<fresh-dir>` and `SOURCE_DATE_EPOCH=0`, `LC_ALL=C`, `TZ=UTC`, and
unsets `BDC_CC`, `BDC_CPU`, and `BDC_LTO` (stage-0 never reads `BDC_CC`, D19/R9). Every
rebuild uses brand-new empty local and global caches, so it is a cold clean rebuild, not a
cache hit.

`-Dstrip=true` is part of the canonical command because two non-stripped `zig build` runs
with fresh isolated caches produced different SHA-256 hashes on the same commit in CI
(`stored-binary` run attempt `tq4zn6hr92`: `cbc2452e...` vs `5afc4fea...`). Zig's build
system passes `--cache-dir`, `--global-cache-dir`, and `--build-root` to child compile
steps (`lib/compiler/Maker/Step/Compile.zig` lines 666–670), which enter non-stripped debug
metadata. Omitting debug symbols (`-Dstrip=true`, module `.strip = true`) also matches D9
(debug info is outside stage-0's scope). `bootstrap/bin/zig-clean-rebuild-smoke.sh`
proves the stripped canonical flags are byte-identical across two different absolute
build-root directories and two fresh cache sets on real pinned Zig 0.17.1, and logs a
non-stripped comparison matrix for W7 stage-equality reference.

Two Zig 0.17.1 CLI facts verified from `zig build --help` on the pinned toolchain
(important for W7 stage equality and stored-binary rebuilds):

1. `-Doptimize` enum values are lowercase `debug`, `safe`, `fast`, `small` (not
   `ReleaseSafe` / `ReleaseFast`). Stage-0's stored profile is `safe` (`ReleaseSafe` in
   older spelling).
2. `zig build --seed` defaults to **`random`**, shuffling dependency traversal order on
   every run, and in 0.17.1 the value must be attached with `=`: **`--seed=0`**. Space-separated
   `--seed 0` is rejected (`error: unrecognized argument: --seed`, verified in Depot CI run
   `s887qkxvwj`). Deterministic stage builds and stored-binary rebuilds **must** pass
   `--seed=0`. The W7 verification plan inherits this flag requirement for stage builds.

`build.zig` itself still refuses any non-0.17.1 compiler at `comptime` (`build.zig` lines
6–11), and `setup-zig` verifies the toolchain archive SHA-256 before putting `zig` on
`PATH`. The verifier independently checks `zig version` and the manifest file SHA-256 and
archive SHA-256 against provenance before rebuilding.

### Cutover and rebuild-verification gate

- Pre-Phase-3 (now): with no `stage0/**/*.zig`, no stored binary, and no provenance file,
  the verifier validates `policy.json` and exits 0 with an explicit pre-Phase-3 notice.
- Once `stage0/` has any `.zig` file, all of the following are enforced in CI by
  `stored-binary.yml` (and W9 includes this gate in stage-0 CI lanes):
  1. Binary, provenance, and `stage0/` sources all present.
  2. Strict provenance schema, size budget, on-disk size and SHA-256, toolchain pin
     hashes, git ancestry and tree/blob identity, and clean worktree checks all pass.
  3. Clean rebuild from current source in isolated caches produces the byte-identical
     binary (`SHA-256` equality and `cmp -s`).
- Provenance production flow (Phase 3): an owner-triggered CI job on the source commit
  builds `bdc0` with the pinned toolchain and the canonical flags, writes
  `.provenance.json` (`source_commit` = build commit, `ci_run_id` = run ID, `ci_workflow`
  = producing workflow), and uploads both files as a CI artifact. A maintainer commits
  that exact artifact pair in a follow-up commit (no agent pushes straight to `main`).

## Stage-0 Zig source and artifact layout (Q1, ROADMAP Phase 2 item 5)

- Zig source root: `stage0/` at repository root (Q1); build entry `build.zig` and
  `build.zig.zon` at root. Shared stage-0 Zig modules live only under `stage0/` so the
  `stage0_tree` provenance binding covers all of them.
- Proposed source layout for Phase 3 slices (grows slice by slice; Phase 2 writes none of
  these `.zig` files):
  - `stage0/src/main.zig` — `bdc0` CLI entry (`bdc0 build <entry> -o <out>` and slice-gated
    `check`; CLI verbs and flags are specified in W4's ADR and W5's dialect spec).
  - `stage0/src/<stage>/` — one directory per pipeline stage: `loader/`, `lex/`, `parse/`,
    `resolve/`, `check/` (type + layout), `own/` (ownership + effects), `derive/`,
    `lower/`, `codegen/` (x86-64 emitter + native encoder), `link/` (ELF writer + linker),
    `cli/` (driver options, manifest/workspace loader).
  - Unit tests: Zig `test` blocks co-located in each stage's `.zig` files, wired into a
    `test` build step (`zig build test`) in `build.zig` by Phase 3 slice 1 (W2's
    `UPGRADE.md` step 6 already assumes `zig build test` exists).
  - Test fixtures: text `.bd` and manifest fixtures and expected-output text files under
    `stage0/test/fixtures/<slice>/`. Generated outputs never live in the source tree; CI
    writes them under `$RUNNER_TEMP` or an isolated `--prefix`.
- Generated and cached build artifacts: `zig-out/` and `/.zig-cache/` are gitignored
  (`.gitignore` lines for `/zig-out/` and `/.zig-cache/`); CI overrides `--prefix` and
  `--cache-dir` for clean rebuild checks.
- Required `build.zig` interface as slices land: default `install` (builds and installs
  `bdc0` to `<prefix>/bin/bdc0`), `bdc0` (explicit build step alias), and `test` (stage-0
  unit tests). The `bdc0` root module must set `.strip` from
  `b.option(bool, "strip", "Omit debug symbols") orelse true` (`standardOptimizeOption`
  does not define `-Dstrip` on its own; without this `b.option`, `-Dstrip=true` fails CLI
  parsing). Also add `"stage0"` to `build.zig.zon` `.paths`. Existing spike steps
  `spike` and `test-spike` stay untouched until Phase 4.
