# Bloody guides

Short reference cards built into the `blood` binary. They work offline and outside a project.

`bdc guide` prints a one-screen start, `bdc guide std` the everyday `std` signatures, and `bdc guide <topic>` one of these cards:

| Topic | Covers |
| --- | --- |
| [`language`](language.md) | Syntax, types, structs/enums, pattern matching, traits, generics, loops, closures, visibility |
| [`ownership`](ownership.md) | Borrows, mut/move at call sites, linear types, 24-byte buffers, views, clone ladder |
| [`effects`](effects.md) | needs/fails/provide, try/catch, ?/??, defer/errdefer, diagnostic codes |
| [`bytes`](bytes.md) | Bytes, [u8], str vs Vec<u8>, what copies vs borrows, UTF-8, Reader/Writer, bind.Pack |
| [`packages`](packages.md) | package.bd, workspace.bd, bdc pkg, bdc toolchain, and a list of Bloody's own packages |
| [`concurrency`](concurrency.md) | Tasks, PoolTasks, scoped parallelism, channels, Mutex, atomics, cancellation |
| [`testing`](testing.md) | test blocks, assert, dbg(), TempDir, MemFs, bdc test flags, --seeds, pkg/verify |
| [`ui`](ui.md) | pkg/ui native GUI, pkg/tui terminal UI, pkg/terminal (App, Style, tokens) |
| [`perf`](perf.md) | bdc profile, bdc bench, @budget, @overflow, SIMD, hidden clones, files and sockets |
| [`ffi`](ffi.md) | Declaring C code, extern service, @export, abi.C, library builds, WebAssembly |
| [`style`](style.md) | Everyday Prefer/Avoid idioms, package/file layout, visibility, fluent config, build DSLs |
| [`naming`](naming.md) | Canonical vocabulary, lookup/ownership suffixes, predicates, avoiding stutter |
| [`traps`](traps.md) | Common compiler/runtime traps, CLI refusals, and what Bloody does not have yet |

## Changing a card

1. Edit the card here, never `compiler/drive/guide_data.bd`. [`topics.tsv`](topics.tsv) holds each card's title, summary and size limit; copy a changed summary into the table above.
2. Put its `blood` code in [`examples.bd`](examples.bd) too, so CI compiles it. Code that needs `pkg/ui` goes in [`guide_tests.bd`](../../pkg/ui/app/guide_tests.bd).
3. Run `bdev gen-guide --out compiler/drive/guide_data.bd`.

`<!-- include: path -->` on its own line pulls in a whole file. `packages.md` uses it for the package list.
