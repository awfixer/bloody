# Old Guidelines Archive

This file preserves the pre-migration project guidelines and community metadata for the repository then known as `anomalyco/blood` at commit `bedb0ec`. The repository was reset for the Bloody / BDC / `.bd` migration on 2026-12-23, and its previous Git history was removed. These files were deleted after being archived here; this archive is historical reference only and is not normative for the migration.

## Archived files

- `README.md`
- `AGENTS.md`
- `apps/bgrep/AGENTS.md`
- `compiler/llvm/AGENTS.md`
- `pkg/sql/AGENTS.md`
- `pkg/terminal/AGENTS.md`
- `pkg/ui/AGENTS.md`
- `pkg/ui/linux/AGENTS.md`
- `CODE_OF_CONDUCT.md`
- `.github/SECURITY.md`
- `.github/PULL_REQUEST_TEMPLATE.md`
- `.github/CODEOWNERS`
- `.github/ISSUE_TEMPLATE/bug_report.md`
- `.github/ISSUE_TEMPLATE/compiler_bug.md`
- `.github/ISSUE_TEMPLATE/feature_request.md`
- `.github/ISSUE_TEMPLATE/config.yml`

---

## Source: `README.md`

<div align="center">

<img src="docs/assets/blood.svg" alt="Blood" width="320">

**A stupidly fast language for building anything.**

[Website](https://blood-lang.org) · [Get started](#get-started) · [Guide](docs/guide/README.md) · [Examples](examples/README.md)

</div>

https://github.com/user-attachments/assets/57507bdd-90f0-4909-9957-9301376fa681

> [!WARNING]
> **Blood is early pre-alpha and will change a lot, with no backward compatibility before 1.0.**
> The ownership checker has [known gaps](.github/SECURITY.md#what-blood-does-and-doesnt-protect). The cryptography and TLS are unaudited. **Do not use them in production.**

Blood is a systems programming language. It compiles to native code and WebAssembly.

- **Incremental checks.** `blood check` reuses earlier results, and `blood test` skips tests whose results can't have changed. In Blood's own 3.6 million lines, checking a one-line change to a compiler function took about 0.2 seconds.
- **Easy to test.** Functions list the services they use, such as the file system or the clock, so tests can replace them. The compiler resolves service calls at compile time.
  - **Property-based testing** runs a test with generated input and shrinks failures to small examples.
  - **Model checking** tests a condition in every reachable state of a finite model, using the [`verify`](pkg/verify/) library.
- **Memory safety.** Blood checks ownership at compile time, with no garbage collector and no lifetime parameters.
- **Structured concurrency.** Tasks can race, run in parallel or have a time limit. A scope waits for all of its tasks before it returns.
- **Compile-time code generation.** `@derive` generates JSON, command-line and HTTP code.
- **Batteries included.** The repository includes libraries for [native UI, SQL, HTTP and more](#batteries-included).
- **Small WebAssembly.** Our benchmark module is [25% to 27% smaller than the Rust version](bench/wasm/README.md#size) after gzip compression.

## Get started

Run these commands in a terminal:

```sh
curl -fsSLO https://github.com/anomalyco/blood/raw/HEAD/tools/install/install.sh &&
  sh install.sh
export PATH="$HOME/.blood/bin:$PATH"

blood new hello && cd hello
blood test
blood run
```

Or paste this prompt into your coding agent:

```text
Set up Blood from https://github.com/anomalyco/blood and read its skill.
```

| Platform | Needs |
|---|---|
| macOS 15+ on Apple Silicon | Xcode Command Line Tools |
| Linux x86-64 | glibc 2.27+, Clang 16+, an Intel Haswell or AMD Zen CPU or newer |
| Linux arm64 | glibc 2.27+, Clang 16+, an AWS Graviton2 or Raspberry Pi 5 CPU or newer |
| Windows 10/11 x86-64 | Experimental, see the [Windows guide](docs/windows-bootstrap.md) |

To build for older CPUs, set `BLOOD_CPU=generic`. WebAssembly builds need `wasm-ld`. See [`docs/targets.md`](docs/targets.md) for all `--target` values.

On macOS and Linux, `blood update` installs the latest release, and Blood downloads the compiler version a project pins if you don't have it. On Windows, run the installer again. Blood sends no usage data and never checks for updates by itself.

## Examples

Paste an example at the end of `main.blood` in the `hello` project and run `blood test`.

### Replace a service in a test

`provide` gives `page_size` an in-memory file system for this test.

```rust
fn page_size() -> u64 needs { std.sys.Fs } {
    let text = std.sys.Fs.read_text("page_size.txt") ?? ""
    std.num.parse_u64(text.trim()) ?? 25
}

test "read the page size from a file" {
    provide { std.sys.MemFs } {
        std.sys.write_text("page_size.txt", "50\n")?
        assert page_size() == 50
    }
}
```

### Find a pagination error

This property test fails because `page_count` rounds down when the last page is partly full.

```rust
fn page_count(rows: u64) -> u64 { rows / 25 }

test "all rows fit on the pages" (seed: u64, mut random: std.Tape) {
    let rows = random.pick(1000)
    assert page_count(rows) * 25 >= rows
}
```

With seed 0, `blood test` shrinks the input from 535 rows to 1 row. Running the printed `--replay` command shows `assertion_failed: 0 < 1`.

### Race two requests

`race` takes the first result, cancels the other simulated request and waits for it to stop.

```rust
test "the faster replica responds first" {
    provide { std.tasks.Tasks.Deterministic } {
        let source = race {
            { std.tasks.sleep(std.time.millis(40))?; "primary" },
            { std.tasks.sleep(std.time.millis(10))?; "replica" },
        }
        assert source == "replica"
    }
}
```

## Batteries included

Blood has its own libraries for native UI, databases, networking, data formats, compression and more. They live in the same repository as the compiler.

### Native apps

The `ui` library draws native windows on the GPU and includes controls, layout, text and animation.

<img src="docs/assets/ui.png" alt="A release checklist app with four switches, a progress bar and a Publish button" width="400">

This code draws the switches and the button, and handles their clicks. The [whole app](pkg/ui/examples/checklist.blood) is 64 lines.

```rust
v.col("card", ui.Box { style: card }) { mut v =>
    for i in 0..4u64 {
        if i > 0 { ui.kit.divider_h(mut v, "d${i}", .Dark) }
        ui.kit.switch(mut v, ITEMS[i], ITEMS[i], s.done[i], .Toggle(i), .Dark)
    }
}
ui.kit.button(mut v, "publish", label, btn, .Dark, .Publish)
```

```rust
fn on(mut s: State, move msg: Msg, move cmds: ui.Cmds<Msg>) -> ui.Cmds<Msg> {
    match msg {
        .Toggle(i) => { s.done[i] = !s.done[i]; s.published = false }
        .Publish => s.published = true
    }
    move cmds
}
```

To run the app:

```sh
git clone https://github.com/anomalyco/blood && cd blood
blood run ui.checklist.main
```

On macOS, `ui` needs Xcode Command Line Tools 16.3 or newer. On Linux, it needs Clang 19 or newer, a Vulkan driver, `wgpu-native` v29 in `/usr/local`, and the development packages for Wayland, XCB, xkbcommon, FreeType, HarfBuzz and Fontconfig. Browser apps use the separate [`ui.web`](pkg/ui/web/) package.

### SQL

`sql` maps query results to structs. This example uses `bsqlite`, a SQLite implementation written in Blood. There is also a PostgreSQL client. To use it in a project, [add the packages](docs/guide/packages.md) `sql` and `sql.sqlite`.

```rust
@derive(sql.Row)
struct Order { customer: str, total: i64 }

test "find orders over 100" {
    provide { std.sys.Clock.Live, sql.sqlite.Memory } {
        sql.exec_script("CREATE TABLE orders(customer TEXT, total INTEGER)")?
        let _ = sql.exec(
            "INSERT INTO orders(customer, total) VALUES(?, ?), (?, ?)",
            [sql.text("Acme"), sql.int(45), sql.text("Beacon"), sql.int(180)],
        )?
        let query = "SELECT customer, total FROM orders WHERE total > ?"
        let rows = sql.query_as<Order>(query, [sql.int(100)])?
        assert rows.len() == 1 && rows[0].customer == "Beacon"
    }
}
```

### HTTP and JSON

`@derive(http.Api)` generates a router and a client from one definition. The test calls the API without opening a socket. This example needs the `http` package.

```rust
@derive(std.Json, Eq, Show)
struct User { id: i64, name: str }

@derive(http.Api)
service Users {
    @http.get(path: "/users/{id}")
    fn get(id: i64) -> User
}

layer UsersLive: Users {
    fn get(id: i64) -> User { User { id, name: "Ada" } }
}

test "get a user" {
    provide { UsersLive, Users.App, http.Call.Loopback } {
        assert Users.Client { base: "http://local" }.get(42)?.name == "Ada"
    }
}
```

### More libraries

| Area | Packages |
|---|---|
| Apps and terminals | [`ui`](pkg/ui/), [`tui`](pkg/tui/), [`terminal`](pkg/terminal/), [`vt`](pkg/vt/), [`motion`](pkg/motion/) |
| Databases | [`sql`](pkg/sql/), [`bsqlite`](pkg/bsqlite/), [`pg`](pkg/pg/), [`redis`](pkg/redis/), [`kv`](pkg/kv/) |
| Networking and monitoring | [`http`](pkg/http/), [`grpc`](pkg/grpc/), [`jsonrpc`](pkg/jsonrpc/), [`otel`](pkg/otel/), [`metrics`](pkg/metrics/) |
| Data formats | [`toml`](pkg/toml/), [`yaml`](pkg/yaml/), [`csv`](pkg/csv/), [`cbor`](pkg/cbor/), [`msgpack`](pkg/msgpack/), [`proto`](pkg/proto/), [`md`](pkg/md/) |
| Compression and archives | [`std.compress`](std/compress/) (deflate, gzip, zstd), [`lz4`](pkg/lz4/), [`xz`](pkg/xz/), [`snappy`](pkg/snappy/), [`zip`](pkg/zip/), [`tar`](pkg/tar/) |
| Text | [`regex`](pkg/regex/), [`diff`](pkg/diff/), [`fuzzy`](pkg/fuzzy/), [`syntax`](pkg/syntax/) |
| Images, audio and math | [`image`](pkg/image/), [`audio`](pkg/audio/), [`color`](pkg/color/), [`math`](pkg/math/) |

### Tools

The `blood` command builds, checks, lints, tests, benchmarks and profiles code. It also manages packages and includes a language server.

## Repository

| Directory | Contents |
|---|---|
| [`examples/`](examples/README.md) | Small programs |
| [`apps/`](apps/) | Applications including [`bgrep`](apps/bgrep/), [`bfd`](apps/bfd/) and [`bjq`](apps/bjq/) |
| [`std/`](std/) | Standard library |
| [`pkg/`](pkg/) | First-party packages |
| [`compiler/`](compiler/) | Self-hosting compiler |
| [`bench/wasm/`](bench/wasm/README.md) | WebAssembly benchmarks |
| [`skills/blood/`](skills/blood/SKILL.md) | Instructions for coding agents |

## Issues and license

Bug reports and ideas are welcome in [issues](https://github.com/anomalyco/blood/issues). We're not taking outside pull requests. Report security problems [privately](.github/SECURITY.md).

Blood is [MIT licensed](LICENSE).

---

## Source: `AGENTS.md`

# Blood

Self-hosting systems language written in Blood (native host bindings where needed). **Goal:** seconds from edit to complete verdict (types, ownership, reaching tests), through Blood only.

## Route

- **Write Blood (syntax, idioms, CLI, stdlib & `pkg/`):** [skills/blood/SKILL.md](skills/blood/SKILL.md)
- **Compiler/stdlib/pkg workflow:** [docs/compiler-workflow.md](docs/compiler-workflow.md)
- **Style, naming, UI & build DSLs:** [Blood style guide](docs/blood-style.md) (packages, visibility, tests, [build DSLs](docs/blood-style.md#build-dsls-from-ordinary-functions), lint), [Blood Lexicon](docs/lexicon.md) (naming, folders), [native and terminal UI](docs/guide/ui.md).
- **Visibility today:** write `pub` on exported items and exported `pub struct` fields, and `priv` on hidden items and fields; never leave new helpers bare. Before changing an existing `priv`, check the [planned visibility rules](docs/blood-style.md#visibility).
- **Defaults & trust boundaries:** [docs/blood-defaults.md](docs/blood-defaults.md)
- **Profiling & speed:** [docs/guide/perf.md](docs/guide/perf.md)
- **Releasing:** [docs/releasing.md](docs/releasing.md)
- **Security:** [.github/SECURITY.md](.github/SECURITY.md)
- **Open work:** GitHub Issues (`pain`, `debt`)
- **Doc freshness:** query live symbols/docs via `blood map` / `blood show` (do not copy inventories into markdown); keep `AGENTS.md` <= 8 KiB, zero `file:line` refs or broken paths, and tag slim invariant docs `Status: normative` in lines 1-5.
- **Package-local guides:** `compiler/llvm/AGENTS.md`, `pkg/ui/AGENTS.md`, `pkg/ui/linux/AGENTS.md`, `pkg/terminal/AGENTS.md`

## Workflow

Iterate with `blood test` (auto-syncs default branch unless `--frozen`; piped output is compact). Run `blood check` and `blood lint` once at the end (plus `blood build` for binaries):

```sh
blood load .                                          # once; .blood/store else .blood/store-main (--db / $BLOOD_DB)
blood test -k 'name' path/to/file_tests.blood         # inner loop; --help / --help-all for all verbs
blood check compiler/own/ && blood lint compiler/own/ # finish gate (once at end; covers untested code)
blood build --dev blood.drive.main -o /tmp/blood-dev  # omit --dev for a release self-build
```

Set `BLOOD_STD_STORE=0` (or empty) to disable mounting the sealed `std-store`; an invalid explicit path fails closed.

## Docs in the code

`blood map compiler/own --docs` lists what a directory holds, and `blood show --docs std.Vec.get` prints one definition's docs. Change `///` comments, `Note` text and CLI behavior in the same commit as the code, along with any version or table a drift test compares.

## Invariants

- **Language & tooling:** write compiler, stdlib, packages, apps, and new repo tooling/config in Blood (or data-in-Blood like `package.blood`), not new `.sh`, `.ps1`, `.py`, or heavy `.yml` (keep Actions YAML thin). Rust is confined to `bench/wasm/rust/`, `bench/1brc/rust_1brc.rs`, and `bench/scheduler-eval/rust/`; Go to `bench/scheduler-eval/go/` (excluded test oracles stay out of the public export); Python is forbidden outside `tools/kaizen-check --strict`.
- **Pre-alpha, zero back-compat [remove when cutting Blood 1.0]:** no `@deprecated`, compat layers, legacy wrappers, or dead enums (syntax, internal APIs, CLI flags, `B2_*` env vars, wire codecs). Delete the old path, retarget tests, and sweep callers, docs, `tools/`, and `.github/workflows/` in one commit. Keep JSON `schema_version: 1`; bump binary on-disk headers only when old local caches would misread bytes.
  - *Allowed exceptions (`tools/kaizen-check`):* external OS/protocol/RFC/UCD parity (`kaizen:allow-compat`), or a real seed/cutover blocker (`compat: expires: YYYY-MM-DD`, <=30d, plus a GitHub `debt` issue `#N` and concrete deletion trigger on the same line — never rewrite a met trigger into vague prose).
  - *Live in-tree exceptions:* `retired_verb_hint` messages for retired verbs (`edit`, `status`, `forge`, `key`, excluded from `VERB_SPECS` and rejected as `UnknownCommand`; legacy `B2_*` fallback was retired after the `v0.0.16` seed pin).
- **One canonical thing:** one type, API, knob, and flag per concept; never put an unimplemented CLI flag in `--help` (remove when retiring, re-add when implemented).
- **Eval-gated DX:** test formatting, diagnostic, or syntax/DX changes on agent evals; keep one canonical AST and pick hard-reject vs. warn-and-normalize by measured eval friction vs. compiler cost.
- **Measure first:** profile with `blood profile` before optimizing, climb explicit checks (`@budget`) only at measured hotspots, and add no speculative heuristics. Keep `--against` for a rival command (`profile`-only today) and `--compare` for a saved baseline (`bench` offers `--compare`, `--save`, `--twin`; see `VERB_SPECS` in `compiler/drive/cli_parse.blood`).
- **Effects & honest boundaries:** never add undeclared `needs` on a `trait` `impl`; do not widen `Host` or `std.os.Libc` (use granular `std.sys.*`). Never oversell boundaries (`allow_ffi: true` is trusted native code, `requires`/`ensures` are runtime contracts, Windows `x86_64` is experimental in `0.x`, `pkg/tls` is unaudited).
- **Names & env vars:** use plain names (`blood-dev` over `bdev`, `--seeds` over `--shuttle`); keep internal codenames and legacy prefixes out of paths, flags, and user-facing text. Env vars use `BLOOD_*`; `BLOOD_JOBS` is RAM-aware with no arbitrary cap. Respect CI's peak-RAM ceiling.
- **Zero `unsafe`:** none in `.blood`; clone heap owners explicitly with `.clone()` (no `/// hand:` boilerplate stamps; log systemic gaps as GitHub `pain` issues).
- **Outside judges & drift:** verify LLVM emitter changes with real `clang` / `wasm-ld`, parser changes on the full repo, and runtime/allocator changes under `BLOOD_RT_SCRUB=1 BLOOD_RT_NOCACHE=1`. Run `compiler/drive/skill_drift_tests.blood` and `skills/blood/check-examples` when changing a verb, diagnostic code, or taught form.
- **Ledgers & grep safety:** file a GitHub `pain` issue before working around Blood friction or duplication; note deletion triggers inline with `compat: expires: YYYY-MM-DD (#N)` (and a `debt` issue) when adding temporary migration glue. Never run unignored `grep -r` from repo root without excluding `target/` (prefer `rg` or name `std/ compiler/ pkg/ apps/`).

---

## Source: `apps/bgrep/AGENTS.md`

# bgrep

## Reference notes

Moved from the README when it was rewritten for users. Keep the README's flag tables in step with
`HELP_TEXT` and the `BgrepCli` struct; `BgrepCli` is the source of truth.

### Key files and checks

- `cli.blood` holds the `BgrepCli` flag struct and value parsers (`parse_encoding_mode`,
  `sort_value`, `color_value`, `hyperlink_value`, `parse_filesize`). `cli/parse.blood` holds
  argv scanning, config-file expansion, `HELP_TEXT` and `VERSION_TRIPLE` (the one version fact).
- `fragments.blood` and `fragments/write.blood` are the opt-in `--cache` index.
  `open_fragments` lists every option that disables it. The cache only learns files whose
  mtime and ctime are before the current second.
- `file/decompress.blood`: gzip and zstd decode in process; bzip2, xz, lz4 and `.Z` spawn
  `bzip2`, `xz`, `lz4` or `uncompress` (on Windows the tool runs once and its output is replayed).
- Build: `blood build bgrep.main -o bgrep`. Test one file: `blood test apps/bgrep/<name>_tests.blood`.
- Trap when scripting checks: with no path operand, bgrep reads stdin whenever fd 0 is a pipe,
  file or socket. Running a test script through `bash -s` or `ssh host 'bash -s' < script`
  makes `bgrep PAT` search the script itself. Redirect `< /dev/null` or pass a path.

### Implementation facts

A recursive line-oriented searcher written in Blood with ripgrep-compatible human and `--json`
output (suitable for OpenCode's `OPENCODE_RG_BIN` seam). Plain literals normally take the SIMD
path, and regex patterns compile through `pkg/regex`. `bgrep` and every package it builds from
compile zero C sources and have no `unsafe` blocks. It reaches the OS through `std` and one
`pkg/walk` FFI symbol, Darwin's `getattrlistbulk(2)`.

The tests cover selected ripgrep compatibility cases.

Default is regex. Plain literals normally take the SIMD path; `-F` treats patterns literally.
Anchored literals (`^lit`, `lit$`, `^lit$`, `\Alit`, `lit\z`) scan newline-augmented needles via
SIMD probes (matching `rg`'s LF/EOF semantics, without matching before `\r\n`). `pkg/regex` uses
pinned UCD 16.0.0 tables.

- **Reading and streaming:** searches read in 256 KiB chunks. Early-exit modes (`-q`, `-l`,
  `--files-without-match`, `-m1`) can start in 64 KiB blocks, and large files may switch to mapping
  or parallel reads.
- **Binary size:** the uncompressed `0.1.9` executables are 4.25 MiB on Linux x86-64 and 3.82 MiB on macOS arm64.
- `--ignore-file` (leading-`/` anchoring on POSIX **and** Windows roots).
- `-z`/`--search-zip`: pure-Blood zero-fork `.gz`/`.zst`, with `bz2`/`xz`/`lz4`/`Z` fallback.
- On Linux and macOS, unsorted searches of one directory can reuse a local index, so repeated
  selective searches read fewer files. It stores file names, metadata, selected two-byte search
  prefixes and hashed fragment bitsets.

### Known deviations (full wording)

- A NUL past the first 64 KiB of a named file follows how `rg` reads that file, at any size.
  Outside macOS, `rg` memory-maps regular files by default when given at most ten of them; `--mmap`
  asks for it regardless. `rg` does not memory-map on macOS.
  A mapped file is text until the first printed line (match or context) that holds a NUL, which
  ends output with `binary file matches`. A file `rg` reads with `--no-mmap`, on macOS, or behind
  a UTF-8 byte-order mark ends output at the 64 KiB read that receives the NUL. A multiline (`-U`)
  match block that holds the NUL ends output the same way in both. bgrep still differs from `rg`
  for UTF-16 or `-E` decoded files; for `-A`/`-B`/`-C`, `--passthru` and `--json` after a
  read-buffer NUL; for `-U` with context, `--json`, `--passthru`, `-v` or `-m`; for walked files
  under `--mmap` with `-c`, `--count-matches`, `-l`, `--files-without-match`, `-q` or `-U`; and, in a file of 2 MiB or more, for a read-buffer NUL
  after a line longer than 64 KiB.

### More details cut from the README

- `--json` submatches carry an optional `replacement` under `-r` (`output.blood`), and `end`
  records carry `binary_offset` when a NUL stopped the search (`file.blood`).
- Config file (`BGREP_CONFIG_PATH` / `RIPGREP_CONFIG_PATH`): each line is trimmed of surrounding
  whitespace, a leading UTF-8 BOM is accepted, and the unreadable-file warning names the
  environment variable (`cli/parse.blood` `parse_config_bytes`).
- Walked binary files (`walk/seq.blood`, `walk/par.blood`, `file.blood`
  `reports_walked_binary_prefix`, `file/stream.blood`): for a NUL at `at < READ_BLOCK` (64 KiB)
  in a buffered file (not `--mmap` / `MmapMode.Always`), only complete lines inside the initial
  3-byte decoded BOM probe (`BOM_PEEK`, when `peek_len > 0 && at >= peek_len`; a stripped UTF-8
  BOM sets `peek_len == 0`) are eligible. If complete lines exist within `peek_len`, line modes
  (not `-U`, `--passthru`, `-c`, `--count-matches`, `--files-without-match`) search them and
  print `WARNING: stopped searching binary file after match (found "\0" byte around offset N)`;
  otherwise (including `at < peek_len`, `peek_len == 0`, or `--mmap`) the file is skipped.
  Named binary files print `binary file matches (found "\0" byte around offset N)` in line output;
  `-c`, `-l` and `--json` print a count, path or records instead (`emit_explicit_binary_hit`).
- Flushing: `SinkMode.LineFlush` (TTY or `--line-buffered`) flushes per line only for `--json`
  and `--vimgrep`; other output flushes per rendered chunk. `SinkMode.Flush` uses 64 KiB
  (`OUT_CHUNK`) on sequential paths, while single-directory parallel walks flush progressively
  (1 KiB, 1 KiB, 8 KiB, then up to `FLUSH_COALESCE_BYTES` = 32 KiB).
- `--path-separator` rejects bytes at or above `0x80`, `""` resets it, and on Windows it also
  replaces `\`. It never changes `--json` `path.text`.
- `--hyperlink-format`: `hyperlink_value` (`cli.blood`) accepts only `none`, `default`, `file`,
  `grep+`, `kitty`, `vscode`, `vscode-insiders`, or a `file://` prefix; other values (including
  unknown preset names and non-`file://` templates) fail with `Fault.Usage` (exit 2). Every
  accepted value except `none` maps to `HyperlinkFormat.Default`, so custom `file://` hosts and
  templates are ignored; link targets are percent-encoded `file://<path>` URLs (Windows `\`
  mapped to `/`, relative paths unresolved, while the displayed path stays verbatim) and only
  appear when colour is on (`push_path_styled` / `push_osc8_url_byte`).
- `--sort created` on Linux reads `stat` (not `statx`), so it always sorts by `st_ctim`
  (`main.blood` `stat_time`).
- `-z` on Windows: a walked bzip2/xz/lz4/`.Z` file goes through `spawn_tool`, which fails with
  `ToolRequired`; only explicit paths and stdin run the tool there (`file/decompress.blood`).
  With `-U` or `--null-data`, decompressed output is capped at `ZIP_WHOLE_MAX_BYTES` (128 MiB).
- Exit code `2` also covers a run with no path operand where filters leave nothing to search
  (`bgrep: No files were searched...`).

---

## Source: `compiler/llvm/AGENTS.md`

# LLVM emission

- Layout is decided once in `compiler/codegen/layout.blood`; call ABI decisions live in `compiler/codegen/abi.blood`'s `FnAbi`, rendered here through `render_*_abi`.
- Render parameter, return, and sret attributes through `render_*_abi` / `render_sret_arg`.
- `SretAccess.Writable` is for C aggregate calls/declarations; callbacks retain their existing attributes.
- No boolean mode parameters: name the fact with an enum. `blood lint` holds the rules that can be checked; there is no fixed line or parameter cap.
- Shared flat-block and loop queries belong to `metadata/loops.blood` (with `backedges`, `loop_attachments`, and their public types/constants in `metadata.blood`).
- Writers state what they wrote: a typed definition's loop fact (`IrFnDef.looped`, `IrGlueHead.looped`), a text definition's `align 64` in its own header (`loop_align`), and the runtime unit's linkage word (`link`). Nothing reads emitted text back to learn either; an inline loop sets `fe.looped` (or `Tramp.looped`/`TagWalk.looped`) where it writes the back edge.
- `BirModule` uses unified `@derive(bind.Pack)` BIR wire v31 (`BirWireEnvelope`, `BirPackedFunction`, `BirFrames`); `BirModule.refs` is typed `BirRef`. Read a def's role through `EmitMemo.syms` (built once by `build_emit_syms` in `LlvmEmitMode.Unit` or `build_module_emit_syms` in `LlvmEmitMode.Module`), `ref_symbol_or_gap`, `bir_ref_layout`, or `nominal_hex`; never spell a name from another role's words or conflate `LlvmEmitMode` with symbol availability.
- Target 32-bit WASM32 flows through the shared spine via `CAbi.Wasm32`, `WasmSimd128`, the freestanding 32-bit runtime `compiler/llvm/runtime/freestanding.blood`, and its Wasm32 page source `compiler/llvm/runtime/wasm.blood`.
- Preserve emitted LLVM bytes when consolidating code; attribute order and whitespace count.
- `Emit` owns shared output, ABI memo, metadata and glue; `FnEmit` owns one function walk.
- Pass scoped state to body and call emitters (`Emit` + `FnEmit`).
- Frame debug locations and bounds, register storage, dropping and copies use typed policies.
- A shard of many units over one set of tables (a comptime library) emits through one `UnitShardBatch` (`prepare_unit_shard_batch`, `emit_fn_unit_in_batch`, `unit_const_rows_in_batch`): tables are checked, laid out and indexed once, and each unit writes the bytes `emit_fn_unit_in_shard` / `unit_const_rows` would. A unit hands back everything it borrowed from the batch (its stub, escape answers, effect and cleared result-enum layout refs) on success and on failure. The runtime helpers' records, which every unit carries, are claimed once (`RtClaims`); a unit claims only its other records, against them and its own.
- `emit_fn_unit_in_shard` and `unit_entry_ir_tracked` return `UnitEmission` (shard `rows` or entry `ir`) with `EmitMeta` (TLS and shared-definition digests recorded by their writers). Runtime declarations are the unit's `rt_decls` rows (picked from `runtime_decls(RtMode)` by `needed_unit_rt_syms`); `push_tracked_rt_decls` keeps a TLS row only when `EmitMeta` records it and fails `BodyGap` when the body reads a runtime TLS symbol the rows leave out.

---

## Source: `pkg/sql/AGENTS.md`

# pkg/sql

## Reference notes

Pure SQL database interface (`namespace sql`) shared by backend adapters (SQLite, PostgreSQL). Depends only on `std` (`caps: [.Clock]`, used by `SlowLog`); no FFI, `unsafe`, filesystem, or network access.

Check commands: `blood test pkg/sql/`, `blood test pkg/sql/sqlite/`, `blood test pkg/sql/pg/` (one test file or `-k` at a time). The README examples were compiled and run as a `sql.sqlite` test file (`provide { sql.sqlite.Memory }`); keep them in sync with the API.

### Service Seam

`pub service Db`: 10 monomorphic ops — 6 required, 2 public defaults, 2 package-private defaults.

| Group | Operations |
|---|---|
| Metadata / statements | `dialect`, `run(tx: TxScope, kind: BatchKind, s: str, params: [Val], stmt_id: u64) -> BatchOut`, `exec_script` |
| Transactions | `begin`, `commit`, `rollback` |
| Overridable defaults | `run_batch(tx: TxScope, ops: [BatchOp]) -> Vec<BatchOut>` sequentially delegates to `run`; `run_savepoint(tx_id: u64, op: SavepointOp, seq: u64)` rejects `seq == 0` with `Error.Usage` and emits `SAVEPOINT` / `RELEASE SAVEPOINT` / `ROLLBACK TO SAVEPOINT sp_<seq>` via `Db.run(TxScope.In(tx_id), BatchKind.Exec, ..., [], 0u64)`; `sql.pg` overrides for custom rollback-error handling |
| Package hooks | `priv fn in_tx_signal(sig: InTxSignal) -> Option<u64>` defaults `Option.None`; `priv fn in_tx_savepoint(tx_id: u64, op: SavepointOp, seq: u64)` rejects `seq == 0`, else delegates to `Db.run_savepoint`. Callable/overridable/forwardable only inside `pkg/sql`; external layers inherit defaults and cannot forward via `..` or harvest gate token. `ReadOnly`, `QueryBudget`, `SlowLog` forward both verbatim. |

- `stmt_id == 0` = uncached/unnamed; non-zero opts into per-connection prepared-statement cache unless pool uses `StmtCache.Off`. `StmtCache.Lru { cap: 0 }` fails `Error.Usage`. Both `TxScope.Auto` and `TxScope.In(tx_id)` honor `stmt_id`.
- Free generic helpers: `query_as`, `query_one`, `query_opt`, `scalar`, `scalar_opt`, `exec`, `exec_script`, `returning_one`, `returning_opt`, `returning_all`. Raw SQL strings are uncached (`stmt_id = 0`), decoded via `sql.Row` or single-cell `FromVal`. Scalar helpers require one-value records; accept empty `columns` metadata, reject `columns.len() > 1`. `scalar_opt` maps 0 rows and one `NULL` row to `None`.

### Placeholders & Dialects

`Dialect` = `Sqlite`, `Postgres`, `Mysql`, `Duckdb`; capabilities via `Dialect.caps() -> DialectCaps`. Hand-written SQL uses `?` (`?1`, `?2` to reuse). SQLite passes through; PostgreSQL rewrites unquoted `?` outside strings/comments to `$1`, `$2`, ..., skipping SQL already using `$1`. Builders (`Query`, `Update`, `patch_one`/`patch_opt`, `Template`, `migrate`) emit native placeholders: `?` for SQLite/MySQL, `$1`... for PostgreSQL/DuckDB.

### Values & Errors

`Val` variants: `Null`, `Bool(bool)`, `Int(i64)`, `Real(f64)`, `Text(str)`, `Bytes(Vec<u8>)`, `Ext { dialect, tag, binary, bytes }` (dialect-tagged payloads, e.g. PostgreSQL OID; build with `sql.ext`, inspect with `Val.as_ext`). Raw constructors: `null`, `bool`, `int`, `real`, `text`, `bytes`, `ext`. Pass `Option<T>` directly to `sql"..."`, `sql.bind`, or `ToVal.to_val`. Backends validate UTF-8 at boundary; raw non-UTF-8 text stays on backend-specific APIs. `Val.as_bool`/`FromVal for bool` accept `Bool` and `Int(0)`/`Int(1)`, rejecting all other integers. `FromVal` range-checks `i8`–`i32`, `u8`–`u64`; overflow/mismatch -> `Error.Decode`.

`Error` (`Copy, Eq, Show`): `Connection`, `Busy`, `Timeout`, `UniqueViolation`, `ForeignKeyViolation`, `Constraint`, `Syntax { at }`, `NotFound`, `Decode`, `Transaction`, `MigrationMismatch { version }`, `Usage`, `Internal`.

### `@derive(sql.Row)`

`sql.Row` is strictly pure: `columns() -> Vec<str>`, `from_indexed(r: Record, map: [u32]) -> Self from {} fails { Error }`. Derive on non-linear structs with named fields, or use `@derive(sql.Table)` (also emits `impl sql.Row`).

```blood
@derive(sql.Row)
pub struct Todo {
    pub id: i64, pub title: str, pub note: Option<str>, pub completed: bool,
    @sql.Row(column: "ord") pub order: i64,
}
```

- Field types: `bool`, `i8`–`i64`, `u8`–`u64`, `f32`, `f64`, `str`, `Vec<u8>`, custom `FromVal`, and single-level `Option<T>` thereof. `@sql.Row(column: "...")` renames; name must be non-empty.
- Compile-time reject: non-structs, linear structs, tuple structs, refined fields, unknown attribute keys, duplicate resolved column names, nested `Option<Option<T>>`, unsupported field types.
- `resolve_columns` maps names to indices once per query; skipped on 0-row sets so `query_one` returns `NotFound` and `query_opt` returns `None` even without backend column metadata. Duplicate `requested`, missing requested column, duplicate matching `Rows.columns`, or index > `u32` -> `Error.Decode`. Extra unrequested columns (including duplicates) ignored. `Rows.column_index` returns first match.

### Transactions & `InTx`

`tx` (`TxMode.Deferred`), `tx_write` (`Immediate`), `tx_with` open scoped `linear struct Tx` with `defer` rollback guard (`savepoint` opens nested `sp_N` inside `InTx`). Normal return commits; body or `commit` error triggers `Db.rollback(id)` (rollback failures ignored, primary error preserved).

`Tx` mirrors typed runners: `query_as`, `query_one`, `query_opt`, `scalar`, `scalar_opt`, `exec`, `returning_one`, `returning_opt`, `returning_all`. Accepts `Query`, renders for `Db.dialect()`, checks deferred errors, forwards effective `stmt_id` to `Db.run(TxScope.In(tx.id()), ...)`. Wrap existing `needs { sql.Db }` helpers with `provide { sql.InTx(tx.id()) } { ... }`.

- **Serialization/routing:** `InTx` serializes operations with outer `Db` under a `Mutex`; `run`/`run_batch` use `TxScope.In(tx_id)` preserving `stmt_id` and batching; ignores `TxMode` on `begin`; rejects `exec_script` with `Error.Usage` while healthy.
- **Savepoints:** nested `begin`/`commit`/`rollback` become strictly LIFO savepoints with distinct monotonic handles (never colliding with `tx_id`) and names `sp_1`, `sp_2`, .... Unknown, retired, or out-of-order `commit`/`rollback` handles -> `Error.Transaction`. Nested `InTx` layers allocate `sp_<seq>` from outermost enclosing `InTx` via `Db.in_tx_signal` to avoid `sp_1` collisions without rewriting raw SQL.
- **Raw savepoint guard:** while a managed savepoint is live, `run`/`run_batch` reject raw SQL `SAVEPOINT`, `RELEASE [SAVEPOINT]`, or `ROLLBACK [TRANSACTION [name] | WORK] TO [SAVEPOINT]` targeting that live `sp_<seq>` with `Error.Usage` (no poisoning). Covers quoted identifiers, PostgreSQL/DuckDB `U&"..."` Unicode identifiers (unsupported explicit `UESCAPE` conservatively rejected), comments, and `;`-separated statements under lex.blood dialect rules.
- **Allowed `TxScope`:** `Auto`, `In(tx_id)`, or only the top live savepoint handle; unknown, retired, or non-top live savepoint handle -> `Error.Transaction`, no poisoning.
- **Poisoning:** failed `ROLLBACK TO SAVEPOINT` issues no `RELEASE SAVEPOINT` and does not pop state; `InTx` poisons itself. Failed cleanup `RELEASE` or out-of-order rollback of a live non-top savepoint also poisons. All subsequent fallible `InTx` ops (including `exec_script`) fail `Error.Transaction`; infallible `dialect` remains available.
- **Outer rollback/cascade:** exiting poisoned scope does best-effort `Db.rollback(tx_id)` (ignore failure, preserve primary). Cascades across nested `InTx` savepoints: clean inner savepoint rollback leaves outer healthy; failed one poisons it. Nested `InTx(tx_id)` sharing exact `tx_id` propagates poison to enclosing `InTx` via `Db.in_tx_signal` if teardown `Db.rollback(tx_id)` fails. Direct caller `Db.rollback(tx_id)` rejects `Error.Transaction` without poisoning. `sql.tx*` callers swallowing an inner poison error will fail subsequent `Db.commit` with `Error.Transaction` once teardown rollback succeeds/retires tx; if teardown rollback fails (e.g. `Error.Busy` before rollback lease), error is ignored and next `Db.commit` is not guaranteed to fail—do not swallow poisoning errors. `sql.tx*` `defer` ignores redundant rollback error. Raw `Db.begin`/`Db.rollback` callers must propagate errors, allow `Error.Transaction` on repeated rollback, and must not rely on poisoned `InTx` leaving outer tx open.
- **Inline closures:** `tx`/`tx_write`/`tx_with` expand inline; invoke nested `sql.tx` inside a `needs { sql.Db }` helper, not directly in the enclosing `tx` closure.

### Composable Queries (`Query`, `Stmt`, `QueryBuilder`, `Param`)

`Query` is the single public dialect-neutral SQL value: static literal buffer plus holes sorted by non-decreasing byte offset for `Val` and deferred identifier slots. Placeholder syntax and identifier quotes are deferred to `build(dialect)` (`?` SQLite/MySQL; `$1`, ... PostgreSQL/DuckDB; backticks MySQL, double quotes elsewhere), allowing one `Query` to render for any dialect and splice into `QueryBuilder` without rewriting literals (including `?` inside strings).

- **Tier 1 protocol:** `@interpolator sql.begin(holes, static_bytes) -> QueryBuilder`, `lit(s)` accepts all `n + 1` alternating chunks (including empty `""`), `val(x: T)` reads `x: T where T: Param`, `finish(move b) -> Query`; enables `sql"..."` and `sql"""..."""`.
- **Deferred errors:** construction is infallible. First encoding/validation failure (`u64 > std.i64.MAX`, empty `list`, invalid `ident`) is stored; further appends become no-ops; propagates through nested embedding; returned by `build`, `prepare`, and all execution helpers without calling `Db`.
- **`Param` / `Column`:** `Param` covers all built-in `ToVal` types (`bool`, `i8`–`i64`, `u8`–`u64`, `f32`, `f64`, `str`, `Vec<u8>` as one BLOB, `Val`), `Option<T: ToVal>`, `Col<T>`, and `Query` (splicing). Custom `ToVal`: add one-line `impl sql.Param` delegating to `QueryBuilder.push_to_val` (alongside `push_val`, `push_ident`, `push_query`, `record_error`), or wrap with `sql.bind(x)`. `Column` only for `Query` and `Col<T>` so clause helpers reject bare strings at compile time. Borrowed `view str`: call `.to_owned()` (matching `ToVal`/`sql.text`).
- **Fragments:** `sql.frag(s)` trusted static SQL, fixed literals only; `sql.unsafe_raw(s)` explicit dynamic-shape allowlisted tokens (`"ASC"`/`"DESC"`), never untrusted input; `sql.ident(name)` validated eagerly via `validate_ident`, dialect-quoted at build; `sql.list(xs)` emits `(?, ...)`/`($k, ...)` for `IN`; empty slice records `Error.Usage` (avoids `IN ()`/`NOT IN` inversion), and `Vec<u8>` remains one BLOB parameter; `sql.bind(x)` one `ToVal` hole.
- **Prepared-statement strategy:** `with_prepare(mode)` / `prepare_mode()`:
  - `PrepareMode.Auto` (default): static-shape `Query.*` (including `returning_*`), `Tx.*`, `sql.column`, `sql.each`, `Batch.run`, `Batch.run_in` hash rendered dialect SQL with `std.hash.wyhash` (`0` -> `1`) and pass `stmt_id` to `Db.run`/`Db.run_batch` (preserved in `InTx` and adapter tx scopes). `Update.{exec, returning_*}`, `patch_one`/`patch_opt`/`Tx.patch_*` (static-shape), derived `T.{find, insert, update, delete}` also auto-hash without override. Dynamic-shape helpers skip hashing (`stmt_id = 0`): `sql.ident`, `QueryBuilder.push_ident`, `TemplateBuilder.ident`, `sql.list`, `sql.in_list`, `sql.not_in_list`, `sql.unsafe_raw`. Schema helpers remain static: `T.table()`, `T.cols()`, `T.cols_as(...)`, `Col`, `Col.of(...)`, `TemplateBuilder.col`, `sql.frag`, `sql.bind`.
  - `Always`: hashes dynamic shape too; only for bounded shapes.
  - `Never`: always `stmt_id = 0`, including `Query.prepare()`.
  - Pool-wide: set `stmt_cache: sql.StmtCache.Off` or `.Lru { cap }` (`cap: 0` -> `Error.Usage`) on `sql.sqlite.OpenOptions`, `sql.sqlite.MemoryOptions`, or `sql.pg.PoolConfig` (required on PostgreSQL behind PgBouncer transaction/statement pooling without protocol multiplexing); call `Pg.clear_stmt_caches()` after runtime DDL. Splicing a `Query` does not carry its `PrepareMode` (dynamic shape does propagate); set `with_prepare` on final `Query`.
- **Inspection/runners:** `build(dialect) -> (str, Vec<Val>)` borrows `q`, renders with checked 1-based `u64` placeholder numbering, enforces clause-joiner guards: inserts `"\n"` after trailing line comments before `)`/`sep`; unclosed literals, identifiers, dollar-quotes, or block comments -> `Error.Syntax { at }`. Also `is_ok`, `is_empty`, `param_count`, `prepare() -> Stmt`, `exec`, `query_as<T>`, `query_one<T>`, `query_opt<T>`, `scalar<T>` (single row/cell via `FromVal`; 0 rows -> `NotFound`), `scalar_opt<T>` (`None` on 0 rows or `NULL`, matching `sql.scalar_opt`), `returning_one<T>`, `returning_opt<T>`, `returning_all<T>`. Inside a transaction pass `q` to `tx.*` or run under `provide { sql.InTx(tx.id()) }`.
- **`prepare` / `Stmt`:** `Query.prepare(q) -> Stmt needs { Db } fails { Error }` renders a parameter-free `Query` for `Db.dialect()` into reusable affine `Stmt` (no `close()`; adapters manage per-connection LRU lifetimes). Fails with `q` deferred error or `Error.Usage` when `q.param_count() > 0` before calling `Db.dialect()`; then eager `Error.Syntax { at }` via `q.build(Db.dialect())` if guarded clause-joiner leaves literal/identifier/dollar-quote/block comment unclosed. Hashes rendered SQL unless `PrepareMode.Never` (`stmt_id = 0`). `Stmt` exposes `sql()`, `id()`, and 9 runners (`exec`, `query_as`, `query_one`, `query_opt`, `scalar`, `scalar_opt`, `returning_one`, `returning_opt`, `returning_all`), each taking `params: [Val]`.

### Clause Helpers

Pure `Query` combinators omit empty fragments without bare keywords: `join_queries`, `and_all`, `or_all`, `where_clause`, `where_all`, `where_any`, `set_all`, `opt(val, f)`, `eq`, `ne`, `lt`, `le`, `gt`, `ge`, `like`, `is_null`, `is_not_null`, `assign`, `in_list` (empty -> `1 = 0`), `not_in_list` (empty -> `1 = 1`), `order(col, Dir, Nulls)`, `asc`, `desc`, `order_by`. Joined fragments carry private delimiter-guard markers: `build`/`prepare` insert `"\n"` after trailing line comments and fail `Error.Syntax { at }` on unclosed quotes/comments; derived `Eq`/`Show` distinguish guarded joins from equivalent raw `frag(...)`.

### Typed Tables (`@derive(sql.Table)`, `Col<T>`)

`@derive(sql.Table)` requires header `@sql.Table(name: "...")` (compile error if omitted, duplicated or on a field) and a primary key (an `id` field or `pk: true`), with optional field attrs `pk`, `column`, `unique`, `sql_type`, `default_expr` (default PK: `id`). Emits: `{T}.Cols`, `T.c()`, `T.pk()`, `T.table()`, `T.cols()`, `T.cols_as(alias)`, `T.table_name()`, `T.pk_column()`, `T.column_defs()`, `T.create_table_sql(dialect)`, single-table CRUD (`T.find`, `T.insert`, `T.update`, `T.delete`, auto-cached via `Db.run`), `impl sql.Table for T`, and `impl sql.Row for T`. `T.cols_as(alias)` (and `sql.internal.table_cols_as`/`Col.of`) stays static-shape; pass fixed literal aliases. `T.patch_one`/`T.patch_opt` are not emitted because `std.meta.Item.Fn` lacks `type_params`; use `sql.patch_one`/`sql.patch_opt` or `Tx.patch_one`/`Tx.patch_opt`.

### Typed Templates (`@derive(sql.Params)`, `Template<P>`)

`tmpl` and `TemplateBuilder<P>` (`lit`, `ident`, `col`, `fragment`, `slot`, `record_error`, `finish`) compile reusable queries keyed by `Slot<P, T>` handles from `@derive(sql.Params)` (emits `{P}.Slots`, `P.slots()`). `Template<P>` exposes `is_ok`, `slot_count`, `bind(p) -> Query`, `build(p, dialect)` (delegates to `bind(p).build(dialect)`), and runners `exec`, `query_as`, `query_one`, `query_opt`, `scalar`.

### Batches (`Batch`, `BatchResults`)

`sql.batch()` / `Batch.with_capacity(cap)` (clamped upfront to 4,096) returns `linear struct Batch` wrapping `Db.run_batch`; queued batch cannot drop silently without `run`, `run_in`, or `discard`.

- Queue heterogeneous `Query`: `exec` (`ExecSlot`), `query_all<T: Row>`/`returning_all<T: Row>` (`RowsSlot<T>`), `query_opt<T: Row>`/`returning_opt<T: Row>` (`OptSlot<T>`), `query_one<T: Row>`/`returning_one<T: Row>` (`OneSlot<T>`). Each slot exposes `index()` and has process-unique batch ID.
- `Batch.run(move b)` / `Batch.run_in(move b, tx)` -> `BatchResults needs { Db } fails { Error }`. Fails first deferred `Query` error before `Db`. Empty batch still calls `Db.run_batch(scope, [])`, exposing poisoned `InTx`, stale `tx_id`, or poisoned pool as `Error.Transaction`. Any `returning_*` fails `Error.Usage` before `Db.run_batch` when `!Db.dialect().caps().has_returning` (e.g. MySQL). Each `Query` renders independently for `Db.dialect()`, forwards effective `stmt_id` in `BatchOp` (`0` for `Never` or `Auto` dynamic shape). Mismatched output count -> `Error.Internal`.
- `Batch.discard(move b)` abandons without calling `Db`.
- `BatchResults.exec`, `rows<T>`, `opt<T>`, `one<T>`, `len`, `is_empty`. Foreign/discarded slot, out-of-bounds index, or mismatched `BatchOut` variant -> `Error.Usage` (no trap).

### Bulk Helpers

`column<T>(q)` decodes one-column query to `Vec<T>`; `each<T>(q, f)` iterates until `Step.Stop` (both forward effective `stmt_id`); `load_many`/`load_many_chunked` and `load_many_with_key`/`load_many_chunked_with_key` (explicit `std.crypto.SipKey` for untrusted parent keys) group child rows by FK; `insert_many`/`insert_many_chunked` emit multi-row `INSERT ... VALUES` respecting `Dialect.caps().max_bind_params`.

### Identifiers & `Update`

`validate_ident(name)` enforces `^[A-Za-z_][A-Za-z0-9_]*$`, max `MAX_IDENT_LEN` 128 bytes; empty, leading digit, whitespace, quote, semicolon, dot, NUL, comment marker, or non-ASCII -> `Error.Usage`. `Query` identifiers, `Update`, `patch_one`/`patch_opt` emit validated identifiers dialect-quoted (backticks on MySQL; double quotes on SQLite/PostgreSQL/DuckDB), so keywords like `order`/`user` are safe.

`Update` builds safe `UPDATE` statements:

- `Update.new(table)` validates `table`.
- `set`, `set_null` (`"col" = NULL`, no bind), `set_default` (`"col" = DEFAULT`, no bind; build fails `Error.Usage` when `!dialect.caps().has_set_default`, e.g. SQLite), `set_patch<F: PatchField>(col, p, not_null: bool = false)`, `set_if_some`: validate `col`, reject duplicate `SET` assignments with `Error.Usage`.
- `where_eq`, `where_query(q)` combine predicates with `AND` (parenthesize `where_query` when multiple). `where_query` rejects `q` deferred errors and empty/whitespace-only queries with no value/ident holes via `Error.Usage` (comment-only not rejected eagerly); during `build`, scans rendered fragment under dialect quoting/comment rules, failing `Error.Syntax { at }` (offset in fragment) on unterminated literals, identifiers, dollar-quotes, or block comments (non-nested SQLite/MySQL; nested PostgreSQL/DuckDB). Appends `\n` after unterminated trailing line comment (`--`, requiring trailing whitespace/control/EOF on MySQL; plus `#` on MySQL; `--` also ends at `\r` on PostgreSQL/DuckDB) so it cannot swallow `)`, `AND`, or `RETURNING` (default server modes: MySQL `ANSI_QUOTES`/`NO_BACKSLASH_ESCAPES` off, `/*!...*/` opaque non-nested; PostgreSQL/DuckDB `standard_conforming_strings = on`). Continues 1-based `$N` numbering after `SET`; propagates dynamic shape, ignoring `q`'s `PrepareMode`.
- `returning(cols)` (non-empty validated) / `returning_star()` append `RETURNING`.
- `build(dialect) -> (str, Vec<Val>)` fails `Error.Usage` on zero `SET` columns, missing `WHERE` without `allow_unbounded()`, unsupported `RETURNING`/`DEFAULT`, or (SQLite/MySQL/DuckDB) two `SET` columns differing only by ASCII case (PostgreSQL keeps distinct-case quoted identifiers). Unterminated literal/identifier/dollar-quote/block comment in rendered `where_query` -> `Error.Syntax { at }`.
- Runners `exec`, `returning_one<T>`, `returning_opt<T>`, `returning_all<T>` build for `Db.dialect()` and run via `Db.run`; auto-cache when static-shape (no dynamic `where_query`). `returning_*` default to `RETURNING <T.columns()>` if neither `returning` nor `returning_star` used; empty/invalid `T.columns()` -> `Error.Usage`.

### Partial Updates (`ToVal`, `PatchField`, `Patch`, `@derive(sql.Patch)`)

Accepts `std.FieldPatch<T>` (`.Unchanged`, `.Clear`, `.Set`; shared with `std.Json`) and `sql.FieldPatch<T>` (adds `.Default`) via one `PatchField` trait.

- `ToVal`: strictly pure single-cell encoder (`from {} fails { Error }`); covers `bool`, `i8`–`i64`, `u8`–`u64` (`u64 > std.i64.MAX` -> `Error.Usage`), `f32`, `f64`, `str`, `Vec<u8>`, `Val`, `Option<T>`.
- `Patch`: strictly pure `fn apply(patch: Self, mut up: Update) fails { Error }`. `.Unchanged` skips; `.Default` (`sql.FieldPatch<T>`) emits `"col" = DEFAULT` with no bind (build-time `Error.Usage` where `!dialect.caps().has_set_default`, e.g. SQLite); `.Set(v)` binds `ToVal.to_val(v)`. Nullable: `.Clear` and `.Set(.None)` on `FieldPatch<Option<T>>` emit `"col" = NULL`, no bind. Non-nullable: `.Clear` or any `.Set` encoding `Val.Null` -> `Error.Constraint`.
- `@derive(sql.Patch)`: non-linear named-field structs with `std.FieldPatch<T>` or `sql.FieldPatch<T>` fields, including single-level `Option<T>`; 0-field emits no-op. Attrs: `@sql.Patch(column: "...")`, `@sql.Patch(not_null: true | false)`. Default `not_null`: non-`Option<T>` = `true` (opt out with `not_null: false`); `Option<T>` = `false`. Refuse `not_null: true` on `Option<T>`, non-structs, linear/tuple structs, refined fields, non-`FieldPatch` fields, nested `Option<Option<T>>`, unknown/duplicate attr keys, empty/invalid `column` (`validate_ident`), duplicate resolved columns.
- `patch_one<T: Table + Row, P: Patch, I: ToVal>(id, patch)`, `patch_opt`, `Tx.patch_one`, `Tx.patch_opt`: derive table/PK from `T: Table`; validate `id`, identifiers, `patch`, `T.columns()` before `Db`; auto-cache static-shape (skip if custom `Patch` adds dynamic `where_query`). If any column changes: `UPDATE ... RETURNING <T.columns()>`; if all `.Unchanged`: `SELECT <T.columns()> FROM <table> WHERE ...` preserving custom extra `WHERE` predicates alongside `<pk> = <placeholder>` and skipping caching if dynamic. Empty `T.columns()` -> `Error.Usage`.

### Middleware & Retries

- Retries: `is_retryable(err)`, `tx_retry`, `tx_retry_write`, `tx_retry_with`.
- `ReadOnly`: rejects writes, direct `Db.run_savepoint`, and non-`ReadOnly` `begin`; admits `InTx` package-private `in_tx_savepoint`, not direct `Db.run_savepoint` or raw `Db.run` savepoint SQL; must sit outside `InTx` for `sql.savepoint()`—else use `tx_with(TxMode.ReadOnly, ...)`.
- `QueryBudget`/`QueryBudgetCtrl`: caps queries in scope; charges direct `Db.run_savepoint` 1 slot, leaves `in_tx_savepoint` uncharged; forwards all `TxMode`s, works either order with `InTx`.
- `SlowLog`: emits `Warn` to `std.Log`, target `"sql.slow"`, fields `op`, `sql`, `elapsed_ms`, `elapsed_ns` when elapsed >= `threshold_ms`; times direct `Db.run_savepoint`, forwards `in_tx_savepoint` without clock read.
- `Recorder`/`RecorderCtrl`/`RecordedCall`: in-memory `Db` test double.

### Forward-Only Migrations (`Migration`, `migrate`)

`Migration { version: i64, name: str, up: str }`; `migrate(migrations: [Migration]) -> u64 needs { Db } fails { Error }`; embedded forward-only, no `std.sys.Clock`.

- **Preflight (all before `schema_migrations` or any DDL/query/tx):** validate entire slice: strictly ascending `version > 0`, non-blank ASCII-whitespace/UTF-8-BOM `name`, non-empty `up`. Query `Db.dialect()`; reject MySQL with `Error.Usage` when `migrations` non-empty before lexical preflight (MySQL DDL implicitly commits). Lexical preflight: non-empty statements; terminated lexical spans (not full grammar); reject top-level transaction control `COMMIT`, `END`, `ROLLBACK`, `ABORT`, `BEGIN`, `START`, `SAVEPOINT`, `RELEASE`, `PREPARE TRANSACTION` with `Error.Usage`, skipping leading UTF-8 BOMs, whitespace, comments. Dialect rules: SQLite non-nested `/*...*/`, backticks, `[...]`; PostgreSQL/DuckDB nested `/*...*/`, `E'...'`, `$tag$...$tag$` (assuming `standard_conforming_strings = on`). Bare `\r` (not `\r\n`) in `--` comments rejected on all supported dialects.
- Creates `schema_migrations (version, name, checksum)` via `Db.run` (`INTEGER PRIMARY KEY` SQLite; `BIGINT PRIMARY KEY` PostgreSQL/DuckDB). Checksums are 64-char lowercase SHA-256 hex (`Migration.checksum`). Assumes one concurrent migrator (`schema_migrations` creation/read outside `tx_write`).
- Verifies checksums of all supplied already-applied versions (`Error.MigrationMismatch { version }` before anything applies); pending version below highest applied -> `Error.Usage`. Already-applied versions absent from input ignored.
- Splits each `up` on top-level `;` outside dialect spans (`'...'`, `"..."`, `` `...` ``, `--`, `/*...*/`, `[...]`, `$tag$...$tag$`; dialect rules as above). SQLite `CREATE [TEMP|TEMPORARY] TRIGGER ... BEGIN ...; END;` bodies keep internal semicolons intact (including nested `CASE ... END`). Runs each pending migration's statements + `schema_migrations` insert in one `tx_write` (`TxMode.Immediate`) transaction, atomically rolling back failures. Up-to-date rerun returns `0`.

### README limits moved here

- `Syntax { at }`: `Query.build` gives a byte offset into the full SQL; `Update.where_query` gives an offset into the rendered fragment; PostgreSQL `42601` gives `position - 1` from the 1-based character index in `ErrorResponse` `'P'` (`0` when absent, indistinguishable from index 0); `bsqlite` uses `0` when no position is available.
- `ReadOnly` checks `BatchKind` and operation type only. `BatchKind.Query` calls (`query_as`, `query_one`, `query_opt`, `scalar`, `scalar_opt`) carrying `INSERT ... RETURNING` are forwarded and executed. It rejects `exec_script` even for read-only scripts, direct `run_savepoint`, mixed batches, and every `begin` mode except `TxMode.ReadOnly` (so `sql.tx`, and `sql.savepoint` when `ReadOnly` sits inside `InTx`, fail with `Usage`).
- `migrate` returns `0` for an empty slice before calling `Db.dialect()`, so the MySQL refusal only applies when `migrations` is non-empty.
- `Batch.run` on SQLite runs operations sequentially with no wrapping transaction (`pkg/sql/sqlite/pool.blood` `run_batch_on`); earlier writes stay committed if a later one fails. On PostgreSQL the batch is one pipeline behind a single `Sync`, in an implicit transaction block that rolls back on failure.
- The helper-function rule for nested transactions also covers `sql.tx_with`, `sql.savepoint`, `sql.tx_retry_with`, and calls made directly inside any stacked stateful `Db` layer (`InTx`, `QueryBudget`, `SlowLog`).
- `tx_retry*` with `attempts == 0` fails with `Error.Usage` without calling `Db`.

---

## Source: `pkg/terminal/AGENTS.md`

# pkg/terminal — Terminal host (`host.blood`), Kitty/DEC input decoder, cell rasteriser, diff encoder.

## The first check
Branch in Git (`git checkout -b <topic>`, using a separate `--db` per worktree) and run the tests that reach the change:
```sh
blood test pkg/terminal/tty_tests.blood pkg/terminal/encode_tests.blood
```

## Landing and traps
- **One host:** `terminal.Host` owns entry, input, resize and teardown. Callers supply `terminal.HostSys`, `std.os.Libc` and `std.os.ExitCleanup`. `terminal.run_options()` reads the step clock switch through `std.sys.Env`.
- **Modes:** Pair each VT write with its inverse in `host_step` calls (`host_enter_modes` at entry, `Host.apply` after probes). POSIX publishes inverses before writing for signal/crash cleanup; Windows replays its undo stack on close.
- **Ratchet:** Edit files on disk and run `blood check pkg/terminal/` (zero new refusals). For signature or trait changes, inspect `blood show --callers SYM` and run the affected tests.
- **Drive in memory first:** prove input, focus, timer, and diff changes through `terminal.Screen.new` (`pkg/terminal/host_modes_tests.blood`, `pkg/terminal/inline_tests.blood`) before running a PTY.
- **Host close and C support:** close with `terminal.Host.close(move h)` to consume the linear `HostGuard`, POSIX raw entry, wake pipe, and SIGWINCH wait live in `std/rt/term_exit/host.blood`, and POSIX abnormal-exit snapshot and cleanup live in `std/rt/term_exit/` (zero C files). Windows uses `win_console.blood` (calling `kernel32`) plus `std/rt/term_exit/win_exit.blood` for abnormal-exit console and VT restoration (zero Windows C).
- **Keys, modes, parse:** match character keys via `ev.types('q')` (layout-aware for Dvorak), filter `kind != terminal.KEY_RELEASE` under Kitty keyboard protocol, call `h.show(mut u, f.bytes)` every turn even when `f.bytes == 0` so mode probes flush, and attach every `///` doc directly to `namespace` or a declaration.

## Pointers
- `pkg/terminal` does not depend on `pkg/ui` (shared cell-bit and token constants live in `pkg/ui/tokens`); tests inspect grids directly with `cell_text`, `cell_width`, and `cell_style`.

---

## Source: `pkg/ui/AGENTS.md`

# pkg/ui — the one frame engine (`ui` / `ui.engine`): layout, motion, accessibility, theming.

## The first check
Branch in Git (`git checkout -b <topic>`, using a separate `--db` per worktree) and run the tests that reach the change:
```sh
blood test pkg/ui/slab_tests.blood pkg/ui/slab_layout_tests.blood pkg/ui/slab_motion_tests.blood pkg/ui/a11y_tests.blood
```

## Landing and traps
- **Ratchet:** Edit files on disk and run `blood check pkg/ui/` (zero new refusals). An edit that leaves a new rejected definition is not finished.
- **Check callers:** after a signature or trait change, inspect `blood show --callers SYM` and run targeted tests.
- **Stage headless first:** prove a frame by stepping it into `ui.FakeShell` and replaying a `ui.Tape` (`pkg/ui/slab_tests.blood`), with no terminal or window; `warm_frames` enforces `@budget(max_heap_allocs: 0)` at runtime.
- **Motion, theme, text:** retarget mid-flight springs from current `(x, v)` (`ui.motion`), read colors from `ui.Theme`. Text on a spring is a run at its rest, `TextRun.shifted` by what is left: a run rect moved every frame steps a whole pixel at a time.

## Pointers
- `pkg/ui/slab/slab.blood`, `slab/layout.blood`, `slab/motion.blood`, `step.blood`, `a11y.blood`, `slab/fenwick.blood` — the 4-phase engine, its layout kernel, motion tracks, window step, accessibility tree, and the virtual list index.
- `pkg/ui/motion/motion.blood` + `pkg/ui/motion/spring.blood` — the canonical `Spring`/`Pose`/`Segment` model every other widget samples.
- `pkg/ui/gpu/abi.blood` + `pkg/ui/host/abi.blood` + `pkg/ui/window/shell.blood` + `pkg/ui/window/display.blood` — the `@repr(C, nopad)` GPU ABI structs, single `encode_gpu` encoder (`IconRun` via `View.icon`/`View.system_symbol`, custom `GlassRim`/`CornerShape`/`Gradient`/`QUAD_FROST` optics, full `FACE_*` typography including `FACE_LIGHT` & `FACE_TABULAR_MONO`), and in-process `Window.open` (`SurfaceMode.{Standard,FloatingPanel,OverlayHud,Headless}`, `screenshot`, external textures via `ImageId.external`).
- `pkg/ui/inspect/audit.blood` — pure-Blood post-encode layout auditor (`audit_frame_panes`).
- `pkg/ui/canvas.blood` — strokes and their `Drift`, which phase 3 (`paint_live`) moves to each frame's time.
- `pkg/ui/mac/` & `pkg/ui/win/` — after any change, run `blood test pkg/ui/mac_smoke_tests.blood` on macOS (clang `-fobjc-arc -Werror`, ARC refusal, then `smoke_mac.m` headless through real Metal) and `blood test pkg/ui/win_shell_tests.blood` on Windows (clang `-std=c23 -Wall -Wextra -Wshadow -Werror`, `smoke_win.c`, `smoke_shell_win.c`); `blood build ui.smoke.main -o ui-smoke` builds the cross-platform showcase (`ui.smoke.main` -> `ui.smoke.run()` in `pkg/ui/examples/smoke.blood`) against the active OS host through `package.blood`'s `ffi`. The derived `ui_types.h`/`ui_types.metal.inc` must equal what `gpu_abi_tests.blood` derives. C23 `#embed` joins the Metal types and shaders; their `.inc` suffix keeps both in the native object cache key.

## Reference notes

Retained UI toolkit layered over `abi`, `ui.authority`, `ui.doc`, `ui.handoff`, `ui.render_plan`, and `ui.tokens` (`caps: []`). Namespaces: `ui`, `ui.engine`, `ui.kit`, `ui.motion`, `ui.canvas`, and `ui.ios` (runnable examples live in the nested `ui.examples` package). Native builds link the target OS host from `mac/`, `linux/`, or `win/`.

### Key files

- `ui.blood`, `app.blood`, `step.blood`, `view.blood`, `slab/slab.blood`, `slab/layout.blood` — core geometry and identity, `Effect`/`Cmds`, frame phases, and retained slab layout
- `gpu/abi.blood`, `gpu/encode.blood`, `gpu/render_queue.blood`, `canvas.blood` — GPU ABI structs, frame encoder, resource ledger, and 2D vector canvas
- `motion/motion.blood`, `motion/spring.blood`, `motion/tokens.blood`, `slab/motion.blood`, `motion/style.blood`, `motion/size.blood` — closed-form springs, motion tokens, and commit-phase transitions
- `text/edit_core.blood`, `field/field.blood`, `text/metrics.blood`, `host/text.blood` — shared editing core, single-line `TextField`, and font/text metrics
- `a11y.blood`, `interaction.blood`, `layers.blood`, `theme_scope.blood`, `inspect/audit.blood`, `inspect/layout_lint.blood` — accessibility diffing, key routing, layering, theming, and layout auditing
- `host/abi.blood`, `window/core.blood`, `window/shell.blood`, `window/run.blood`, `ios/surface.blood` — `WindowHost` ABI, in-process `Window` shell, event-loop helpers, and UIKit host bridge
- `inspect/tape.blood`, `inspect/test.blood` — headless host (`FakeShell`, `OutlineText`, `Tape`) and deterministic text metrics
- `kit/` — reusable `ui.kit` widgets and widget tests
- `mac/`, `linux/`, `win/`, `ios/` — native shells, renderers, shaders, and accessibility bridges (paired with `ui_host_abi.h`, `ui_host_abi_gen.h`, `ui_clips.h`, `ui_ime.h`)
- `android/`, `app/`, `terminal/` — separate packages: Android surface driver (`ui.android`) with `AndroidApp.h` and C23 NDK host/Vulkan/JNI sources under `android/host/`, desktop pull-yield application runner (`ui.app`), and embeddable terminal pane widget library (`ui.terminal`)
- `examples/`: separate package (`ui.examples`, no default `entry`: `ui.smoke.main`, `ui.checklist.main`, `ui.motion_lab.main`) with `smoke.blood`, `checklist.blood`, `settings_profile.blood`, `motion_lab.blood`, and `motion_lab_views.blood`
- `*_tests.blood` — unit, integration, and platform-shell tests

### Conventions & caveats

- **`v.on_click(move msg)`** — attaches to the current target node in `View.scope` (the innermost open container before any children, the node/container just closed including memo replays, or the preceding leaf), makes it pointer- and keyboard-focusable, and replaces any prior message in place; it is a no-op with no node in scope, on a `Scroll` container, or on a text-field `Button`.
- **Multi-window `ui.app.Runner` & `Shell`** — `Runner.next<WinId, S, Msg>(mut r, mut state, shell, draw, update) -> bool needs { ui.WindowHost }` takes `shell: |S, mut ui.app.Shell<WinId, Msg>| -> ()`, `draw: |WinId, S, mut ui.View<Msg>| -> ()`, and `update: |mut S, move Msg, mut ui.Cmds<Msg>| -> ()` (`update` does not take `WinId` while `Runner.send` takes `id: WinId`; `ui.app.run` is unchanged). `ui.app.Shell` (`pkg/ui/app/sinks.blood`) declares windows and wakes via `window`, `window_with`, `on_close`, `on_change(|ui.WindowInfo| -> Msg)` (`w`, `h`, `scale`, `focused`), `on_quit`, `every`, `at`, `fd`, and `frame`, replacing the removed `Windows`/`Wakes`/`WakeId`/`Runner.new_wake`/`woke`/`close_requested` helpers.
- **`v.on_input(send)`** — `View.on_input<Msg>(mut v, send: |move ui.InputEvent| -> ui.Reply<Msg>)` (using `ui.Button`, `ui.InputKind`, and `ui.Reply` variants `.Send`/`.Take`/`.Pass`; `InputEvent.x`/`y` are local to `rect`, or `(0.0, 0.0)` for non-positional events) attaches to the node just closed (including memo replays), is ignored on empty containers/scopes and `Scroll`, and keeps the first handler when called twice on the same node. A `Down` returning `.Send`/`.Take` captures the pointer until the matching `Up` or `Cancel` and moves focus; non-left presses skip built-in click/drag controls and walk to the nearest `on_input` below (stopping at modal blockers); key precedence is `on_key` > `on_input` > `key` > toolkit built-in keys (`Hotkey` bypasses `on_input`). Bind the closure parameter as `move e` (since `InputEvent` owns `str` in `Text`/`Composing`), omit `needs` on the callback type, and end `match e.kind` with `_ => .Pass` for future variants; `View.canvas_static`/`canvas_static_styled` skip `paint` during probe draws. Scratch probe draws (`on_input`, `on_drag`, and single-line fields) skip closure-based container `body` callbacks outside the target's strict ancestor path (keeping the target container itself for `on_drag`) and after the probe is answered (memos included), so `View.node_count()` and `View.last_id()` report only nodes emitted in the current pass; `begin_probe_draw` skips pruning when the prior declaration is stale (pending rebuild without a staged backup, pending `.Open`/`.Viewport` rebuild, or `reads_hover`/`reads_viewport` mismatch), falls back to an unpruned probe when the target is absent, duplicated, or has an unnamed ancestor, and leaves explicit `open_*`/`end` as the unpruned escape hatch. If a pruned probe finishes unanswered (`!request_consumed && !probe_target_seen && reply is .None`), `InputDriver.after_draw` retries once unpruned (`retry_unpruned_probe`), rescuing conditional registrations such as `v.node_count()` checks or un-invalidated `scope -> col` transitions. `Spacer`/`Icon` `on_input` nodes expose `Role.Group`, `Effect.Focus` / `pending_focus` work on non-`Button` `on_input` nodes, focused offscreen `on_input` nodes retain keyboard/IME routing, and the native desktop shells deliver only left-button `EV_DOWN`/`EV_UP` (macOS forwards right clicks to AppKit and ignores other buttons; X11, Wayland and Win32 drop every button but left), so right and middle presses never reach `on_input`.
- **Padding & bounds** — `Insets.specified` defaults `true`, so `Insets.zero()` clears default padding while `Insets.unset()` leaves it to `Style.pad` or the control default; `Box.min_w`/`min_h` win over `max_w`/`max_h`, `Style.clip_children` clips both drawing and hits inset by `border_w`, and window minimums come from `SurfaceMode` or `Window.set_min_size`.
- **Styles & state colors** — `ui.Style` is reusable across frames, whereas a 4-byte `ui.StyleId` is frame-scoped and must not be cached across rebuilds; `Style.with_*` helpers are not `@inline` and return whole-`Style` copies, and fields without `with_*` helpers (such as `overlay`, `blocks_input`, `clip_children`, `frost`, `glass`, `glass_rim`, `gradient`, `radii`, `squircle`, and `shadow_*`) use literals or `ui.Style { ..., ..base }`, so hoist reused values and `StyleId`s out of loops. Explicit `bg` paints exact with no auto-tint, `bg: .None` leaves containers transparent and steps buttons through `ui.Theme` `bg`/`surface`/`border`, and pressed or visibly focused (pointer-suppressed focus is stripped first) `bg`/`border`/`color` overrides fall back to `hover_*` when `pressed_*` is `.None`.
- **Shortcuts** — `v.key(key, mods, msg)` matches `mods` exactly and runs before built-in editing, Tab traversal, and Enter/Space activation, but loses to a matching `v.on_key` on the focused node; topmost admitted overlay beats base bindings, the first admitted base binding in declaration order wins, and disabled or duplicate-id bindings never shadow another. Use `ui.engine.mac_mods` for host modifier bits (Linux and Windows map Ctrl to Cmd and Super/Win to Ctrl).
- **Virtual lists & viewport reads** — `ui.VList.from` takes `heights` in 1/64-point list units (`ui.engine.units(pt)`) and `view`/`over` in points, requiring `heights.len() == heads.len()`, `cap < std.u64.MAX`, and `front <= cap && heights.len() <= cap - front`; `scroll_to` also takes list units. `v.width()`, `v.height()`, and `v.list`/`v.open_list` mark the frame viewport-dependent (forcing resize rebuilds and disabling synchronous live relayout), while `v.vp()` reads dimensions without setting that flag.
- **Local paint & memoization** — `v.paint_rect` works only on an open `row`, `col`, or `stack` before its first child (returning `false` otherwise or on an invalid mark) and adds no layout, hit target, or accessibility node. In `v.begin_memo(key, stamp)`/`v.end_memo(move g)`, `stamp` must cover all inputs and action payloads, only leaf regions of nested memos are cached, and capture is skipped when fields, `v.canvas`, drifting canvases, or extras targeting an earlier or ancestor node are present (non-drifting `View.canvas_static` is captured; `v.editor_in` cancels enclosing memo recording even when absent).
- **Canvas limits & edge flags** — `ui.canvas.Ctx` caps strokes at `CTX_STROKES` (256) and triangles at `CTX_TRIS` (128; use `View.tris` for larger meshes). Both increment the private `Ctx.dropped` (copied to the public `Rec.dropped`; paint callbacks outside `pkg/ui` cannot read it) and are reported by `ui.lint_layout` as `LayoutRule.CanvasOverflow`. `ui.engine.TRI_SHARP_AB`/`TRI_SHARP_BC`/`TRI_SHARP_CA` request exact top-left shared-edge coverage on Metal and D3D12; Linux `wgpu` ignores them and does not antialias exposed triangle edges.
- **Commands** — `cmds.after(delay, msg)` clamps negative durations to zero; `cmds.focus(key)` works in the same update that reveals an enabled target (dispatch refreshes the draft declaration before running effects), or clears focus when passed `ui.Id.none()`.
- **Single-line `TextField`** — `set`, `paste`, and `commit` normalize through `ui.field_single_line` (tabs and line breaks — CR, LF, CRLF as one, U+0085, U+2028, U+2029 — become spaces; other C0, DEL, and C1 controls are dropped). `set` moves the caret to the end and clears undo/redo; a changing `paste` adds a separate undo step and clears redo (pre-edit values exceeding `ui.FIELD_HISTORY_BYTES` clear the entire undo stack instead of being retained), and an empty normalized paste returns `.Handled` without changing selection.
- **Two-layer rendering & frost** — frames render in two layers (base and `Style.overlay: true`), each assigning ascending 8-bit draw bands (`0..=ui.engine.MAX_DRAW_BAND`, 255) and advancing the band when a later lower-rank primitive overlaps an earlier higher-rank primitive's clipped bounds, so `quad -> tri -> image -> stroke -> icon -> glyph` holds within each band (or once band 255 saturates). On macOS, `ui.engine.QUAD_FROST` blurs the base layer once between the base pass and the overlay render pass, paints the `PIPE_FROST` backdrops before the overlay bands in that same pass, applies only to overlay quads, caps at `MAX_FROSTED` (8) per frame, skips `kind == 1`, opaque `kind == 0` (`fill[3] >= 0.996`), frost alpha not `> 0.004`, and sub-1 pt extents, and uses per-corner `radii`.
- **Host events & wheel input** — `Window.post_event` takes raw `i32` `a`/`b` arguments carrying `ui.engine.EV_MOVE`/`EV_DOWN`/`EV_UP` coordinates, `EV_RESIZE` sizes, and `EV_SCROLL` deltas in sixteenths of a point, and native hosts coalesce adjacent queued `EV_MOVE` events with matching `mods`. `ui.engine.HostEvent.input` negates `EV_SCROLL` deltas into `ui.Input.Wheel` (`dx`, `dy`, `phase`, `momentum_phase`, `precise`), while the default wheel handler consumes only `x`, `y`, and `dy`; `Input.Wheel` omits modifiers, so decode `ui.engine.HostEvent.mods` with `ui.engine.mac_mods` (on macOS `EV_SCROLL` also packs wheel-phase and `precise` bits into the upper bits).
- **Text overflow, wrapping & measurement** — `lint_layout_frame` passes empty `run_advances` and skips `AuditKind.TextOverflow`; call `ui.audit_frame_panes` with one advance in points per `fb.runs` entry (and `check_all_text_runs: true` to cover left-aligned single-line runs). Text runs taller than `size_pt * 2.2` take the wrapped multiline path unless `Style.text_trim: .Cap` is set on a non-field label. `v.measure_text`/`v.measure_bytes` cache strings up to 4096 bytes and may trigger up to 3 resolve-and-redraw retries (4 passes total), so avoid making stateful-control existence depend on an uncached measurement; snap manual fit offsets with `ui.snap_utf8_cluster`.
- **Layout helpers** — `v.hstack` adds `align: .Center` and `v.zstack` sets `h: .Fill` on top of the plain `ui.Box` defaults (`w: .Fill, h: .Hug, align: .Start`). `v.col_rev`/`v.row_rev` open the container inside `begin_memo`, so the container's own `Box` and style are also replayed until `rev` changes. `v.list` ignores `Box.gap`. `v.spring(...)` and `v.editor` (even an absent one) also cancel enclosing memo recording.
- **Small API traps** — `v.toggle` takes `fn(bool) -> Msg`; capturing closures need `v.toggle_on`. `v.spring_size()`, `v.on_click`, `v.on_drag`, `v.on_key`, `v.shared`, `v.decorative`, and `v.describe*` attach to the most recently closed node/container (or the innermost open container before its first child) in the current `View.scope`. Only `transition: .Curve(_)` or `animate: true` opts a style into animation; `.Inherit` is the default and `.Snap` cancels tracks and exit ghosts. `ui.app`'s `on` takes `mut ui.Cmds<Msg>` and returns `()`, unlike `ui.run`'s `move`/return form. `Style.overlay: true` defaults `blocks_input: true`. `Style.glass` is macOS-only (`UI_CAP_GLASS` unset on Linux and Windows).
- **Linux host gaps** — the Linux libraries are `optional=` in `package.blood` and gated by `__has_include`, so a build without Wayland/XCB/xkbcommon headers succeeds and `ui.run` returns `2` when the window fails to open. AT-SPI is compiled off (`UI_LINUX_A11Y_ENABLED 0`), Wayland has no `text-input-unstable-v3` IME, and horizontal scroll is dropped on both Wayland and X11.
- **`ui.kit` signatures** — every widget takes `(mut v, key, ...)`, but argument order varies: `switch`, `switch_compact`, `checkbox` and `radio_row` take the message before the theme; `button`, `icon_button`, `select`, `menu`, `tabs`, `slider` and most interactive widgets take the theme first; display widgets take no message; `avatar_*`, `spinner` and `rolling_number` take no `ui.tokens.Theme`.

### Check & test

The README examples were checked in a staged workspace with a separate `demo` package. `allow_callbacks` is refused on a `.Path` dependency, so drop it there; it is only accepted on `.Blood` or `.Git` dependencies with `allow_ffi: true`.

```sh
blood check pkg/ui/
blood test pkg/ui/
```

---

## Source: `pkg/ui/linux/AGENTS.md`

# pkg/ui/linux — the Linux host behind `ui.Window` (`pkg/ui/window/shell.blood`).

Wayland (xdg-shell and optional layer-shell, X11 fallback) or headless shell, a wgpu-native v29 Vulkan renderer (`shaders.wgsl.inc`, the port of
`../mac/shaders.metal.inc`), and HarfBuzz + FreeType + Fontconfig text. It reads `../mac/ui_types.h` (derived from
`../gpu/abi.blood`) and speaks the Mac host's `HostEvent` codes: Ctrl arrives as Cmd (bit 0), Super as the Mac's Ctrl (bit 3).

## The first check
`blood test pkg/ui/linux_shell_tests.blood` (plain and `BLOOD_RT_SCRUB=1`): clang-23 `-std=c23 -Wall -Wextra -Wshadow -Werror`
on the translation units in `linux_c()` (`shell_linux.c` includes the Wayland and X11 backends), then `smoke_linux.c` headless through real Vulkan into a checked PNG. On Linux these need
`libwayland-dev libfreetype-dev libharfbuzz-dev libfontconfig-dev libxkbcommon-dev libxcb1-dev` (plus optional `libxcb-randr0-dev`), wgpu-native v29 in
`/usr/local/{include/webgpu,lib}`; the compile check skips without the pkg-config flags or `webgpu.h`, and the render check skips without the flags or `libwgpu_native.so`. The smoke also needs a Vulkan driver (`mesa-vulkan-drivers` gives lavapipe).

## Wayland panels and HUDs

`Window.open` uses `zwlr_layer_shell_v1` when advertised: `FloatingPanel` defaults to Top with on-demand focus and `OverlayHud` to Overlay without focus. `PanelFocus.NoKey` and HUDs always disable keyboard input. On protocol versions before v4, on-demand becomes None; exclusive focus requires an explicit request. Standard windows keep xdg-shell. Without layer-shell (e.g. GNOME), panels and HUDs also use xdg-shell: the compositor controls placement and stacking, and layer options have no effect. The existing X11 fallback still applies if Wayland opening fails.

To pin a 32-point bar across the top of the first output, in a scope providing `ui.WindowHost` and `ui.WaylandHost`:

```blood
let bar = ui.Window.open_layer(640.0, 32.0, "Status", .Dark, .FloatingPanel {}, ui.WaylandOptions {
    top: .Some(0), left: .Some(0), right: .Some(0)
    exclusive_zone: 32, keyboard: .None, output: .Some(0)
})
let pinned = bar.uses_layer_shell()
```

Each specified edge anchors with that margin. Opposite anchors let the compositor size that axis; other axes use the window size. Omit `output` for compositor choice. `uses_layer_shell()` checks the live window's role, including after adoption.

Run `blood test pkg/ui/window/wayland_tests.blood` with `DISPLAY` unset and `WAYLAND_DISPLAY` pointing to an isolated compositor. Set `BLOOD_UI_TEST_WAYLAND_ROLE=layer` for Sway or `=xdg` for Weston to exercise real windows. The live test skips by default.

`protocols/` contains unmodified `wayland-scanner` 1.23.1 output from [wlr-protocols](https://github.com/swaywm/wlr-protocols/blob/b010a03648b88d143236de193bddbfea0c08bc84/unstable/wlr-layer-shell-unstable-v1.xml). Regenerate with `client-header` and `private-code` as for xdg-shell. `wayland_linux.c` includes both files inside the optional desktop-header guard so the standalone Linux smoke build and the package link the same protocol.

## Traps
- `shaders_wgsl.h` embeds `shaders.wgsl.inc` directly with C23 `#embed`. Keep the `.inc` suffix: the native object cache tracks it as a header dependency.
- `third_party/` is `wayland-scanner` output (1.22 for xdg-shell and xdg-decoration-unstable-v1, 1.23.1 for cursor-shape-v1); regenerate, never hand-edit. The optional text-input-v3 bindings are absent. AT-SPI stays off by default (`UI_LINUX_A11Y_ENABLED = 0`).
- WGSL storage carries no f16: each `f16x4` is `vec2<u32>` read by `unpack2x16float`; `meta` is `info` (reserved word).
- App-specific desktop host pieces (icons, SVG, dictionary, media, notifications, tabs, file watching, daemon socket) stay in each app's own host layer.

---

## Source: `CODE_OF_CONDUCT.md`

don't suck

---

## Source: `.github/SECURITY.md`

# Security Policy

> [!WARNING]
> **Blood is early pre-alpha. Its cryptography and TLS are unaudited. Do not use them in production.**

## Report a vulnerability

Report it privately through [GitHub Security Advisories](https://github.com/anomalyco/blood/security/advisories/new). Please don't open a public issue. Include:

- The component and its version (`blood --version` or `<tool> --version`) or commit.
- Your operating system and architecture.
- The smallest example that shows the problem, and what an attacker could do with it.

We'll acknowledge your report, work on a fix with you and agree when to make it public. Only the latest release and `dev` get fixes.

## What's in scope

Anything in this repository, including:

- **Compiler:** compiled code that breaks memory safety, missed ownership or `needs` errors, ways around `caps` or `ffi` checks, and crashes on untrusted source code.
- **Standard library and packages:** memory-safety bugs, and mistakes in cryptography, TLS, certificate validation, native bindings or the parsing of untrusted input.
- **Command-line tools:** the tools in `apps/`, their downloads and installers, and their Homebrew and AUR packages.
- **Build and release tooling:** anything that lets untrusted code reach release credentials or change a published file.

## What Blood does and doesn't protect

- **Memory safety:** unsafe memory operations need `std.Unsafe`. Only `std`, the compiler and local packages that declare `ffi` can use it. Packages you download can't, even with `allow_ffi`, so their Blood code can't create or dereference arbitrary raw pointers. Safety also depends on the compiler, the runtime, `std`, LLVM and any native code you link.
- **Known gaps:** the ownership checker is early pre-alpha and still accepts some unsafe programs. If safe code crashes or corrupts memory, please report it privately.
- **Native code is trusted:** dependencies get no host access and no native code by default. `allow_ffi: true` lets a package run native code with all of your program's privileges. It is not a sandbox. Running native code or registering callbacks without permission is a vulnerability.
- **Build cache:** don't use a `.blood/` folder that came with a repository you don't trust; delete it and let Blood rebuild it. Projects made with `blood new` keep `.blood/` out of Git.
- **Contracts:** `requires` and `ensures` are checked while the program runs. They are not proofs.
- **Hash maps:** use `std.SecureMap` for untrusted keys. `std.Map` has a predictable hash.
- **Windows** support is experimental throughout `0.x`.
- **Command log:** `~/.blood/calls.jsonl` is off unless you set `BLOOD_CALLS`, and Blood never sends it anywhere. When on, it records Blood's arguments, paths, timings, test failures, hostname and agent session ID.

## Cryptography and TLS

These are early pre-alpha, and nobody independent has audited them: `std.crypto`, BLAKE3 in `std.hash`, `pkg/bls`, `pkg/jwt`, `pkg/kzg`, `pkg/merkle`, `pkg/secp256k1`, `pkg/tls`, `pkg/tls/io` and `pkg/http/tls`. Their APIs will change.

For a production server, handle TLS in front of Blood with Caddy, nginx, HAProxy or Cloudflare, or link an audited native library. `blood update` downloads with `curl` or `gh`, not `pkg/tls`.

CI runs constant-time checks and known test vectors. That is not an audit, and there are gaps:

- `arm64` has no dynamic constant-time test, and hardware-accelerated code may not get one either.
- `--dev` builds have no constant-time tests. Never use real secrets in one.
- Argon2 is outside these checks.

See the full list of [checks and gaps](../pkg/tls/README.md#ci-verification-coverage), the [`std.crypto` limits](../std/crypto/README.md) and the [guide for auditors](../pkg/tls/tls-audit-onboarding.md).

---

## Source: `.github/PULL_REQUEST_TEMPLATE.md`

<!-- We're not taking outside pull requests; please open an issue instead. -->

## What and why

<!-- What changed, and the problem it solves. -->

Closes #

## Verification

<!-- Exact commands you ran and their result, e.g. `blood check apps/bgrep/` and `blood test apps/bgrep/`. -->

```sh

```

## Checklist

- [ ] Focused regression test added (for bug fixes).
- [ ] `blood check`, focused `blood test` and `blood lint` pass on the code I touched.
- [ ] No local paths, machine names, secrets or generated files (stores, build outputs, logs) in the diff.
- [ ] AI assistance, if any, is disclosed here, and I have read and verified every line.

---

## Source: `.github/CODEOWNERS`

# Release workflows and their locked scripts (.github/release/) can publish to
# Anomaly Releases, the AUR and anomalyco/homebrew-tap; changing them needs Dax or Kit.
/.github/ @thdxr @kitlangton

---

## Source: `.github/ISSUE_TEMPLATE/bug_report.md`

---
name: CLI Bug / Compatibility Report
about: Report a bug, crash, or compatibility difference in any command-line tool in apps/
title: "[tool] "
labels: bug
---

**Tool & version**
Output of `<tool> --version`:

**Platform**
OS / architecture (e.g. macOS arm64, Linux x86_64):

**Minimal reproduction**
```sh
# command + small input
```

**Expected vs actual**
- Expected:
- Actual:

---

## Source: `.github/ISSUE_TEMPLATE/compiler_bug.md`

---
name: Compiler / Language Bug
about: Report a miscompile, crash, wrong diagnostic, or std/pkg bug in the Blood compiler
title: "[compiler] "
labels: bug, compiler
---

<!-- Security issue? Do not file it here. See .github/SECURITY.md. -->

**Version**
Output of `blood --version` (or the commit you built):

**Platform**
OS / architecture (e.g. macOS 15 arm64, Linux x86_64), and `clang --version` if codegen is involved:

**Minimal reproduction**
The smallest program that shows the bug. Start from `blood new repro` if that helps.

```blood
namespace repro;

pub fn main() -> u8 {
    0
}
```

**Command**
```sh
blood check   # or: blood test, blood build repro.main -o repro && ./repro
```

**Expected vs actual**
- Expected:
- Actual (full output, including the diagnostic code if there is one):

**Kind**
<!-- Delete what does not apply. -->
- Miscompile / wrong runtime result
- Compiler crash or hang
- Accepted code that should be rejected (ownership, types, capabilities)
- Rejected code that should be accepted, or a misleading diagnostic
- `std/` or `pkg/` bug

---

## Source: `.github/ISSUE_TEMPLATE/feature_request.md`

---
name: Feature Request
about: Propose a new feature, syntax change, package or tool behavior
title: ""
labels: enhancement
---

<!-- Security issue? Do not file it here. See .github/SECURITY.md. -->

**Problem**
What are you trying to do, and what gets in the way today?

**Proposed behavior**
What should happen instead? A short code sample or command helps.

**Alternatives**
Other approaches or workarounds you considered:

---

## Source: `.github/ISSUE_TEMPLATE/config.yml`

blank_issues_enabled: true
contact_links:
  - name: Report a security vulnerability
    url: https://github.com/anomalyco/blood/security/advisories/new
    about: Report vulnerabilities privately through GitHub Security Advisories. Do not open a public issue.
