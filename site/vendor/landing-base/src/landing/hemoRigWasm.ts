/**
 * Lazy zero-copy bridge to `/wasm/bloody_hemo_rig.wasm` (compiled from `site/wasm/hemo_rig.bd`
 * with `bloody 0.0.2` to `wasm32-unknown-unknown`, zero host imports, zero `unsafe`, zero per-frame
 * heap allocations).
 *
 * Bloody `wasm32` owns 100% of Hemo-chan's springs, 3D spherical face parallax, 8 fps cel boil,
 * hover perk-up, expressive idle cycle, combo somersault + golden starry eyes, 4-viseme spectral
 * lip-sync followers, 64-particle physics, and emits a flat `Float32Array` Canvas2D draw-command
 * stream (`cmdsF32`) directly in WASM linear memory on every `step(...)` call.
 */

export const HEMO_CMD_SAVE = 1
export const HEMO_CMD_RESTORE = 2
export const HEMO_CMD_TRANSLATE = 3
export const HEMO_CMD_ROTATE = 4
export const HEMO_CMD_SCALE = 5
export const HEMO_CMD_TRANSFORM = 6
export const HEMO_CMD_ALPHA = 7
export const HEMO_CMD_BEGIN = 8
export const HEMO_CMD_MOVE = 9
export const HEMO_CMD_LINE = 10
export const HEMO_CMD_QUAD = 11
export const HEMO_CMD_BEZIER = 12
export const HEMO_CMD_ELLIPSE = 13
export const HEMO_CMD_ARC = 14
export const HEMO_CMD_CLOSE = 15
export const HEMO_CMD_CLIP = 16
export const HEMO_CMD_FILL_RGBA = 17
export const HEMO_CMD_FILL_RADIAL_GRAD = 18
export const HEMO_CMD_FILL_LINEAR_GRAD = 19
export const HEMO_CMD_FILL_RECT_LINEAR_GRAD = 20
export const HEMO_CMD_SET_STROKE_RGBA = 21
export const HEMO_CMD_STROKE = 22
export const HEMO_CMD_STROKE_RGBA = 23

export interface HemoRigRawExports {
  memory: WebAssembly.Memory
  __wasm_call_ctors?: () => void
  bloody_alloc: (size: number, align: number) => number
  bloody_free: (ptr: number, size: number) => void
  bloody_hemo_init: (seed: number) => number
  bloody_hemo_tap: (nowSec: number) => number
  bloody_hemo_speak: (amp: number, bright: number, active: number) => void
  bloody_hemo_set_idol: (active: number, beatPhase: number, energy: number) => void
  bloody_hemo_step: (
    dt: number,
    ptrDx: number,
    ptrDy: number,
    hovering: number,
    proximity: number,
    reducedMotion: number,
  ) => number
  bloody_hemo_cmd_ptr: () => number
  bloody_hemo_cmd_cap: () => number
}

export interface HemoRigWasm {
  readonly wasm: HemoRigRawExports
  readonly wasmBytes: number
  readonly loadMs: number
  readonly cmdPtr: number
  readonly cmdCap: number
  /** Zero-copy flat Canvas2D command buffer view in WASM linear memory. */
  readonly cmdsF32: Float32Array
  init(seed: number): number
  tap(nowSec: number): number
  speak(amp: number, bright: number, active: boolean | number): void
  setIdol(active: boolean | number, beatPhase: number, energy: number): void
  step(
    dt: number,
    ptrDx: number,
    ptrDy: number,
    hovering: boolean | number,
    proximity: number,
    reducedMotion: boolean | number,
  ): number
}

function wrapHemoRigExports(
  wasm: HemoRigRawExports,
  wasmBytes: number,
  loadMs: number,
  seed: number,
): HemoRigWasm {
  if (typeof wasm.__wasm_call_ctors === "function") wasm.__wasm_call_ctors()

  wasm.bloody_hemo_init(seed >>> 0)
  const cmdPtr = wasm.bloody_hemo_cmd_ptr() >>> 0
  const cmdCap = wasm.bloody_hemo_cmd_cap() | 0
  const reserve = wasm.bloody_alloc(1 << 16, 16)
  if (reserve) wasm.bloody_free(reserve, 1 << 16)

  let cmdsView = new Float32Array(wasm.memory.buffer, cmdPtr, cmdCap)

  return {
    wasm,
    wasmBytes,
    loadMs,
    cmdPtr,
    cmdCap,
    get cmdsF32(): Float32Array {
      if (cmdsView.buffer !== wasm.memory.buffer) {
        cmdsView = new Float32Array(wasm.memory.buffer, cmdPtr, cmdCap)
      }
      return cmdsView
    },
    init(nextSeed: number): number {
      return wasm.bloody_hemo_init(nextSeed >>> 0) | 0
    },
    tap(nowSec: number): number {
      return wasm.bloody_hemo_tap(nowSec) | 0
    },
    speak(amp: number, bright: number, active: boolean | number): void {
      wasm.bloody_hemo_speak(amp, bright, active ? 1 : 0)
    },
    setIdol(active: boolean | number, beatPhase: number, energy: number): void {
      wasm.bloody_hemo_set_idol(active ? 1 : 0, beatPhase, energy)
    },
    step(
      dt: number,
      ptrDx: number,
      ptrDy: number,
      hovering: boolean | number,
      proximity: number,
      reducedMotion: boolean | number,
    ): number {
      return (
        wasm.bloody_hemo_step(
          dt,
          ptrDx,
          ptrDy,
          hovering ? 1 : 0,
          proximity,
          reducedMotion ? 1 : 0,
        ) | 0
      )
    },
  }
}

function defaultSeed(): number {
  return ((Math.random() * 0xffff_fffe) >>> 0) + 1
}

export function instantiateHemoRigFromBytes(
  bytes: BufferSource,
  seed = defaultSeed(),
  loadMs = 0,
): HemoRigWasm {
  const mod = new WebAssembly.Module(bytes)
  const inst = new WebAssembly.Instance(mod, {})
  return wrapHemoRigExports(inst.exports as unknown as HemoRigRawExports, bytes.byteLength, loadMs, seed)
}

interface CompiledHemoModule {
  mod: WebAssembly.Module
  bytes: number
  loadMs: number
}

let modulePromise: Promise<CompiledHemoModule> | null = null
let resolvedModule: CompiledHemoModule | null = null

/** Synchronous fresh instance once `/wasm/bloody_hemo_rig.wasm` has been fetched once. */
export function peekHemoRigWasm(seed = defaultSeed()): HemoRigWasm | null {
  if (!resolvedModule) return null
  const inst = new WebAssembly.Instance(resolvedModule.mod, {})
  return wrapHemoRigExports(
    inst.exports as unknown as HemoRigRawExports,
    resolvedModule.bytes,
    resolvedModule.loadMs,
    seed,
  )
}

/** Lazily fetches & compiles `/wasm/bloody_hemo_rig.wasm` once, returning a fresh initialized rig instance. */
export async function loadHemoRigWasm(
  seed = defaultSeed(),
  url = "/wasm/bloody_hemo_rig.wasm",
): Promise<HemoRigWasm> {
  if (!modulePromise) {
    modulePromise = (async () => {
      const t0 = performance.now()
      const res = await fetch(url)
      if (!res.ok) throw new Error(`HTTP ${res.status} loading ${url}`)
      const buf = await res.arrayBuffer()
      const mod = await WebAssembly.compile(buf)
      const compiled: CompiledHemoModule = {
        mod,
        bytes: buf.byteLength,
        loadMs: performance.now() - t0,
      }
      resolvedModule = compiled
      return compiled
    })()
    modulePromise.catch(() => {
      modulePromise = null
    })
  }
  const compiled = await modulePromise
  const inst = new WebAssembly.Instance(compiled.mod, {})
  return wrapHemoRigExports(
    inst.exports as unknown as HemoRigRawExports,
    compiled.bytes,
    compiled.loadMs,
    seed,
  )
}