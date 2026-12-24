# System services (`std/sys`)

`std/sys/` holds the standard library's granular capability services (`Fs`, `Net`, `Poll`, `Signals`, `Env`, and others), together with their machine layers, platform PALs, and focused test layers. It is a plain subfolder of `std` with no nested `package.bd`. The `Process` service itself is declared in sibling `../sys.bd`, while `process.bd` provides `SystemProcess` and `Process.Test`. Production (non-test) `.bd` files keep flat `namespace` headers (`std`, `std.sys`, or `std.rt`), though `dns.bd`, `shared_rw_map.bd`, and `uring.bd` switch between them mid-file; `*_tests.bd` files may use dedicated test namespaces. `Host` is not a separate service: it is a composite layer bundle in `host.bd`.

## Subfolders

| Folder | Role |
| --- | --- |
| `fs/` | Host filesystem helpers (`os.bd`, `stat.bd`, `tree.bd`), exposed through the `fs.bd` facade |
| `host/` | Host directory helpers, exposed through the `host.bd` facade |
| `pal/watch/` | Recursive filesystem-watch backends: `darwin.bd`, `linux.bd`, `linux_guard.bd`, `windows.bd`, fronted by the `pal/watch.bd` facade |
| `pal/win/` | Windows PAL modules: `fs/`, `host/`, `net/`, `kernel`, `paths`, `poll`, `signals`, `tls_roots`, with sibling facades `fs.bd`, `host.bd`, and `net.bd` beside `fs/`, `host/`, and `net/` |
| `poll/` | Readiness-queue backend and in-memory test layer (`poll.bd` facade) |
| `process/` | Cross-platform child-process spawn and stream-capture entry points (with `.Windows`/`.Wasm` guards and dispatch) alongside the POSIX spawn path (`capture/`, `process.bd` facade) |
| `signals/` | POSIX signal, SIGPIPE, and Linux TID handling with a test layer (`signals.bd` facade) |
| `win_process/` | Windows process launch, overlapped pipes, batching, and offline helpers (`argv_env.bd`, `batch.bd`, `pipes.bd`, `read_pipe.bd`, `run.bd`, `spawn.bd`) backing root `win_process.bd` |

## Top-level modules

- Filesystem: `fs.bd`
- Networking: `net.bd`, `dns.bd`, `ip.bd`, `socket_addr.bd`, `unix.bd`, `tls_roots.bd`, `darwin_tls_roots.bd`
- Async and shared I/O: `uring.bd`, `advise.bd`, `shared_map.bd`, `shared_rw_map.bd`, `timer_heap.bd`
- Processes and shell: `env.bd`, `sh.bd`, `read_pipe.bd`
- Terminal: `color.bd`
- Runtime and capabilities: `caps.bd`, `telemetry.bd`, `clotmon.bd`, `swep.bd`, `width_ctl.bd`
- Other top-level services and facades: `host.bd`, `poll.bd`, `process.bd`, `signals.bd`, `win_process.bd`

Each root facade fronts the folder of the same name:

- `fs.bd` fronts `fs/`
- `host.bd` fronts `host/`
- `poll.bd` fronts `poll/`
- `process.bd` fronts `process/`
- `signals.bd` fronts `signals/`
- `win_process.bd` fronts `win_process/`

## `read_pipe.bd` layering

The three `read_pipe.bd` files are not duplicates (paths relative to `std/sys/`):

- `process/capture/read_pipe.bd` — defines `ReadPipeChild` and the cross-platform public entry points (`spawn_stdout_raw`, `ReadPipeChild.read_some`, `ReadPipeChild.close`, `ReadPipeChild.abort`, and `run_raw_inherit`), guarding `.Wasm`, dispatching `.Windows` to `win_process/read_pipe.bd`, and running POSIX inline
- `read_pipe.bd` — adds `ReadPipeChild.pid`, `ReadPipeChild.read_within`, and POSIX-only `read_fd_within` (`ENOSYS` on Windows and Wasm)
- `win_process/read_pipe.bd` — holds the private `win_*` Windows helpers, including `win_read_pipe_until` backing `read_within` (note `win_run_raw_inherit` runs with `iocp = 0` rather than IOCP)

## Test layers

`poll/test_layer.bd` and `signals/test_layer.bd` provide fake or test layers beside their services. Broader filesystem, environment, and network test and simulation layers live in `std/test/`, `std/sim/fs.bd`, `std/sim/env.bd`, and `std/sim/net.bd`.

## Check

```sh
bdc check std/sys/
bdc test std/sys/process_tests.bd   # narrow; use --all-reaching std/sys/ for the full folder
```
