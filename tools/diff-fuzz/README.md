# diff-fuzz

Deterministic cross-backend differential fuzzer for Bloody, implemented as a standalone zero-dependency Bloody package.

## What it does

- Generates seeded, well-typed, terminating, side-effect-free Bloody programs covering all eight integer widths (`i8`–`i64`, `u8`–`u64`), wrapping arithmetic, bitwise and masked shift operations, guarded division/remainder, short-circuit booleans, transparent and wrapped single-field scalar newtypes, mixed-alignment and nested structs, non-Copy structs passed by `move`, `mut` borrows, enums with unit/tuple/named payloads, exhaustive `match` and `is` patterns, `Option<T>` and `??`, fixed arrays with in-place mutation (`for x in mut arr`), tuples, bounded `for`/`while`/stateful `loop`, fuel-bounded recursion, `fails` / `fail` / `?` / `try ... catch`, second-class non-escaping closures, and (with `--fork-pct`) deterministic-value `scope`/`fork` blocks covering plain, heap `str`/`Vec<u8>`, linear, ZST linear, failing, generic `?Discard`, nested, and looped forks under `std.tasks.PoolTasks`.
- Batches `--batch K` cases into one package (`case_0`..`case_{K-1}` with `test "t_i" { assert case_i() == 0u64 }`) and executes them through `bdc --json test` with verdict caching disabled (`BDC_NO_VERDICT_CACHE=1`).
- Compares normalized outcomes (exact `u64` value, trap kind, failure, timeout, crash, gap, or refusal) across `--modes` (`vm`, `llvm-dev`, `llvm-rel`, `x64`, `guarded`).
- When a batch crashes, times out, or fails `bdc check`, binary-searches to the offending seed(s). When a case disagrees across backends, re-runs it in isolation and runs a deterministic block-and-statement `ddmin` shrinker, writing `repro-seed-<S>.bd` and `repro-seed-<S>.json` to `--out`.
- With `--edit-mode`, mutates a tagged helper constant in place and checks that each backend's warm incremental store matches a fresh cold store.

## Build and run

```sh
cd tools/diff-fuzz
bdc test
bdc build --dev diff_fuzz.main -o /tmp/diff-fuzz

# Offline self-test (verdict normalization, mismatch detection, ddmin shrinking)
/tmp/diff-fuzz --self-test

# Fuzz 50 seeds across VM, LLVM dev, LLVM release, and direct x64
/tmp/diff-fuzz --compiler "$(which bloody)" --seed 1 --count 50 --batch 10 --modes vm,llvm-dev,llvm-rel,x64 --out /tmp/repros

# Fuzz a specific seed range with intentional traps (15%) and warm-vs-cold edit checks
/tmp/diff-fuzz --seeds 100..120 --trap-pct 15 --edit-mode --out /tmp/repros

# Fuzz fork/scope cleanup across native backends (vm cannot run PoolTasks)
/tmp/diff-fuzz --compiler "$(which bloody)" --seed 1 --count 20 --batch 5 --fork-pct 100 --modes llvm-dev,llvm-rel,x64,guarded --out /tmp/repros
```

## Flags

| Flag | Default | Description |
| --- | --- | --- |
| `--compiler BIN` | `bloody` | Compiler binary to invoke. |
| `--seed U64` | `1` | Starting seed when `--seeds` is unset. |
| `--count N` | `20` | Number of programs to generate when `--seeds` is unset. |
| `--seeds START..END` | `""` | Half-open seed range overriding `--seed` and `--count`. |
| `--modes LIST` | `vm,llvm-dev,llvm-rel,x64` | Comma-separated backends (`vm`, `llvm-dev`, `llvm-rel`, `x64`, `guarded`). |
| `--batch K` | `10` | Cases packed into each batch invocation. |
| `--timeout SEC` | `15` | Per-test timeout in seconds. |
| `--out DIR` | temp dir | Output directory for `repro-seed-<S>.{bloody,json}`. |
| `--trap-pct PCT` | `0` | Percentage (`0..=100`) of cases emitting an intentional trap. |
| `--fork-pct PCT` | `0` | Percentage (`0..=100`) of cases emitting `scope`/`fork` blocks (under `std.tasks.PoolTasks`; cannot include `vm`). |
| `--max-shrink-steps N` | `60` | Maximum oracle evaluations while shrinking one reproducer. |
| `--edit-mode` | `false` | Mutate one helper constant and compare warm vs cold stores. |
| `--self-test` | `false` | Run offline self-tests without invoking the compiler. |
| `--json` | `false` | Emit the final summary as JSON. |

Exit code is `0` when every generated program checks and agrees on a verdict across all selected modes, `1` on any mismatch, compile rejection, timeout, or unanimous non-verdict, and `2` on usage or host I/O error.

## Layout

- `src/rng.bd` — deterministic SplitMix64 PRNG helpers backed by `std.rand.Rng`.
- `src/gen.bd` — scope-tracked, guaranteed-well-typed Bloody generator and edit mutator.
- `src/runner.bd` — backend mode configuration, subprocess execution, and JSON verdict normalization.
- `src/shrink.bd` — iterative `ddmin` engine, top-level/statement slicer, and reproducer writer.
- `src/main.bd` — CLI, batch orchestration, bisection, edit-mode verification, and reporting.
- `src/tests.bd` — unit tests (`bdc test`) and `--self-test` checks.