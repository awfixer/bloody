# motion

Pure-Bloody, zero-FFI motion primitives reusable across UI, terminal apps, games
and WASM. `caps: []`, no dependencies and no `unsafe`; every file is namespace `motion`.

| File | Holds |
|---|---|
| `motion.bd` | `Spring`, `Token`, `TAU`, `omega`, `zeta`, `flat`, and the sprung `Value` (`rest`, `retarget`, `moving`, `advance`) |
| `spring.bd` | Closed-form `Pose`, `Form`, `Segment`, `segment`, `pose`, `sample`, `retarget_at`, `settle_within`, `settle_after`, `settling`, `MAX_SETTLE` |
| `motion_tokens.bd` | Designer spring tokens (`INSTANT` through `CAMERA`), generated from the motion-preset source |
| `ease.bd` | Analytic `Ease` curves, presets (`snap`, `whip`, `glide`, `crisp`, `exit`), `ease_eval`, `ease_at`, and eased windows |
| `flow.bd` | Measured `Reach` paths (`Knot`, `Mark`) and `Pulse` timing, with `FlowError` |

```blood
let s = motion.POP.enter
let v = motion.rest(0.0)
motion.retarget(mut v, 100.0)
let moving = motion.advance(mut v, s, 1.0 / 60.0, 0.5)
let u = motion.snap_window(t_ns, start_ns, dur_ns)
```

`motion.bd`, `spring.bd` and `motion_tokens.bd` keep `pkg/ui/motion`'s exact types,
fields and token values so `ui` can re-export them without changing callers. `spring.bd` is the
closed form for every damping regime; a `Pose` is a pure function of elapsed seconds, and a
retarget starts a new segment from the exact current position and velocity. `ease.bd` mirrors
the standalone `ease.bd` kernel with a local `clamp01` and `ramp` so it has no dependency on
`ui` or the rest of `motion`. `flow.bd` mirrors the standalone `flow.bd` kernel with a local
one-variant `FlowError.Timeline`. Tests live in `motion_tests.bd`.
