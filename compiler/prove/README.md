# Bloody's BIR verifier and prover

> Status: normative — invariants and rationale only; inspect live definitions with `bdc map compiler/prove --sig --deps` and `bdc show`.

`compiler/prove` is a certificate-checking verifier, not a proof assistant. Entry points in
`compiler/prove/verify_bir.bd` (with helpers under `compiler/prove/bir/`) share one `BirCfg` across structural/SSA/type checks, numeric
abstract interpretation (`compiler/prove/kernel.bd`, `compiler/prove/domain.bd`),
and ownership checks (`compiler/prove/verify_bir_own.bd`), discharging provable bounds, overflow,
negation, division, and shift guards. Planning (`compiler/link/plan_unit.bd`) runs
`infer_and_verify_unit` (`Mode.Infer`); direct emission (`compiler/emit/direct/bucket.bd`) requires
a `VerifiedUnit` token minted solely by `verify_direct_unit` after checking the body and attached
leaves in `Mode.Check`; non-emitting callers (`compiler/link/link.bd`) scan `types`, `structs`, and
`enums` (checking `def`/enum-group indices against `refs.len()`, without inspecting `refs` rows) once
via `VerifiedModule.new` (immutably borrowing `BirModule` beside its private `OwnMemo`).
`compiler/prove/witness.bd` adds an opt-in, pure-Bloody, zero-search replay checker.

## Invariants and trust boundaries

- **Fail-closed gate.** Module tables validate before bodies, and structural checks precede domain and
  ownership checks (e.g. `BirOp.LendPlace` requires a matching `BirTypeNode.View` destination, rejecting
  `Mut` with `VerifyRule.LoadType`). Unproved `Proved`/`IndexMax`/`NoWrap`/`NonZero`/`InRange` claims
  fail `ProofInvalid` in `Mode.Check`, and on feasible subtrees in `Mode.Infer` when already claimed
  (`Mode.Infer` skips infeasible subtrees that `Mode.Check` still walks to reject forged claims).
  `compiler/emit/dev/projection.bd` skips `verify_direct_unit` only for `.ClosureChecked` units with
  no leaves or services, still calling `verify_module_types`.
- **Zero-search witness replay.** The trusted core in `compiler/prove/witness.bd`
  (`replay_diff_witness_scoped`, `replay_diff_witness`, `replay_neg_cycle_i64`) performs no search,
  recursion, allocation, or calls into `compiler/prove/kernel.bd` or
  `compiler/prove/kernel/sssp.bd`. Under `DiffScratch.shadow_verify` (off by default), every newly
  reconstructed path or cycle passes that core, while cached certificates skip replay; fallback
  searches clamp to `min(check_n, solve_n)` (same vertex domain). Empty path witnesses pass iff
  `active_len <= edges.len() && src == dst && 0 <= bound` (bypassing `node_limit`, as `v - v = 0`),
  and empty negative-cycle witnesses always fail.
- **`CAP_LIMIT` ceiling (`< 2^48`).** `CAP_LIMIT` (`compiler/codegen/layout.bd`, matching
  `std.rt.BUF_CAP_LIMIT` in `std/rt/buf.bd`) is the `1 << 48` capacity-word niche start for 64-bit
  `buf<T>` (`str` uses `STR_NICHE_FIRST`; `PtrWidth.B32` disables capacity niches), and `vb_len_of`
  mints `str`, `[T]`, and `buf<T>` lengths as `[0, CAP_LIMIT - 1]`. Raw-part constructors and foreign
  slice ingress enforce this across LLVM 64-bit, Wasm 32-bit (`PtrWidth.B32`, adding tighter 32-bit
  pointer, non-ZST byte-span, and non-SSO `str` bounds), native dev, comptime wire, and the BIR VM
  (`compiler/eval/value.bd` caps `RtBufFromParts`; `compiler/eval/interp.bd` rejects raw
  slice/string builders). Writable `Bytes`/`Vec` pointers passed to `extern` C callees are trusted to
  keep `len <= cap < CAP_LIMIT` (or `cap == 0` with `len < CAP_LIMIT` for non-empty static buffers);
  production `CCall` epilogues do not recheck buffer capacities.
- **No `assume` or bypass flags.** BIR has no `assume` op and no `--unproved`/`--no-prove` flag;
  unproved `Mode.Infer` guards stay `Bounds.Checked` (`compiler/bir/types.bd`) or checked ops.
- **No SMT in the prover or its CI.** `compiler/prove` stays pure Bloody, deterministic, and fast.
  External SMT solvers (Z3, Bitwuzla) belong strictly offline as a differential soundness oracle for
  transfer functions; revisit only if a measured corpus gap resists deterministic domains in budget.
- **Wrapping ops and `uspan_cmp_bound`.** `Mode.Infer` upgrades `IntAddWrap`, `IntSubWrap`,
  `IntMulWrap`, and `IntNegWrap` to `NoWrap` only when proved safe. `ShlWrap` and `ShrWrap` remain
  wrapping ops even when proved in `0..bits`; only their abstract transfer uses `ShlInRange` /
  `ShrInRange` semantics (masking by `bits - 1` agrees only there). Unproved binary wrapping ops stay
  wrapping and yield a fresh register. `uspan_cmp_bound` returns `None` when empty,
  when `other` is inverted, or on `CmpOp.Ne`: `compiler/check/cfg_passes.bd` skips `Ne` and maps
  `None` to `range_empty_span()`, while `compiler/check/sig/law.bd` yields `SigLawClause.Unread`.

## Code the prover can follow

- Pass `(bytes, at, end)` with `at <= end` and `end <= bytes.len()`, not a remaining length that needs
  `rem <= len - at`. If the base isn't zero, slice once at the start.
- Write `at <= len` before any `len - at`. The clauses of a `requires` run in order and `&&` stops early,
  so the subtraction can't underflow.
- Bound a loop by what's left: `while len - at >= K`, with `at <= len` already known. Or check the
  precondition and return before branches join.
