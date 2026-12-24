# Standard library

> [!WARNING]
> **`std.crypto` and Bloody's BLAKE3 implementation in `std.hash` are early pre-alpha and unaudited. Do not use them in production.** Their APIs will change. See [`crypto/`](crypto/README.md).

Bloody's standard library (`std`). Run `bdc map 'std.path.*' --docs` to list a namespace. For services such as `std.sys.Fs`, see [`bdc guide effects`](../docs/guide/effects.md); for conventions, see the [style guide](../docs/bloody-style.md).

## Layout

Core types, facades, and single-file modules live at the root of `std/` (such as `vec.bd`, `map.bd`, `sort.bd`, `log.bd`, `mime.bd`, `slot_map.bd`, `soa.bd`, and `worklist.bd`), alongside focused subdirectories:

| Area | Subdirectories |
| --- | --- |
| Collections & data structures | `algebra/`, `btree/`, `bytes/`, `heap/`, `map/`, `patch/`, `vec/` |
| Text, encoding & web formats | `enc/`, `json/`, `parse/`, `text/`, `url/` |
| Math & numerics | `bigint/`, `math/` |
| Compression, crypto & serialization | `bind/`, `bit/`, `compress/`, `crypto/` |
| OS, host services & FFI | `ffi/`, `mem/`, `os/`, `path/`, `sys/` |
| Concurrency, runtime & tooling | `cli/`, `hot/`, `meta/`, `perf/`, `rt/`, `sim/`, `sync/`, `test/`, `ws/` (compiler diagnostic and trace types) |

## Tests

```sh
bdc check std/
bdc test std/sort_tests.bd
```
