# Working on the Bloody compiler

How to change `compiler/`, `std/` or `pkg/`. [`AGENTS.md`](../AGENTS.md) has the rules and wins where
the two differ. [`SKILL.md`](../skills/blood/SKILL.md) teaches the language.

## Set up a checkout

Work in a Git worktree with its own store, and record its files once:

```sh
blood load --stage-only .
```

- `--stage-only` skips checking, so it's quick. `blood load .` checks the whole workspace.
- The store is in `.blood/`; `--db DIR` puts it somewhere else. Keep it between runs: a warm store is
  what makes the next check fast.
- In this repository, Bloody uses the `std/` you're editing, not the copy that ships with your compiler.
- Every command picks up your edits. `--frozen` turns that off, and refuses if a file has changed.
- `bdc --version` names the compiler you are running.

## The loop

1. Edit, then run the smallest test that covers the change:

   ```sh
   bdc test --list std.bytes.next_line            # the tests that reach a definition
   bdc test -k 'name' path/to/file_tests.bd
   ```

2. Run `bdc check PATH` and `bdc lint PATH` on what you changed. `bdc lint --fix --dry-run`
   shows the fixes it can make for you, and `tools/lint-ratchet.sh` compares findings with a base
   commit.
3. If you touched the driver, code generation, linking or the runtime, build the compiler and try it:

   ```sh
   bdc build --dev blood.drive.main -o /tmp/bdc-dev
   ```

4. Stage only the files you changed.

| You changed | Run |
|---|---|
| The body of one definition | `check FILE`, then `test FILE` |
| A whole area, or you added a test file | `check FILE`, then `test compiler/AREA/*_tests.bd` |
| A type or ownership rule | `check` on the smallest example, then that area's tests |
| A program | `build ENTRY -o OUT`, then run it |

## Rules that catch people out

- **New files need a batch.** `compiler/package.bd` lists every file in batches, in the order they
  load. Add a new file to its area's batch in the same commit.
- **New syntax waits for a release.** `std/` and `compiler/` must build with the older compiler pinned
  in `.github/release/seed.json`, so a feature you add today can't be used there until the next
  release is pinned.
- **Compile-time code** runs in the interpreter by default. On Linux x86-64, macOS arm64 and Windows
  x86-64, `BLOOD_COMPTIME_NATIVE=1` runs supported code natively (reusing or building a cached
  library), `BLOOD_COMPTIME_NATIVE=0` (or any value other than `1`) interprets, and
  `BLOOD_COMPTIME_DIFF=1` (which wins) runs supported code both ways and rejects mismatched outcomes.
- **Numbers need context.** Give the compiler version and the machine with every measurement.
- **Something annoyed you?** File a GitHub issue labelled `pain` before you work around it.

## Debug a test

- `bdc test --trace NAME` runs one test case in the interpreter and prints its last 256 events, plus the
  values of its locals if it traps, as a failed `assert` does. For a test that takes a seed, add `--seed 5`.
- A test that takes `(seed: u64)` runs with seeds 0 to 7. `--seed 5` runs one, `--seeds 0:64` runs a
  range, and `--fuzz 30s` searches for a failing input.
- A failing seeded test prints a `bt1_` token. Repeat it with `bdc test --replay bt1_...` and the same
  `--engine`. When it fails again, fix the bug and keep the token in a regression test
  (`std.tape.decode_token` and `std.Tape.replaying_strict`). When it passes, the test depends on
  thread timing or on something outside it. Find that; don't add a retry or a sleep.
- `--failed` reruns the last failures, `--last` prints the last report, and `--slowest N` lists the
  slowest tests.

## Build options

| Flag | Use |
|---|---|
| `--dev`, `--release` | No optimization, for a quick try; or the default, a release build |
| `--opt` | Set the optimization level |
| `--lto`, `--pgo` | Tune a release build |
| `--asan`, `--tsan`, `--ubsan` | One sanitizer at a time. `--ubsan` covers only C and Objective-C sources; Bloody checks its own arithmetic and bounds |
| `--symbols` | Keep symbols. ELF and Mach-O builds include source lines, arguments, locals and struct fields where available. ELF builds get a build ID. On a Mac, programs and dynamic libraries for Apple systems also get `OUT.dSYM` if `dsymutil` works |
| `--emit cdylib`, `--emit staticlib` | A library for C. `--emit-header PATH` writes its header, `--rt-prefix NAME` renames the runtime's own exports |
| `--emit dylib` | An image to hot-reload. `--state-type TYPE` records the layout of the state it keeps |
| `--emit ir` | LLVM IR and a script that builds it with Clang alone |
| `--target TRIPLE` | Build for another platform ([supported targets](targets.md)) |

On Linux and macOS, a program that runs with ASan skips the runtime's cache of freed blocks, so a read of a
freed block is reported. You don't need `BLOOD_RT_NOCACHE=1`, and `BLOOD_RT_NOCACHE=0` doesn't turn the
cache back on. `bdc test --tsan` sets the switch for you; set it yourself to run a `--tsan` build.

Static libraries build for Linux (GNU and musl) and for Apple arm64: macOS 15, iOS 17, Mac Catalyst 17,
tvOS 17, visionOS 1 and watchOS 26 (10 in the simulator), or newer.

## Look things up

- `bdc map compiler/own --docs` lists what a directory holds. `bdc map '*lower*'` finds a name.
- `bdc show NAME` prints a definition, `--docs` its interface and docs, `--callers` who uses it, and
  `--expanded` the code its derives generate. Ask for several names in one call, because each call
  opens the store again.
- `bdc lint --dead` lists definitions nothing reaches. `--entry NAME` sets what counts as a start.

[`compiler/README.md`](../compiler/README.md) maps each compiler stage to its directory, and
[`compiler/prove/README.md`](../compiler/prove/README.md) covers the prover.
[`bloody-style.md`](bloody-style.md) covers naming, folders and house style.

## Measure

`bdc profile ENTRY` shows where a program spends its time, and `bdc bench` times every public
`bench_*` function; [`perf.md`](guide/perf.md) explains both. To time the compiler itself, add
`--self-profile` to a command that uses the store, such as `check`, `test` or `build`.

To try a `std/` change in another project, build it into an empty folder with
`bdc build --std-store DIR`, then run that same `blood` there with `BLOOD_STD_STORE=DIR`.

`bdc cache prune --max-gb N` trims the shared cache and the parts of this store that can be rebuilt.
