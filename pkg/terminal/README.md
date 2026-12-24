# terminal

Terminal cell model, diff frame encoder, streaming input decoder, and synchronous host layer (`namespace terminal`; depends on `ansi` and `ui.tokens`). On macOS and Linux, host wait/wake/winsize live in `std/rt/term_exit/host.bd` and abnormal-exit cleanup lives in `std/rt/term_exit/` (zero POSIX C); on Windows, `win_console.bd` calls `kernel32` directly and pairs with `std/rt/term_exit/win_exit.bd` for abnormal-exit cleanup (zero Windows C).

## Key files

- `cell.bd`, `grid.bd`, `draw.bd`, `subcell.bd` — packed two-lane 16-byte cell grid, scissor-clipped drawing, and sub-cell glyphs
- `encode.bd`, `scroll.bd`, `screen.bd` — damaged-row diff encoder, scroll-band detection, and persistent `Screen`
- `color_caps.bd`, `sanitize.bd` — capability probing/fallback, root ground and palette policy, and escape-sequence sanitizer
- `input.bd`, `input/` (`escape.bd`, `replies.bd`, `stream.bd`) — streaming input decoder for Kitty keyboard, CSI/SS3, mouse, bracketed paste, and replies
- `host.bd`, `wake.bd`, `win_console.bd` — synchronous `Host` wait/present edge, cross-thread wake pipe, and Win32 Console backend
- [`AGENTS.md`](AGENTS.md) — package working notes and host-mode invariants
- `*_tests.bd` — unit and conformance tests

## Check & test

```sh
bdc check pkg/terminal/
bdc test pkg/terminal/
```
