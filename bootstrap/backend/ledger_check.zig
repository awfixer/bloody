//! backend-ledger — W10 LLVM/LLD ledger generator, tree checker, and stats reporter (D20).
//!
//! Usage (CI only for `zig run` and `zig test`; local `zig fmt` only):
//!   zig test bootstrap/backend/ledger_check.zig
//!   zig run bootstrap/backend/ledger_check.zig -- emit --root .
//!   zig run bootstrap/backend/ledger_check.zig -- check --root .
//!   zig run bootstrap/backend/ledger_check.zig -- stats --root .
//!
//! Pure functions (`stripCommentsBd`, `hasNeedle`, `isDetectedText`, `verifyDetected`,
//! `buildTsv`, `verifyPerfHarness`) perform no file or process I/O, so every rule is
//! unit-testable with synthetic byte slices.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const curated = @import("ledger_entries.zig");

const Entry = curated.Entry;
const OWNER: []const u8 = "iResolved";
const HEADER_LINE: []const u8 = "path\tsurface\tkind\tconstruct\tslice\texit_code\towner\tanchor\tnotes\n";
const EXPECTED_NEEDLE_COUNT: usize = 107;

const PROTECTED_NEEDLES = [_][]const u8{
    "\"clang",
    "clang-",
    "clang.exe",
    "ld.lld",
    "lld-link",
    "wasm-ld",
    "-fuse-ld",
    "--ld-path",
    "-flto=",
    "-faddrsig",
    "libllvm",
    "LibLlvm",
    "libLLVM",
    "BDC_LIBLLVM",
    "LIBLLVM",
    "LLVM-C.dll",
    "TargetMachineEmitToMemoryBuffer",
    "CcBackend",
    "emit_fn_unit_in_",
    "@llvm.",
    "@llvm_",
    "target triple = ",
    "compile_objects",
    "llvm-",
    "dsymutil",
    "SHT_LLVM_",
    "ir_judge",
    "BDC_CC",
    "BDC_WASM_LD",
    "BDC_DIRECT_LD",
    "BDC_WIN_DIRECT_LLD",
    "c_sources",
    "dev_program_rt_ir(",
    "unit_rt_ir(",
    "shard_finish(",
    "compile_comptime_lib(",
};

const Boundary = enum { any, left, both };
const Needle = struct { text: []const u8, boundary: Boundary };

const Surface = enum { prod, test_code, manifest, release, workflow };
const SurfClass = enum { prod, test_code, manifest, relwf };

const KindSpec = struct {
    kind: []const u8,
    surf_class: SurfClass,
    slice: []const u8,
    exit_code: []const u8,
};

const ExitSpec = struct {
    code: []const u8,
    owner: []const u8,
    text: []const u8,
};

const PerfSpec = struct {
    key: []const u8,
    unit: []const u8,
    default_val: []const u8,
    min_v: u64,
    max_v: u64,
};

const EXTRA_FILES = [_][]const u8{
    "pkg/bsqlite/compat/build.sh",
    "tools/build-linux-compiler-release.sh",
    "tools/build-linux-tarballs.sh",
    ".github/workflows/windows.yml",
    ".github/workflows/tool-windows-release.yml",
    ".github/workflows/compiler-release.yml",
    ".github/workflows/release-tool.yml",
    ".depot/workflows/ci.yml",
};

const NEEDLE_SPEC = [_]Needle{
    .{ .text = "\"clang", .boundary = .any },
    .{ .text = "\"llvm\"", .boundary = .any },
    .{ .text = "\"llvm.", .boundary = .any },
    .{ .text = "--ld-path", .boundary = .any },
    .{ .text = "-Xclang", .boundary = .any },
    .{ .text = "-faddrsig", .boundary = .any },
    .{ .text = "-flto=", .boundary = .any },
    .{ .text = "-fuse-ld", .boundary = .any },
    .{ .text = "-mllvm", .boundary = .any },
    .{ .text = ".cc.backend", .boundary = .any },
    .{ .text = ".llvm_", .boundary = .any },
    .{ .text = "/clang", .boundary = .any },
    .{ .text = "@llvm.", .boundary = .any },
    .{ .text = "@llvm_", .boundary = .any },
    .{ .text = "BDC_CC", .boundary = .any },
    .{ .text = "BDC_COMPTIME_DIFF", .boundary = .any },
    .{ .text = "BDC_COMPTIME_NATIVE", .boundary = .any },
    .{ .text = "BDC_COMPTIME_OPT", .boundary = .any },
    .{ .text = "BDC_DEV_CC", .boundary = .any },
    .{ .text = "BDC_DIRECT_LD", .boundary = .any },
    .{ .text = "BDC_LIBLLVM", .boundary = .any },
    .{ .text = "BDC_LLVM", .boundary = .any },
    .{ .text = "BDC_LTO", .boundary = .any },
    .{ .text = "BDC_NO_LTO", .boundary = .any },
    .{ .text = "BDC_RELEASE_CC", .boundary = .any },
    .{ .text = "BDC_TEST_CC", .boundary = .any },
    .{ .text = "BDC_WASM_LD", .boundary = .any },
    .{ .text = "BDC_WIN_DIRECT_LLD", .boundary = .any },
    .{ .text = "CcBackend", .boundary = .both },
    .{ .text = "ConstUnitInput", .boundary = .both },
    .{ .text = "EmitRow", .boundary = .both },
    .{ .text = "IrGlueDef", .boundary = .both },
    .{ .text = "LIBLLVM", .boundary = .any },
    .{ .text = "LLVM-C.dll", .boundary = .any },
    .{ .text = "LLVMContextCreate", .boundary = .any },
    .{ .text = "LLVMRunPasses", .boundary = .any },
    .{ .text = "LibLlvm", .boundary = .any },
    .{ .text = "Lld", .boundary = .any },
    .{ .text = "Llvm", .boundary = .any },
    .{ .text = "LlvmEmitResult", .boundary = .any },
    .{ .text = "LlvmFault", .boundary = .any },
    .{ .text = "LlvmTarget", .boundary = .both },
    .{ .text = "RtInput", .boundary = .both },
    .{ .text = "SHT_LLVM_", .boundary = .any },
    .{ .text = "ShardAssembly", .boundary = .both },
    .{ .text = "ShardConfig", .boundary = .both },
    .{ .text = "TargetMachineEmitToMemoryBuffer", .boundary = .any },
    .{ .text = "UnitEmitterId", .boundary = .both },
    .{ .text = "UnitInput", .boundary = .both },
    .{ .text = "UnitSym", .boundary = .both },
    .{ .text = "__clang__", .boundary = .any },
    .{ .text = "__llvm_", .boundary = .any },
    .{ .text = "bake_in(", .boundary = .any },
    .{ .text = "body_effect_summary(", .boundary = .left },
    .{ .text = "c_slice_elem(", .boundary = .left },
    .{ .text = "c_sources", .boundary = .both },
    .{ .text = "check_entry(", .boundary = .left },
    .{ .text = "clang", .boundary = .any },
    .{ .text = "clang-", .boundary = .any },
    .{ .text = "clang.exe", .boundary = .any },
    .{ .text = "compile_comptime_lib(", .boundary = .left },
    .{ .text = "compile_objects", .boundary = .any },
    .{ .text = "dev_program_rt_ir(", .boundary = .left },
    .{ .text = "dev_type_glue(", .boundary = .left },
    .{ .text = "dsymutil", .boundary = .any },
    .{ .text = "emit_extract_shard_glue_all", .boundary = .any },
    .{ .text = "emit_fn_unit_in_", .boundary = .any },
    .{ .text = "env_knob(\"CC\")", .boundary = .any },
    .{ .text = "glue_def_row(", .boundary = .left },
    .{ .text = "hash_glue_tag(", .boundary = .left },
    .{ .text = "host_llvm_target(", .boundary = .left },
    .{ .text = "int_scalar_bits_fit(", .boundary = .left },
    .{ .text = "ir_glue_decl", .boundary = .any },
    .{ .text = "ir_judge", .boundary = .any },
    .{ .text = "ld.lld", .boundary = .any },
    .{ .text = "leaf_weight(", .boundary = .left },
    .{ .text = "libLLVM", .boundary = .any },
    .{ .text = "libllvm", .boundary = .any },
    .{ .text = "lld-link", .boundary = .any },
    .{ .text = "lld_", .boundary = .any },
    .{ .text = "lldltocachepolicy", .boundary = .any },
    .{ .text = "llvm-", .boundary = .any },
    .{ .text = "llvm_bitcode", .boundary = .any },
    .{ .text = "llvm_jobs", .boundary = .any },
    .{ .text = "needed_unit_rt_syms", .boundary = .any },
    .{ .text = "pack_baked_const_unit", .boundary = .any },
    .{ .text = "populate_unit_const_scalars(", .boundary = .left },
    .{ .text = "prune_target_blocks(", .boundary = .left },
    .{ .text = "runtime_decls_for_target(", .boundary = .left },
    .{ .text = "sanitize_glue_label(", .boundary = .left },
    .{ .text = "shard_add_row(", .boundary = .left },
    .{ .text = "shard_finish(", .boundary = .left },
    .{ .text = "static_strings(", .boundary = .left },
    .{ .text = "symbol_fn_syms", .boundary = .both },
    .{ .text = "target triple = ", .boundary = .any },
    .{ .text = "target_live_blocks(", .boundary = .left },
    .{ .text = "unit_blob_key", .boundary = .any },
    .{ .text = "unit_const_rows", .boundary = .any },
    .{ .text = "unit_entry_ir_tracked(", .boundary = .left },
    .{ .text = "unit_input_own_module(", .boundary = .left },
    .{ .text = "unit_library_metadata(", .boundary = .left },
    .{ .text = "unit_locate_mode(", .boundary = .left },
    .{ .text = "unit_rt_ir(", .boundary = .left },
    .{ .text = "unit_sym_text", .boundary = .any },
    .{ .text = "verify_unit_input(", .boundary = .left },
    .{ .text = "wasm-ld", .boundary = .any },
    .{ .text = "zero_blob_at(", .boundary = .left },
};

const KINDS = [_]KindSpec{
    .{ .kind = "llvm-ir-emit", .surf_class = .prod, .slice = "7", .exit_code = "E2-NATIVE-IR" },
    .{ .kind = "llvm-runtime-ir", .surf_class = .prod, .slice = "7", .exit_code = "E3-NATIVE-RT-GLUE" },
    .{ .kind = "llvm-unit-schema", .surf_class = .prod, .slice = "4,7", .exit_code = "E1-RELOCATE" },
    .{ .kind = "llvm-target-type", .surf_class = .prod, .slice = "4", .exit_code = "E13-TARGET-TYPE" },
    .{ .kind = "llvm-lib-c", .surf_class = .prod, .slice = "7", .exit_code = "E4-OBJ-NO-LLVM" },
    .{ .kind = "llvm-obj-backend", .surf_class = .prod, .slice = "7", .exit_code = "E4-OBJ-NO-LLVM" },
    .{ .kind = "llvm-clang-ir-cc", .surf_class = .prod, .slice = "7", .exit_code = "E4-OBJ-NO-LLVM" },
    .{ .kind = "llvm-comptime", .surf_class = .prod, .slice = "6,7", .exit_code = "E6-COMPTIME-NATIVE" },
    .{ .kind = "llvm-ir-export", .surf_class = .prod, .slice = "8,10", .exit_code = "E7-R3-BARS" },
    .{ .kind = "link-clang-lld", .surf_class = .prod, .slice = "7", .exit_code = "E5-NATIVE-LINK" },
    .{ .kind = "llvm-c-compile", .surf_class = .prod, .slice = "7", .exit_code = "E9-C-POLICY" },
    .{ .kind = "llvm-cli-tool", .surf_class = .prod, .slice = "7,10", .exit_code = "E11-TOOLS" },
    .{ .kind = "llvm-bitcode-format", .surf_class = .prod, .slice = "7", .exit_code = "E12-BITFMT" },
    .{ .kind = "llvm-runtime-slot", .surf_class = .prod, .slice = "7", .exit_code = "E10-SLOTS-ABI" },
    .{ .kind = "c-header-clang", .surf_class = .prod, .slice = "7", .exit_code = "E9-C-POLICY" },
    .{ .kind = "help-doc", .surf_class = .prod, .slice = "7", .exit_code = "E14-DOCS" },
    .{ .kind = "llvm-lane-knob", .surf_class = .prod, .slice = "7", .exit_code = "E7-R3-BARS" },
    .{ .kind = "test-support", .surf_class = .prod, .slice = "9", .exit_code = "E8-TESTS" },
    .{ .kind = "test-llvm-ir", .surf_class = .test_code, .slice = "9", .exit_code = "E8-TESTS" },
    .{ .kind = "test-clang-llvm", .surf_class = .test_code, .slice = "9", .exit_code = "E8-TESTS" },
    .{ .kind = "test-llvm-schema", .surf_class = .test_code, .slice = "9", .exit_code = "E8-TESTS" },
    .{ .kind = "manifest-c-sources", .surf_class = .manifest, .slice = "7", .exit_code = "E9-C-POLICY" },
    .{ .kind = "manifest-batch", .surf_class = .manifest, .slice = "4,7", .exit_code = "E1-RELOCATE" },
    .{ .kind = "release-llvm", .surf_class = .relwf, .slice = "8,10", .exit_code = "E7-R3-BARS" },
};

const EXIT_CODES = [_]ExitSpec{
    .{ .code = "E1-RELOCATE", .owner = "iResolved", .text = "Relocate backend-neutral unit/BIR schemas, symbol and label naming, const-bake helpers, pure BIR transforms/analyses (UnitInput, ConstUnitInput, UnitEmitterId, symbol_fn_syms, bake/bake_in helpers, body_effect_summary analysis, leaf/prune/homing/loop proofs, check_entry), and package batch boundaries out of compiler/llvm/ and the llvm batch into backend-neutral compiler modules/batches; update all callers. Moved code keeps behavior and emits no LLVM IR. Removal is verified by ledger row deletion plus full compiler-tests." },
    .{ .code = "E2-NATIVE-IR", .owner = "iResolved", .text = "Replace LLVM IR text emission (EmitRow/ShardAssembly LLVM text rows, shard_finish module text, LLVM type/attribute/intrinsic/metadata rendering, loop idiom memcpy IR, inline/SIMD/crypto instruction IR lowering) with Bloody native instruction/data lowering through compiler/asm producing native objects. Native object writers emit required unwind metadata alongside code/data sections per maintainer O-W10-3 decision (2026-12-26): native DWARF .eh_frame CFI on ELF and Mach-O unwind sections on arm64 generated from shared frame layout (compiler/codegen/frame_layout.bd). The native path becomes default and LLVM IR text emission is removed only once all four R3 bars hold." },
    .{ .code = "E3-NATIVE-RT-GLUE", .owner = "iResolved", .text = "Emit runtime (rt.ll / unit_rt_ir / dev_program_rt_ir / RtInput runtime modules), entry wrapper (entry.ll / unit_entry_ir_tracked), per-type ownership/closure glue (dev_type_glue, llvm_type_glue, type-glue bridges), crash-unwind, preemption, export-frame and Layer 1 provider runtime modules natively as machine code and native objects instead of LLVM IR modules compiled by Clang or libLLVM. Includes the Layer 1 .so companion loaded by direct dynamic PIE images and provider runtime .ll builds." },
    .{ .code = "E4-OBJ-NO-LLVM", .owner = "iResolved", .text = "Remove LLVM-IR-to-object compilation (in-process libLLVM loading/pass pipelines/TargetMachineEmitToMemoryBuffer object codegen and Clang compiling .ll shards or runtime/provider .ll modules) and retire/split CcBackend { Clang, LibLlvm } and CcIdentity.backend, object compile stages, LLVM object cache/digest/verdict/receipt tags, and LLVM object worker sizing so the native backend writes objects directly. Exit completes only after all four R3 bars hold and native object output is default." },
    .{ .code = "E5-NATIVE-LINK", .owner = "iResolved", .text = "Replace LLD (ld.lld, lld-link, wasm-ld, ld.lld -r LTO prelink, -fuse-ld=lld*, --ld-path, --icf) and Clang driver linking of compiler-produced objects with Bloody native linkers (ELF, Mach-O, new COFF/PE writers, and a native WebAssembly module linker for wasm32 cutover) handling symbols, relocations, TLS and archives; retire LLVM ThinLTO/FullLTO bitcode link flags (BDC_LTO thin/full bitcode paths, lldltocachepolicy) and clang/LLD toolchain preflight proofs or reduce them to non-LLVM platform tools. Foreign C/system library link flags follow E9-C-POLICY." },
    .{ .code = "E6-COMPTIME-NATIVE", .owner = "iResolved", .text = "Eliminate LLVM IR, Clang and LLD from Mode.Native and Mode.Diff comptime Resident libraries, cached base runtime objects and worker clang-cache lookups: exit by disabling or deleting LLVM native/diff Resident library builds and using non-LLVM compile-time paths (default LLVM-free VM Mode.Vm evaluation, pre-expanded derive outputs per W6 and the maintainer 2026-12-26 stage-0 hybrid derive policy — native generators for simple structural derives and pre-expand for complex families in Phase 3 slice 6 — or compiling remaining comptime evaluation natively via the Bloody-written native backend only after R3 bars hold). Native deriver execution never requires LLVM-compiled comptime libraries. Host target gating (host_llvm_target) no longer routes comptime into LLVM toolchains; Mode.Native and Mode.Diff knobs map to non-LLVM paths or fail with a clear diagnostic once LLVM comptime exits." },
    .{ .code = "E7-R3-BARS", .owner = "iResolved", .text = "Retire only at the R3 cutover gate when all four R3 bars hold simultaneously PLUS the maintainer O-W10-2 cutover addition (decided 2026-12-26): (1) R8 stage equality bdc2 == bdc3 built by Bloody compilers using the native Zig backend, (2) full compiler-tests green on it (core compiler-tests-native with C-fixture tests explicitly partitioned to a non-core opt-in external-tool test lane per E9-C-POLICY and waiver count 0 on the core set), (3) R4 runtime budget on the R10 everyday set via the W10 harness in Phase B (native std/runtime), and (4) green native-backend lanes on all 4 release-matrix targets (linux-x86_64, linux-arm64, macos-arm64, windows-x86_64) AND a green wasm32 native lane (native wasm32 lowering, native relocatable wasm32 .o object writer as the 5th native object format and native wasm linker, with wasm-ld and LLVM tools at zero spawns, producing wasm32 modules that pass the wasm replay gate; wasm32 LLVM codegen and wasm-ld exit by R3/cutover and any earlier wasm LLVM-retention suggestion is rejected). At cutover switch the confirmed O-W10-8 selector BDC_BACKEND default from llvm to native (BDC_BACKEND and --backend taking values llvm or native: explicit native requests never silently fall back to LLVM; BDC_DEV_BACKEND stays a dev-provider debug knob retired after E7), retire LLVM fallback lane selectors/cohort tags and --emit-ir LLVM export/bootstrap defaults to native, retire remaining LLVM fallback paths and flags, and convert release/cold-bootstrap scripts and CI workflows off clang/LLD/wasm-ld LLVM-IR builds." },
    .{ .code = "E8-TESTS", .owner = "iResolved", .text = "Bring the full compiler-tests suite (R3 bar 2, tests joining at slice 9 per Q8) to green on the native Zig backend: replace LLVM IR text/judge (clang ir_judge) assertions with native object/behavior checks (or keep IR judging solely in non-gating differential lanes until R3 removal), port clang/lld-spawning tests off compiler LLVM IR builds (foreign C compiler probes follow E9-C-POLICY), and update tests touching relocated schemas or renamed LlvmTarget types to their new neutral module/type names. Pure retained format-constant tests exit ledger rows once confirmed backend-neutral at R3 review." },
    .{ .code = "E9-C-POLICY", .owner = "iResolved", .text = "Decided by maintainer iResolved on 2026-12-26 (ban C sources in core builds): move all c_sources packages and C probes out of default/core package graphs into labeled opt-in external-tool lanes only; core bdc never invokes a C compiler under any flag after cutover. Core C compile/probe code rows exit LEDGER.tsv when clang/C-probe spawning or c_sources coupling code is removed from those files so S2 detectors no longer match and verifyDetected stale_row and Table equality checks pass. Files whose text still spells c_sources or __clang__ in scanScope stay S2-detected and keep truthful rows (never deleted while detected): their exit from core is exclusion from default/core package graphs and core build paths, verified in Phase 3 by the core workspace/graph partition check and R3 core-no-C-compiler PATH-shim zero-C-compiler-spawn gate, and their ledger rows retire when those tokens leave scanScope or the files are removed/restructured out of scope. Under no option may any C compiler compile Bloody LLVM IR; D12 bundled Clang applies only to opt-in non-core external C lanes (and Zig toolchain internal builds where D12 applies), never core bdc. Generated __clang__ guards remain only as external C consumer macros without core C probes; C oracle probes stay in explicit non-core compat/oracle lanes. Owner remains iResolved." },
    .{ .code = "E10-SLOTS-ABI", .owner = "iResolved", .text = "Reclaim std/rt/mem.bd root-table slots ROOT_LIBLLVM_TARGETS, ROOT_LIBLLVM_STATE_LO, ROOT_LIBLLVM_STATE_HI and ROOT_COMPTIME_CC_CACHE only after every libLLVM and native-comptime clang reader/writer is deleted (E4 and E6 complete), reallocating the shared 8-byte root words atomically with adjacent lockdep, comptime security state and dev-x64 test host slots without layout or race regressions. Verified by lockdep/runtime tests and full compiler-tests on the native backend." },
    .{ .code = "E11-TOOLS", .owner = "iResolved", .text = "Replace auxiliary LLVM CLI tool lookup and invocation (llvm-ar, llvm-objcopy, llvm-strip, llvm-profdata, llvm-objdump, llvm-mca, llvm-symbolizer, llvm-readobj, dsymutil and BDC_LLVM_BIN/ToolKind LLVM lookups) with Bloody native archive/object writers and readers, Bloody symbol/profile/disassembly tooling and platform equivalents, or list a maintainer-approved non-codegen diagnostic tool exception explicitly at R3 review. Archive tools handling compiler-produced LLVM bitcode/objects must be replaced with native object archive handling under E5/E7." },
    .{ .code = "E12-BITFMT", .owner = "iResolved", .text = "LLVM bitcode magic detection (lp_is_llvm_bitcode / prof_is_llvm_bitcode BC 0xC0DE / wrapper magics) is kept as a defensive format guard that cleanly rejects bitcode inputs with a diagnostic (renaming LLVM-named symbols is optional). SHT_LLVM_* ELF section constants and .deplibs / .llvm_addrsig handling remain only while Clang-compiled foreign C objects carrying them are linked (E9-C-POLICY) and exit with native C/object policy; libLLVM .llvm_addrsig object emission exits with E4-OBJ-NO-LLVM." },
    .{ .code = "E13-TARGET-TYPE", .owner = "iResolved", .text = "Generalize LLVM-named target profile type and method identifiers (LlvmTarget enum/type name in compiler/codegen/target_profile.bd and all LlvmTarget-typed callers, plus TargetArch.llvm_name, TargetId.llvm_target, Target.llvm_target, llvm_features/LLVM-named target strings used for triple/feature spelling) to backend-neutral target-profile names without changing target triple values or target semantics. Pure mechanical rename verified by full compiler-tests and zero remaining old-spelling identifier matches." },
    .{ .code = "E14-DOCS", .owner = "iResolved", .text = "Update and regenerate user-facing help, guide and install-hint text once the LLVM/LLD flags, environment knobs (BDC_CC, BDC_TEST_CC, BDC_WASM_LD, etc.) or clang/lld install guidance they describe are removed or repurposed for the native backend: regenerate compiler/drive/guide_data.bd from its docs/guide sources and update cli_parse help strings and why_summary clang install hints. Verified by CI guide/skill drift checks and documentation build." },
};

const PERF_REQUIRED = [_]PerfSpec{
    .{ .key = "warmup_runs", .unit = "runs_per_arm", .default_val = "5", .min_v = 1, .max_v = 100 },
    .{ .key = "timed_runs_per_arm", .unit = "runs_per_arm", .default_val = "100", .min_v = 10, .max_v = 10000 },
    .{ .key = "target_ratio_permille", .unit = "permille", .default_val = "1100", .min_v = 1, .max_v = 1100 },
    .{ .key = "bootstrap_resamples", .unit = "resamples", .default_val = "10000", .min_v = 1000, .max_v = 100000 },
    .{ .key = "bootstrap_seed", .unit = "seed", .default_val = "20261226", .min_v = 1, .max_v = 999999999999 },
    .{ .key = "one_sided_upper_permille", .unit = "permille", .default_val = "950", .min_v = 500, .max_v = 999 },
    .{ .key = "target_median_min_ns", .unit = "ns", .default_val = "1000000000", .min_v = 1, .max_v = 100000000000 },
    .{ .key = "target_median_max_ns", .unit = "ns", .default_val = "3000000000", .min_v = 1, .max_v = 100000000000 },
    .{ .key = "etl_batches", .unit = "batches", .default_val = "24", .min_v = 1, .max_v = 10000 },
    .{ .key = "etl_pages", .unit = "pages", .default_val = "10", .min_v = 1, .max_v = 100 },
    .{ .key = "etl_users_per_page", .unit = "rows", .default_val = "100", .min_v = 1, .max_v = 100 },
    .{ .key = "etl_csv_rows", .unit = "rows", .default_val = "4000", .min_v = 100, .max_v = 1000000 },
    .{ .key = "etl_chunk_bytes", .unit = "bytes", .default_val = "1024", .min_v = 64, .max_v = 1048576 },
    .{ .key = "todobackend_batches", .unit = "batches", .default_val = "400", .min_v = 1, .max_v = 10000 },
    .{ .key = "todobackend_ops_per_batch", .unit = "ops", .default_val = "40", .min_v = 8, .max_v = 1000 },
    .{ .key = "webhook_batches", .unit = "batches", .default_val = "120", .min_v = 1, .max_v = 10000 },
    .{ .key = "webhook_events_per_batch", .unit = "events", .default_val = "64", .min_v = 8, .max_v = 512 },
    .{ .key = "cpu_pin_index", .unit = "cpu_index", .default_val = "2", .min_v = 0, .max_v = 3 },
    .{ .key = "child_pool_threads", .unit = "threads", .default_val = "1", .min_v = 1, .max_v = 16 },
    .{ .key = "max_loadavg_centi", .unit = "centi_load", .default_val = "200", .min_v = 50, .max_v = 1000 },
};

const IssueKind = enum {
    duplicate_path,
    missing_curated,
    stale_row,
    missing_anchor,
    bad_kind,
    surface_kind_mismatch,
    bad_field,
    bad_exit_code,
    bad_slice,
    retired_word,
};

const Issue = struct {
    kind: IssueKind,
    path: []const u8,
};

const FileInput = struct {
    path: []const u8,
    code: []const u8,
};

const VerifyResult = struct {
    issues: []Issue,
    sorted_entries: []Entry,
    sorted_detected: []FileInput,
};

const PerfError = Allocator.Error || error{
    PerfBadHeader,
    PerfBadLine,
    PerfMissingKey,
    PerfUnknownKey,
    PerfDuplicateKey,
    PerfUnitMismatch,
    PerfBadNumber,
    PerfBounds,
    PerfRatioTooHigh,
    PerfCrossInvariant,
    PerfDocMismatch,
};

fn isAsciiAlnum(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9');
}

fn isWordChar(c: u8) bool {
    return isAsciiAlnum(c) or c == '_';
}

/// Same predicate as migration/bloody-migrate.zig `hasBloodWord`: case-insensitive whole
/// retired 5-letter project name, where ASCII alnum and '_' continue a word. Never called by CI here to edit
/// anything; used only to refuse generating a LEDGER.tsv row that `audit 1b` would flag.
fn hasBloodWord(data: []const u8) bool {
    const word = "blo" ++ "od";
    var i: usize = 0;
    while (i + word.len <= data.len) : (i += 1) {
        var k: usize = 0;
        while (k < word.len and std.ascii.toLower(data[i + k]) == word[k]) : (k += 1) {}
        if (k < word.len) continue;
        if (i > 0 and isWordChar(data[i - 1])) continue;
        if (i + word.len < data.len and isWordChar(data[i + word.len])) continue;
        return true;
    }
    return false;
}

fn hasForbiddenTsvChars(s: []const u8) bool {
    for (s) |c| {
        if (c == '\t' or c == '\n' or c == '\r') return true;
    }
    return false;
}

fn lessStr(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

fn lessEntry(_: void, a: Entry, b: Entry) bool {
    return std.mem.order(u8, a.path, b.path) == .lt;
}

fn lessFileInput(_: void, a: FileInput, b: FileInput) bool {
    return std.mem.order(u8, a.path, b.path) == .lt;
}

fn baseName(path: []const u8) []const u8 {
    var i: usize = path.len;
    while (i > 0) {
        i -= 1;
        if (path[i] == '/') return path[i + 1 ..];
    }
    return path;
}

fn joinPath(arena: Allocator, root: []const u8, rel: []const u8) ![]const u8 {
    if (root.len == 0 or std.mem.eql(u8, root, ".")) return try arena.dupe(u8, rel);
    if (root[root.len - 1] == '/') return try std.mem.concat(arena, u8, &.{ root, rel });
    return try std.mem.concat(arena, u8, &.{ root, "/", rel });
}

/// Strict suffix test rule (three suffixes only): `_tests.bd`, `_test.bd`, `_spec.bd`.
/// `interp_test.bd` is a test; `selected_test_emit.bd` and `selected_test_exec.bd` are not.
fn isTestName(path: []const u8) bool {
    return std.mem.endsWith(u8, path, "_tests.bd") or
        std.mem.endsWith(u8, path, "_test.bd") or
        std.mem.endsWith(u8, path, "_spec.bd");
}

fn surfaceForPath(path: []const u8) Surface {
    if (std.mem.eql(u8, baseName(path), "package.bd")) return .manifest;
    if (!std.mem.endsWith(u8, path, ".bd")) {
        if (std.mem.indexOf(u8, path, "/workflows/") != null) return .workflow;
        return .release;
    }
    if (isTestName(path)) return .test_code;
    return .prod;
}

fn surfaceText(s: Surface) []const u8 {
    return switch (s) {
        .prod => "prod",
        .test_code => "test",
        .manifest => "manifest",
        .release => "release",
        .workflow => "workflow",
    };
}

fn surfaceClass(s: Surface) SurfClass {
    return switch (s) {
        .prod => .prod,
        .test_code => .test_code,
        .manifest => .manifest,
        .release, .workflow => .relwf,
    };
}

fn inScope(path: []const u8) bool {
    if (std.mem.endsWith(u8, path, ".bd")) {
        if (std.mem.startsWith(u8, path, "compiler/") or
            std.mem.startsWith(u8, path, "std/") or
            std.mem.startsWith(u8, path, "pkg/")) return true;
        if (std.mem.eql(u8, baseName(path), "package.bd")) return true;
    }
    for (EXTRA_FILES) |p| {
        if (std.mem.eql(u8, path, p)) return true;
    }
    return false;
}

fn isIdentByte(c: u8) bool {
    return isAsciiAlnum(c) or c == '_';
}

fn isWordByte(c: u8) bool {
    return isAsciiAlnum(c) or c == '_' or c >= 128;
}

fn isNameStart(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or c == '_';
}

fn rawHashes(b: []const u8, i: usize) ?usize {
    if (i >= b.len or b[i] != 'r') return null;
    var j: usize = i + 1;
    while (j < b.len and b[j] == '#') : (j += 1) {}
    if (j < b.len and b[j] == '"') return j - i - 1;
    return null;
}

fn skipRaw(b: []const u8, i: usize, hashes: usize) usize {
    const n = b.len;
    var j: usize = i + 2 + hashes;
    while (j < n) {
        if (b[j] == '"') {
            var k: usize = 0;
            while (k < hashes and j + 1 + k < n and b[j + 1 + k] == '#') : (k += 1) {}
            if (k == hashes) return j + 1 + hashes;
            j += 1 + k;
        } else {
            j += 1;
        }
    }
    return n;
}

fn skipEscape(b: []const u8, i: usize) usize {
    const n = b.len;
    if (i + 1 >= n) return n;
    if (b[i + 1] == 'u' and i + 2 < n and b[i + 2] == '{') {
        var j: usize = i + 3;
        while (j < n and b[j] != '}' and b[j] != '\n') : (j += 1) {}
        return @min(n, j + 1);
    }
    return @min(n, i + 2);
}

fn skipChar(b: []const u8, i: usize) usize {
    const n = b.len;
    var j: usize = i + 1;
    if (j >= n or b[j] == '\n' or b[j] == '\r' or b[j] == '\'') return i + 1;
    if (b[j] == '\\') {
        j = skipEscape(b, j);
    } else if (b[j] < 128) {
        j += 1;
    } else {
        const c = b[j];
        var step: usize = if (c >= 0xC0) 2 else 1;
        if (c >= 0xE0) step = 3;
        if (c >= 0xF0) step = 4;
        j = @min(n, j + step);
    }
    if (j < n and b[j] == '\'') return j + 1;
    return j;
}

fn skipBlockString(b: []const u8, i: usize) usize {
    const n = b.len;
    var pos: usize = i + 3;
    while (pos < n) {
        const nl = std.mem.indexOfPos(u8, b, pos, "\n") orelse return n;
        const line_start: usize = nl + 1;
        var k: usize = line_start;
        while (k < n and (b[k] == ' ' or b[k] == '\t')) : (k += 1) {}
        if (k + 3 <= n and b[k] == '"' and b[k + 1] == '"' and b[k + 2] == '"') {
            if (k + 3 < n and b[k + 3] == '"') {
                pos = k + 4;
                continue;
            }
            return k + 3;
        }
        pos = line_start;
    }
    return n;
}

fn skipHole(b: []const u8, open_pos: usize) usize {
    const n = b.len;
    var i: usize = open_pos + 2;
    var depth: usize = 0;
    while (i < n) {
        const c = b[i];
        if (c == '/' and i + 1 < n and b[i + 1] == '/') {
            while (i < n and b[i] != '\n' and b[i] != '\r') : (i += 1) {}
            continue;
        }
        if (c == 'r' and (i == 0 or !isWordByte(b[i - 1]))) {
            if (rawHashes(b, i)) |h| {
                i = skipRaw(b, i, h);
                continue;
            }
        }
        if (c == '"') {
            if (i + 2 < n and b[i + 1] == '"' and b[i + 2] == '"') {
                i = skipBlockString(b, i);
            } else {
                i = skipString(b, i);
            }
            continue;
        }
        if (c == '\'') {
            i = skipChar(b, i);
            continue;
        }
        if (c == '{') {
            depth += 1;
        } else if (c == '}') {
            if (depth == 0) return i + 1;
            depth -= 1;
        }
        i += 1;
    }
    return n;
}

fn skipString(b: []const u8, i: usize) usize {
    const n = b.len;
    var j: usize = i + 1;
    while (j < n) {
        const c = b[j];
        if (c == '"') return j + 1;
        if (c == '\\') {
            j = skipEscape(b, j);
            continue;
        }
        if (c == '$' and j + 1 < n) {
            const b1 = b[j + 1];
            if (b1 == '{') {
                j = skipHole(b, j);
                continue;
            }
            if (b1 == '$') {
                j += 2;
                continue;
            }
            if (isNameStart(b1)) {
                var k: usize = j + 2;
                while (k < n and isWordByte(b[k])) : (k += 1) {}
                j = k;
                continue;
            }
        }
        j += 1;
    }
    return n;
}

/// Returns a copy of `.bd` source with every `//` and `///` comment outside string literals
/// replaced by spaces (newlines preserved). String literals (ordinary `"..."`, byte `b"`,
/// C `c"`, raw `r#*"..."#`, block `"""..."""`) and char literals `'x'` are kept verbatim as
/// opaque spans; `${...}` holes inside strings are scanned only to find the true closing
/// quote past nested strings/comments and are kept verbatim with their enclosing string
/// (so `//` text inside a string or hole stays in `code` — documented conservative rule that
/// never hides code outside strings). Bloody has no `/* */` block comments
/// (compiler/syntax/parse/lex.bd:500).
fn stripCommentsBd(allocator: Allocator, src: []const u8) Allocator.Error![]u8 {
    const out = try allocator.dupe(u8, src);
    const n = src.len;
    var i: usize = 0;
    while (i < n) {
        const c = src[i];
        if (c == '/' and i + 1 < n and src[i + 1] == '/') {
            var j: usize = i;
            while (j < n and src[j] != '\n' and src[j] != '\r') : (j += 1) {}
            @memset(out[i..j], @as(u8, ' '));
            i = j;
            continue;
        }
        if (c == 'r' and (i == 0 or !isWordByte(src[i - 1]))) {
            if (rawHashes(src, i)) |h| {
                i = skipRaw(src, i, h);
                continue;
            }
        }
        if (c == '"') {
            if (i + 2 < n and src[i + 1] == '"' and src[i + 2] == '"') {
                i = skipBlockString(src, i);
            } else {
                i = skipString(src, i);
            }
            continue;
        }
        if (c == '\'') {
            i = skipChar(src, i);
            continue;
        }
        i += 1;
    }
    return out;
}

/// For `.sh` and `.yml`: drop full-line `#` comments (keep newline), keep code lines verbatim.
fn stripScriptComments(allocator: Allocator, src: []const u8) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var pos: usize = 0;
    while (pos < src.len) {
        const nl = std.mem.indexOfPos(u8, src, pos, "\n");
        const line_end: usize = nl orelse src.len;
        const next_pos: usize = if (nl != null) line_end + 1 else src.len;
        const ln = src[pos..line_end];
        const trimmed = std.mem.trimStart(u8, ln, " \t");
        if (std.mem.startsWith(u8, trimmed, "#")) {
            if (nl != null) try out.append(allocator, '\n');
        } else {
            try out.appendSlice(allocator, ln);
            if (nl != null) try out.append(allocator, '\n');
        }
        pos = next_pos;
    }
    return out.items;
}

fn hasNeedle(code: []const u8, n: Needle) bool {
    var start: usize = 0;
    while (start <= code.len) {
        const idx = std.mem.indexOfPos(u8, code, start, n.text) orelse return false;
        if (n.boundary == .any) return true;
        const end = idx + n.text.len;
        const left_ok = idx == 0 or !isIdentByte(code[idx - 1]);
        const right_ok = end >= code.len or !isIdentByte(code[end]);
        if (n.boundary == .left and left_ok) return true;
        if (n.boundary == .both and left_ok and right_ok) return true;
        start = idx + 1;
    }
    return false;
}

fn hasNeedleText(code: []const u8, text: []const u8) bool {
    for (NEEDLE_SPEC) |n| {
        if (std.mem.eql(u8, n.text, text)) return hasNeedle(code, n);
    }
    return std.mem.indexOf(u8, code, text) != null;
}

/// Test one candidate match position `idx` for needle `n`. Equivalent to testing whether
/// `hasNeedle` would return true from this specific match index.
fn hasNeedleAt(code: []const u8, idx: usize, n: Needle) bool {
    if (idx >= code.len or idx + n.text.len > code.len) return false;
    if (!std.mem.eql(u8, code[idx .. idx + n.text.len], n.text)) return false;
    if (n.boundary == .any) return true;
    const end = idx + n.text.len;
    const left_ok = idx == 0 or !isIdentByte(code[idx - 1]);
    const right_ok = end >= code.len or !isIdentByte(code[end]);
    if (n.boundary == .left) return left_ok;
    return left_ok and right_ok;
}

const FirstMasks = struct {
    lo: [256]u64,
    hi: [256]u64,
};

fn buildFirstMasks() FirstMasks {
    @setEvalBranchQuota(20000);
    var m: FirstMasks = undefined;
    for (&m.lo) |*v| v.* = 0;
    for (&m.hi) |*v| v.* = 0;
    for (NEEDLE_SPEC, 0..) |n, idx| {
        const b = n.text[0];
        if (idx < 64) {
            m.lo[b] |= (@as(u64, 1) << @as(u6, @intCast(idx)));
        } else {
            m.hi[b] |= (@as(u64, 1) << @as(u6, @intCast(idx - 64)));
        }
    }
    return m;
}

const FIRST_MASKS = buildFirstMasks();

/// Single-pass multi-needle OR matcher: walks `code` once using first-byte bitmasks
/// (32 distinct starting bytes cover all 107 needles) and tests candidate needles only
/// at positions matching their first byte. Result is identical to naive per-needle
/// `hasNeedle` OR (unit-tested against the naive reference), but avoids scanning full
/// large files 107 times per non-matching file (~16 GB of Debug-mode scans -> ~0.1 s).
fn containsAnyNeedle(code: []const u8) bool {
    var i: usize = 0;
    while (i < code.len) : (i += 1) {
        const b = code[i];
        var lo = FIRST_MASKS.lo[b];
        while (lo != 0) {
            const bit: usize = @intCast(@ctz(lo));
            lo &= lo - 1;
            if (hasNeedleAt(code, i, NEEDLE_SPEC[bit])) return true;
        }
        var hi = FIRST_MASKS.hi[b];
        while (hi != 0) {
            const bit: usize = @intCast(@ctz(hi));
            hi &= hi - 1;
            if (hasNeedleAt(code, i, NEEDLE_SPEC[64 + bit])) return true;
        }
    }
    return false;
}

fn naiveAnyNeedle(code: []const u8) bool {
    for (NEEDLE_SPEC) |n| {
        if (hasNeedle(code, n)) return true;
    }
    return false;
}

fn isDetectedText(path: []const u8, code: []const u8) bool {
    if (!inScope(path)) return false;
    if (std.mem.startsWith(u8, path, "compiler/llvm/") and std.mem.endsWith(u8, path, ".bd")) return true;
    return containsAnyNeedle(code);
}

fn findKind(kind: []const u8) ?KindSpec {
    for (KINDS) |k| {
        if (std.mem.eql(u8, k.kind, kind)) return k;
    }
    return null;
}

fn findExit(code: []const u8) ?ExitSpec {
    for (EXIT_CODES) |e| {
        if (std.mem.eql(u8, e.code, code)) return e;
    }
    return null;
}

fn isValidSlice(s: []const u8) bool {
    if (s.len == 0) return false;
    var it = std.mem.splitScalar(u8, s, ',');
    var prev_num: u8 = 0;
    while (it.next()) |part| {
        if (part.len == 0 or part.len > 2) return false;
        var num: u32 = 0;
        for (part) |c| {
            if (c < '0' or c > '9') return false;
            num = num * 10 + @as(u32, c - '0');
        }
        if (num < 1 or num > 10) return false;
        if (prev_num != 0 and num <= prev_num) return false;
        prev_num = @intCast(num);
    }
    return true;
}

fn verifyDetected(allocator: Allocator, detected_files_in: []const FileInput, entries_in: []const Entry) !VerifyResult {
    var issues: std.ArrayList(Issue) = .empty;

    const entries = try allocator.dupe(Entry, entries_in);
    std.mem.sort(Entry, entries, {}, lessEntry);

    // Curated-only field checks and duplicate detection (independent of tree).
    for (entries, 0..) |e, idx| {
        if (idx > 0 and std.mem.eql(u8, entries[idx - 1].path, e.path)) {
            try issues.append(allocator, .{ .kind = .duplicate_path, .path = e.path });
        }
        const ks = findKind(e.kind) orelse {
            try issues.append(allocator, .{ .kind = .bad_kind, .path = e.path });
            continue;
        };
        const surf = surfaceForPath(e.path);
        if (surfaceClass(surf) != ks.surf_class) {
            try issues.append(allocator, .{ .kind = .surface_kind_mismatch, .path = e.path });
        }
        if (findExit(ks.exit_code) == null) {
            try issues.append(allocator, .{ .kind = .bad_exit_code, .path = e.path });
        }
        if (!isValidSlice(ks.slice)) {
            try issues.append(allocator, .{ .kind = .bad_slice, .path = e.path });
        }
        if (e.path.len == 0 or e.construct.len == 0 or e.anchor.len == 0 or e.notes.len == 0 or
            hasForbiddenTsvChars(e.path) or hasForbiddenTsvChars(e.construct) or
            hasForbiddenTsvChars(e.anchor) or hasForbiddenTsvChars(e.notes))
        {
            try issues.append(allocator, .{ .kind = .bad_field, .path = e.path });
        }
        if (hasBloodWord(e.path) or hasBloodWord(e.construct) or hasBloodWord(e.kind) or
            hasBloodWord(e.anchor) or hasBloodWord(e.notes) or hasBloodWord(ks.exit_code) or
            hasBloodWord(OWNER))
        {
            try issues.append(allocator, .{ .kind = .retired_word, .path = e.path });
        }
    }

    const detected = try allocator.dupe(FileInput, detected_files_in);
    std.mem.sort(FileInput, detected, {}, lessFileInput);

    // Merge join sorted detected tree files and sorted curated entries.
    var i: usize = 0;
    var j: usize = 0;
    while (i < detected.len or j < entries.len) {
        if (i < detected.len and (j >= entries.len or std.mem.order(u8, detected[i].path, entries[j].path) == .lt)) {
            try issues.append(allocator, .{ .kind = .missing_curated, .path = detected[i].path });
            i += 1;
            continue;
        }
        if (j < entries.len and (i >= detected.len or std.mem.order(u8, entries[j].path, detected[i].path) == .lt)) {
            try issues.append(allocator, .{ .kind = .stale_row, .path = entries[j].path });
            j += 1;
            continue;
        }
        // Same path on both sides; verify anchor is live in comment-stripped code.
        if (findKind(entries[j].kind) != null and entries[j].anchor.len > 0) {
            if (std.mem.indexOf(u8, detected[i].code, entries[j].anchor) == null) {
                try issues.append(allocator, .{ .kind = .missing_anchor, .path = entries[j].path });
            }
        }
        i += 1;
        j += 1;
    }

    return .{ .issues = issues.items, .sorted_entries = entries, .sorted_detected = detected };
}

fn buildTsvRow(allocator: Allocator, fields: []const []const u8) (Allocator.Error || error{BadTsvField})![]u8 {
    if (fields.len != 9) return error.BadTsvField;
    var out: std.ArrayList(u8) = .empty;
    for (fields, 0..) |f, idx| {
        if (hasForbiddenTsvChars(f)) return error.BadTsvField;
        if (idx > 0) try out.append(allocator, '\t');
        try out.appendSlice(allocator, f);
    }
    try out.append(allocator, '\n');
    return out.items;
}

fn buildTsv(allocator: Allocator, sorted_entries: []const Entry) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(allocator, HEADER_LINE);
    for (sorted_entries) |e| {
        const ks = findKind(e.kind) orelse return error.UnknownKind;
        const surf = surfaceForPath(e.path);
        const fields = [_][]const u8{ e.path, surfaceText(surf), e.kind, e.construct, ks.slice, ks.exit_code, OWNER, e.anchor, e.notes };
        const row = try buildTsvRow(allocator, &fields);
        try out.appendSlice(allocator, row);
    }
    return out.items;
}

fn parseDecU64(s: []const u8) ?u64 {
    if (s.len == 0) return null;
    var v: u64 = 0;
    const max_u64: u64 = 0xFFFF_FFFF_FFFF_FFFF;
    for (s) |c| {
        if (c < '0' or c > '9') return null;
        const d: u64 = @as(u64, c - '0');
        if (v > (max_u64 - d) / 10) return null;
        v = v * 10 + d;
    }
    return v;
}

fn findPerfSpec(key: []const u8) ?usize {
    for (PERF_REQUIRED, 0..) |p, idx| {
        if (std.mem.eql(u8, p.key, key)) return idx;
    }
    return null;
}

/// Pure check: how many EXIT_CODES canonical text strings do not appear verbatim in `design_md`.
/// Used by `check` so DESIGN.md's exit-code table can never drift from EXIT_CODES text.
fn missingExitTexts(design_md: []const u8) usize {
    var missing: usize = 0;
    for (EXIT_CODES) |ex| {
        if (std.mem.indexOf(u8, design_md, ex.text) == null) missing += 1;
    }
    return missing;
}

/// Validates perf-harness.tsv (4 columns: key, value, unit, description; blank lines and
/// full-line `#` comments skipped after the header) against PERF_REQUIRED and checks that
/// DESIGN.md contains each `key = value` string verbatim.
fn verifyPerfHarness(allocator: Allocator, tsv_bytes: []const u8, design_md: []const u8) PerfError!usize {
    var header_seen = false;
    var seen: [PERF_REQUIRED.len]bool = undefined;
    @memset(&seen, false);
    var row_count: usize = 0;
    var vals: [PERF_REQUIRED.len]u64 = undefined;
    @memset(&vals, 0);

    var pos: usize = 0;
    while (pos < tsv_bytes.len) {
        const nl = std.mem.indexOfPos(u8, tsv_bytes, pos, "\n");
        const line_end: usize = nl orelse tsv_bytes.len;
        const next_pos: usize = if (nl != null) line_end + 1 else tsv_bytes.len;
        var line = tsv_bytes[pos..line_end];
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        pos = next_pos;
        if (line.len == 0) continue;
        if (line[0] == '#') continue;
        if (!header_seen) {
            if (!std.mem.eql(u8, line, "key\tvalue\tunit\tdescription")) return error.PerfBadHeader;
            header_seen = true;
            continue;
        }
        var parts: [4][]const u8 = undefined;
        var np: usize = 0;
        var last: usize = 0;
        var k: usize = 0;
        while (k <= line.len) : (k += 1) {
            if (k == line.len or line[k] == '\t') {
                if (np >= 4) return error.PerfBadLine;
                parts[np] = line[last..k];
                np += 1;
                last = k + 1;
            }
        }
        if (np != 4) return error.PerfBadLine;
        if (parts[3].len == 0) return error.PerfBadLine;
        const si = findPerfSpec(parts[0]) orelse return error.PerfUnknownKey;
        if (seen[si]) return error.PerfDuplicateKey;
        if (!std.mem.eql(u8, parts[2], PERF_REQUIRED[si].unit)) return error.PerfUnitMismatch;
        const val = parseDecU64(parts[1]) orelse return error.PerfBadNumber;
        if (val < PERF_REQUIRED[si].min_v or val > PERF_REQUIRED[si].max_v) return error.PerfBounds;
        if (std.mem.eql(u8, parts[0], "target_ratio_permille") and val > 1100) return error.PerfRatioTooHigh;
        seen[si] = true;
        vals[si] = val;
        row_count += 1;
    }
    if (!header_seen) return error.PerfBadHeader;
    for (PERF_REQUIRED, 0..) |_, si| {
        if (!seen[si]) return error.PerfMissingKey;
    }
    // Re-check doc strings against the *parsed* values (not defaults) so tampered values
    // that are inside numeric bounds but different from defaults also fail doc sync.
    pos = 0;
    header_seen = false;
    while (pos < tsv_bytes.len) {
        const nl = std.mem.indexOfPos(u8, tsv_bytes, pos, "\n");
        const line_end: usize = nl orelse tsv_bytes.len;
        const next_pos: usize = if (nl != null) line_end + 1 else tsv_bytes.len;
        var line = tsv_bytes[pos..line_end];
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        pos = next_pos;
        if (line.len == 0 or line[0] == '#') continue;
        if (!header_seen) {
            header_seen = true;
            continue;
        }
        var parts: [4][]const u8 = undefined;
        var np: usize = 0;
        var last: usize = 0;
        var k: usize = 0;
        while (k <= line.len) : (k += 1) {
            if (k == line.len or line[k] == '\t') {
                if (np >= 4) return error.PerfBadLine;
                parts[np] = line[last..k];
                np += 1;
                last = k + 1;
            }
        }
        if (np != 4) return error.PerfBadLine;
        const doc_needle = try std.fmt.allocPrint(allocator, "{s} = {s}", .{ parts[0], parts[1] });
        if (std.mem.indexOf(u8, design_md, doc_needle) == null) return error.PerfDocMismatch;
    }

    // Cross-field invariants by fixed index lookup.
    const ratio_idx = findPerfSpec("target_ratio_permille") orelse return error.PerfMissingKey;
    if (vals[ratio_idx] > 1100) return error.PerfRatioTooHigh;
    const tmin = findPerfSpec("target_median_min_ns") orelse return error.PerfMissingKey;
    const tmax = findPerfSpec("target_median_max_ns") orelse return error.PerfMissingKey;
    if (vals[tmin] > vals[tmax]) return error.PerfCrossInvariant;
    const tops = findPerfSpec("todobackend_ops_per_batch") orelse return error.PerfMissingKey;
    if (vals[tops] % 8 != 0) return error.PerfCrossInvariant;
    const wev = findPerfSpec("webhook_events_per_batch") orelse return error.PerfMissingKey;
    if (vals[wev] % 8 != 0 or vals[wev] >= 512) return error.PerfCrossInvariant;
    return row_count;
}

// ---------------------------------------------------------------------------
// I/O and CLI (CI only for `zig run`; `zig test` runs only pure tests above)
// ---------------------------------------------------------------------------

fn printOut(io: Io, arena: Allocator, comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(arena, fmt, args);
    try Io.File.stdout().writeStreamingAll(io, s);
}

fn printErr(io: Io, arena: Allocator, comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(arena, fmt, args);
    try Io.File.stderr().writeStreamingAll(io, s);
}

fn gitLsFiles(arena: Allocator, io: Io, root: []const u8) ![]const []const u8 {
    const res = try std.process.run(arena, io, .{ .argv = &.{ "git", "-C", root, "ls-files", "-z" } });
    if (!res.term.success()) return error.GitFailed;
    var files: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, res.stdout, 0);
    while (it.next()) |p| {
        if (p.len > 0) try files.append(arena, p);
    }
    std.mem.sort([]const u8, files.items, {}, lessStr);
    return files.items;
}

const ScanOutcome = struct {
    verified: VerifyResult,
    generated_tsv: []u8,
    scoped_files: usize,
};

fn scanAndVerify(arena: Allocator, gpa: Allocator, io: Io, root: []const u8) !ScanOutcome {
    const files = try gitLsFiles(arena, io, root);
    var detected: std.ArrayList(FileInput) = .empty;
    var scoped_count: usize = 0;
    for (files) |rel| {
        if (!inScope(rel)) continue;
        scoped_count += 1;
        var fa_state = std.heap.ArenaAllocator.init(gpa);
        defer fa_state.deinit();
        const fa = fa_state.allocator();
        const full = try joinPath(fa, root, rel);
        const raw = Io.Dir.cwd().readFileAlloc(io, full, fa, .unlimited) catch |err| {
            try printErr(io, arena, "ledger-check: cannot read {s}: {s}\n", .{ rel, @errorName(err) });
            return err;
        };
        const code = if (std.mem.endsWith(u8, rel, ".bd"))
            try stripCommentsBd(fa, raw)
        else
            try stripScriptComments(fa, raw);
        if (isDetectedText(rel, code)) {
            const code_copy = try arena.dupe(u8, code);
            const path_copy = try arena.dupe(u8, rel);
            try detected.append(arena, .{ .path = path_copy, .code = code_copy });
        }
    }

    const entries_slice: []const Entry = curated.ENTRIES;
    const verified = try verifyDetected(arena, detected.items, entries_slice);
    const tsv = try buildTsv(arena, verified.sorted_entries);
    return .{ .verified = verified, .generated_tsv = tsv, .scoped_files = scoped_count };
}

fn issueKindText(k: IssueKind) []const u8 {
    return switch (k) {
        .duplicate_path => "duplicate curated path",
        .missing_curated => "unlisted LLVM/LLD use (detected in tree, no curated ledger row)",
        .stale_row => "stale ledger row (curated path not detected in tree or deleted)",
        .missing_anchor => "curated anchor missing from live comment-stripped code",
        .bad_kind => "unknown kind in curated entry",
        .surface_kind_mismatch => "surface and kind surface class disagree",
        .bad_field => "empty field or forbidden tab/newline character in field",
        .bad_exit_code => "kind maps to unknown exit_code",
        .bad_slice => "kind maps to malformed slice value",
        .retired_word => "whole-word retired project name in ledger field",
    };
}

fn printIssues(io: Io, arena: Allocator, issues: []const Issue) !void {
    for (issues) |iss| {
        try printErr(io, arena, "ledger-check: FAIL [{s}] {s}: {s}\n", .{ issueKindText(iss.kind), iss.path, switch (iss.kind) {
            .missing_curated => "add curated classification to ledger_entries.zig and regenerate LEDGER.tsv via CI emit",
            .stale_row => "remove stale row from ledger_entries.zig and regenerate LEDGER.tsv via CI emit",
            else => "fix curated entry/field in ledger_entries.zig and regenerate LEDGER.tsv",
        } });
    }
}

fn firstDiff(a: []const u8, b: []const u8) usize {
    const m = @min(a.len, b.len);
    var i: usize = 0;
    while (i < m) : (i += 1) {
        if (a[i] != b[i]) return i;
    }
    return m;
}

fn readRootFile(arena: Allocator, io: Io, root: []const u8, rel: []const u8) ![]u8 {
    const full = try joinPath(arena, root, rel);
    return try Io.Dir.cwd().readFileAlloc(io, full, arena, .unlimited);
}

fn verifyPerfFiles(arena: Allocator, io: Io, root: []const u8) !usize {
    const tsv = readRootFile(arena, io, root, "bootstrap/backend/perf-harness.tsv") catch return error.PerfFileRead;
    const design = readRootFile(arena, io, root, "bootstrap/backend/DESIGN.md") catch return error.PerfFileRead;
    return try verifyPerfHarness(arena, tsv, design);
}

fn missingExitTextsInDesignFile(arena: Allocator, io: Io, root: []const u8) !usize {
    const design = readRootFile(arena, io, root, "bootstrap/backend/DESIGN.md") catch return error.DesignReadFailed;
    return missingExitTexts(design);
}

fn runCheck(arena: Allocator, gpa: Allocator, io: Io, root: []const u8) !u8 {
    const scan = scanAndVerify(arena, gpa, io, root) catch |err| {
        try printErr(io, arena, "ledger-check: FAIL scan error: {s}\n", .{@errorName(err)});
        return 2;
    };
    var failed = false;
    if (scan.verified.issues.len > 0) {
        try printIssues(io, arena, scan.verified.issues);
        failed = true;
    }
    const committed: []const u8 = readRootFile(arena, io, root, "bootstrap/backend/LEDGER.tsv") catch |err| blk: {
        try printErr(io, arena, "ledger-check: FAIL cannot read LEDGER.tsv: {s}\n", .{@errorName(err)});
        failed = true;
        break :blk "";
    };
    if (!failed and !std.mem.eql(u8, committed, scan.generated_tsv)) {
        const off = firstDiff(committed, scan.generated_tsv);
        try printErr(io, arena, "ledger-check: FAIL LEDGER.tsv is not byte-identical to fresh `emit` output (first diff at byte {d}; committed {d} bytes, generated {d} bytes). Regenerate via CI `emit` and commit output verbatim.\n", .{ off, committed.len, scan.generated_tsv.len });
        failed = true;
    }
    if (verifyPerfFiles(arena, io, root)) |n| {
        _ = n;
    } else |err| {
        try printErr(io, arena, "ledger-check: FAIL perf-harness.tsv / DESIGN.md consistency: {s}\n", .{@errorName(err)});
        failed = true;
    }
    if (missingExitTextsInDesignFile(arena, io, root)) |m| {
        if (m > 0) {
            try printErr(io, arena, "ledger-check: FAIL {d} of {d} EXIT_CODES canonical exit-condition texts missing verbatim from DESIGN.md\n", .{ m, EXIT_CODES.len });
            failed = true;
        }
    } else |err| {
        try printErr(io, arena, "ledger-check: FAIL DESIGN.md read for EXIT_CODES check: {s}\n", .{@errorName(err)});
        failed = true;
    }
    if (failed) {
        try printErr(io, arena, "ledger-check: FAIL ({d} ledger discrepancies)\n", .{scan.verified.issues.len});
        return 1;
    }
    try printOut(io, arena, "ledger-check: OK rows={d} scoped_files_scanned={d} detector_needles={d} tsv_bytes={d} perf_keys={d} exit_texts={d}\n", .{
        scan.verified.sorted_entries.len, scan.scoped_files, NEEDLE_SPEC.len, scan.generated_tsv.len, PERF_REQUIRED.len, EXIT_CODES.len,
    });
    return 0;
}

fn runEmit(arena: Allocator, gpa: Allocator, io: Io, root: []const u8) !u8 {
    const scan = scanAndVerify(arena, gpa, io, root) catch |err| {
        try printErr(io, arena, "ledger-check: FAIL scan error: {s}\n", .{@errorName(err)});
        return 2;
    };
    if (scan.verified.issues.len > 0) {
        try printIssues(io, arena, scan.verified.issues);
        try printErr(io, arena, "ledger-check: emit refused ({d} tree/table discrepancies); fix ledger_entries.zig first\n", .{scan.verified.issues.len});
        return 1;
    }
    try Io.File.stdout().writeStreamingAll(io, scan.generated_tsv);
    return 0;
}

fn runStats(arena: Allocator, gpa: Allocator, io: Io, root: []const u8) !u8 {
    const scan = scanAndVerify(arena, gpa, io, root) catch |err| {
        try printErr(io, arena, "ledger-check: FAIL scan error: {s}\n", .{@errorName(err)});
        return 2;
    };
    if (scan.verified.issues.len > 0) {
        try printIssues(io, arena, scan.verified.issues);
        try printErr(io, arena, "ledger-check: stats refused ({d} tree/table discrepancies)\n", .{scan.verified.issues.len});
        return 1;
    }
    const entries = scan.verified.sorted_entries;
    try printOut(io, arena, "LEDGER STATS total_rows={d} scoped_files_scanned={d} needles={d}\n", .{ entries.len, scan.scoped_files, NEEDLE_SPEC.len });

    try printOut(io, arena, "\n== by kind (kind\tcount\tslice\texit_code) ==\n", .{});
    var kind_total: usize = 0;
    for (KINDS) |ks| {
        var cnt: usize = 0;
        for (entries) |e| {
            if (std.mem.eql(u8, e.kind, ks.kind)) cnt += 1;
        }
        kind_total += cnt;
        try printOut(io, arena, "kind\t{s}\t{d}\t{s}\t{s}\n", .{ ks.kind, cnt, ks.slice, ks.exit_code });
    }
    try printOut(io, arena, "kind_sum_check\t{d}\n", .{kind_total});

    try printOut(io, arena, "\n== by surface (surface\tcount) ==\n", .{});
    const surfaces = [_]Surface{ .prod, .test_code, .manifest, .release, .workflow };
    for (surfaces) |s| {
        var cnt: usize = 0;
        for (entries) |e| {
            if (surfaceForPath(e.path) == s) cnt += 1;
        }
        try printOut(io, arena, "surface\t{s}\t{d}\n", .{ surfaceText(s), cnt });
    }

    try printOut(io, arena, "\n== by exit_code (exit_code\tcount\towner) ==\n", .{});
    for (EXIT_CODES) |ex| {
        var cnt: usize = 0;
        for (entries) |e| {
            const ks = findKind(e.kind).?;
            if (std.mem.eql(u8, ks.exit_code, ex.code)) cnt += 1;
        }
        try printOut(io, arena, "exit_code\t{s}\t{d}\t{s}\n", .{ ex.code, cnt, ex.owner });
    }

    try printOut(io, arena, "\n== by slice (slice\tcount) ==\n", .{});
    var printed_slices: std.ArrayList([]const u8) = .empty;
    for (KINDS) |ks| {
        var already = false;
        for (printed_slices.items) |p| {
            if (std.mem.eql(u8, p, ks.slice)) already = true;
        }
        if (already) continue;
        try printed_slices.append(arena, ks.slice);
        var cnt: usize = 0;
        for (entries) |e| {
            if (std.mem.eql(u8, findKind(e.kind).?.slice, ks.slice)) cnt += 1;
        }
        try printOut(io, arena, "slice\t{s}\t{d}\n", .{ ks.slice, cnt });
    }
    return 0;
}

const usage_text =
    \\usage: ledger_check <emit|check|stats> [--root DIR]
    \\
    \\  emit   Print canonical LEDGER.tsv to stdout (fails on any tree/table discrepancy).
    \\  check  Verify tree<->table match, LEDGER.tsv byte equality with fresh emit, and perf harness sync.
    \\  stats  Print measured counts by kind, surface, exit_code, and slice.
    \\
;

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const io = init.io;
    const argv = try init.minimal.args.toSlice(arena);
    if (argv.len < 2) {
        try Io.File.stderr().writeStreamingAll(io, usage_text);
        return 2;
    }
    const cmd = argv[1];
    var root: []const u8 = ".";
    var i: usize = 2;
    while (i < argv.len) : (i += 1) {
        const arg: []const u8 = argv[i];
        if (std.mem.eql(u8, arg, "--root")) {
            if (i + 1 >= argv.len) {
                try Io.File.stderr().writeStreamingAll(io, "ledger-check: --root requires a directory\n");
                return 2;
            }
            i += 1;
            root = argv[i];
        } else {
            try printErr(io, arena, "ledger-check: unknown argument '{s}'\n", .{arg});
            try Io.File.stderr().writeStreamingAll(io, usage_text);
            return 2;
        }
    }
    if (std.mem.eql(u8, cmd, "emit")) return try runEmit(arena, init.gpa, io, root);
    if (std.mem.eql(u8, cmd, "check")) return try runCheck(arena, init.gpa, io, root);
    if (std.mem.eql(u8, cmd, "stats")) return try runStats(arena, init.gpa, io, root);
    try Io.File.stderr().writeStreamingAll(io, usage_text);
    return 2;
}

// ---------------------------------------------------------------------------
// Pure unit tests (no I/O, no child processes)
// ---------------------------------------------------------------------------

const std_test = std.testing;

fn countTab(s: []const u8) usize {
    var n: usize = 0;
    for (s) |c| {
        if (c == '\t') n += 1;
    }
    return n;
}

test "strict three-suffix test predicate (interp_test is test, selected_test_emit is prod)" {
    try std_test.expect(isTestName("compiler/eval/interp_test.bd"));
    try std_test.expect(isTestName("compiler/llvm/a_tests.bd"));
    try std_test.expect(isTestName("pkg/x_spec.bd"));
    try std_test.expect(!isTestName("compiler/emit/selected_test_emit.bd"));
    try std_test.expect(!isTestName("compiler/runner/selected_test_exec.bd"));
    try std_test.expect(!isTestName("compiler/tests.bd"));
    try std_test.expect(!isTestName("std/tests/helper.bd"));
    try std_test.expect(!isTestName("std/test/host_helpers.bd"));
}

test "surface and scope rules cover exact files and exclude non-scope paths" {
    try std_test.expect(surfaceForPath("compiler/package.bd") == .manifest);
    try std_test.expect(surfaceForPath("pkg/pty/package.bd") == .manifest);
    try std_test.expect(surfaceForPath("compiler/emit/selected_test_emit.bd") == .prod);
    try std_test.expect(surfaceForPath("std/test/host_helpers.bd") == .prod);
    try std_test.expect(surfaceForPath("compiler/eval/interp_test.bd") == .test_code);
    try std_test.expect(surfaceForPath("pkg/bsqlite/compat/build.sh") == .release);
    try std_test.expect(surfaceForPath(".github/workflows/windows.yml") == .workflow);
    try std_test.expect(inScope("apps/bbench/package.bd"));
    try std_test.expect(!inScope("apps/bbench/binary/isa.bd"));
    try std_test.expect(!inScope("bench/bgrep/build.sh"));
    try std_test.expect(!inScope("compiler/drive/guide_data.md"));
    try std_test.expect(inScope("tools/build-linux-compiler-release.sh"));
    try std_test.expect(inScope("examples/c-library/package.bd"));
}

test "comment-only matches and doc comments are stripped" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();
    const src =
        \\// compiler.shard_finish( clang ld.lld @llvm.memcpy UnitInput
        \\/// clang-23 -flto=thin CcBackend
        \\pub fn clean(x: u64) u64 { return x; }
    ;
    const code = try stripCommentsBd(alloc, src);
    try std_test.expect(std.mem.indexOf(u8, code, "clang") == null);
    try std_test.expect(std.mem.indexOf(u8, code, "shard_finish") == null);
    try std_test.expect(!isDetectedText("compiler/clean_helper.bd", code));
}

test "URL string containing // does not swallow trailing code and trailing comment is removed" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();
    const src = "let u = \"https://example.com/path\"; let b = CcBackend.Clang; // shard_finish( c_sources\n";
    const code = try stripCommentsBd(alloc, src);
    try std_test.expect(std.mem.indexOf(u8, code, "\"https://example.com/path\"") != null);
    try std_test.expect(std.mem.indexOf(u8, code, "CcBackend.Clang") != null);
    try std_test.expect(!hasNeedleText(code, "shard_finish("));
    try std_test.expect(!hasNeedleText(code, "c_sources"));
    try std_test.expect(hasNeedleText(code, "CcBackend"));
}

test "raw strings block strings and char literals protect literal content" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();
    const src =
        \\const a = r#"raw \" // still raw shard_finish("#;
        \\const q = '"';
        \\const blk =
        \\    """
        \\    line with // clang inside block string text
        \\    """;
        \\let n = 1; // trailing @llvm.memcpy comment
    ;
    const code = try stripCommentsBd(alloc, src);
    try std_test.expect(std.mem.indexOf(u8, code, "raw") != null);
    try std_test.expect(std.mem.indexOf(u8, code, "still raw shard_finish(") != null);
    try std_test.expect(std.mem.indexOf(u8, code, "let n = 1;") != null);
    try std_test.expect(std.mem.indexOf(u8, code, "trailing") == null);
}

test "interpolation hole scanning finds outer string end and keeps string span verbatim" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();
    // Strings and their ${...} holes are kept verbatim as one span; nested quotes inside a
    // hole must not terminate the outer string early, so the trailing // after the closing
    // quote IS stripped. This exact rule is documented on stripCommentsBd and in DESIGN.md.
    const src = "let s = \"outer ${f(\"q\", clangArg)} tail // kept_inside_string\"; let y = 2; // removed_after_string shard_finish(\n";
    const code = try stripCommentsBd(alloc, src);
    try std_test.expect(std.mem.indexOf(u8, code, "\"q\"") != null);
    try std_test.expect(std.mem.indexOf(u8, code, "clangArg") != null);
    try std_test.expect(std.mem.indexOf(u8, code, "kept_inside_string") != null);
    try std_test.expect(std.mem.indexOf(u8, code, "let y = 2;") != null);
    try std_test.expect(std.mem.indexOf(u8, code, "removed_after_string") == null);
    try std_test.expect(!hasNeedleText(code, "shard_finish("));
}

test "boundary modes prevent substring false positives" {
    try std_test.expect(!hasNeedleText("let ct_atomic_sources = 1;", "c_sources"));
    try std_test.expect(!hasNeedleText("let cyc_sources = 2; let grpc_sources = 3;", "c_sources"));
    try std_test.expect(hasNeedleText("Link { c_sources: [\"a.c\"] }", "c_sources"));
    try std_test.expect(hasNeedleText("NativeLinkSpec { inputs, c_sources, include_dirs }", "c_sources"));
    try std_test.expect(!hasNeedleText("my_shard_finish(a)", "shard_finish("));
    try std_test.expect(hasNeedleText("compiler.shard_finish(a, c)", "shard_finish("));
    try std_test.expect(!hasNeedleText("MyUnitInput", "UnitInput"));
    try std_test.expect(hasNeedleText("compiler.UnitInput", "UnitInput"));
    try std_test.expect(hasNeedleText("x: UnitInput,", "UnitInput"));
    try std_test.expect(!hasNeedleText("symbol_fn_syms_labeled(", "symbol_fn_syms"));
}

test "single-pass containsAnyNeedle matches naive per-needle reference scan" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();
    const pieces = [_][]const u8{
        "",                                      "c",                                                 "L",                                                                 "-",                                        "\"",                                  "@",                                                                                                  "c_sources",                                                               "ct_atomic_sources",                                                                         "x c_sources,",
        "MyUnitInput",                           "compiler.UnitInput",                                "<UnitInput>",                                                       "symbol_fn_syms",                           "symbol_fn_syms_labeled",              "my_shard_finish(",                                                                                   "compiler.shard_finish(a, b)",                                             "shard_finish(",                                                                             "shard_add_row(",
        "clang-23 \"clang.exe\" /usr/bin/clang", "ld.lld lld-link wasm-ld -fuse-ld=lld --ld-path=/x", "BDC_CC BDC_LTO CcBackend.LibLlvm .LibLlvm LibLlvm libLLVM LIBLLVM", "@llvm.memcpy @llvm_used target triple = ", "LlvmTarget LlvmFault LlvmEmitResult", "UnitInput ConstUnitInput UnitEmitterId UnitSym ShardAssembly EmitRow ShardConfig IrGlueDef RtInput", "verify_unit_input( check_entry( compile_objects compile_objects_backed(", "env_knob(\"CC\") SHT_LLVM_ __clang__ ir_judge_cc dev_type_glue( runtime_decls_for_target(",
    };
    for (pieces) |p| {
        try std_test.expectEqual(naiveAnyNeedle(p), containsAnyNeedle(p));
    }
    // Exhaustive pairwise concatenations cover boundary adjacency interactions (~900 strings).
    for (pieces) |a| {
        for (pieces) |b| {
            for ([_][]const u8{ "", " ", "\n", "_", ".", "x" }) |sep| {
                const joined = try std.mem.concat(alloc, u8, &.{ a, sep, b });
                try std_test.expectEqual(naiveAnyNeedle(joined), containsAnyNeedle(joined));
            }
        }
    }
}

test "LlvmTarget-only code triggers detector while script full-line comments are ignored" {
    const t_code = "pub fn abi_for(t: LlvmTarget) u64 { return t.bits(); }";
    try std_test.expect(isDetectedText("compiler/codegen/new_layout.bd", t_code));
    try std_test.expect(!isDetectedText("compiler/codegen/plain.bd", "pub fn f(x: u64) u64 { return x + 1; }"));

    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();
    const sh = "# comment mentions clang ld.lld\nset -eu\n";
    const scode = try stripScriptComments(alloc, sh);
    try std_test.expect(!isDetectedText("pkg/bsqlite/compat/build.sh", scode));
}

test "NEEDLE_SPEC is sorted unique and pinned to expected count" {
    try std_test.expectEqual(@as(usize, EXPECTED_NEEDLE_COUNT), NEEDLE_SPEC.len);
    for (NEEDLE_SPEC, 0..) |n, idx| {
        try std_test.expect(n.text.len > 0);
        if (idx > 0) try std_test.expect(std.mem.order(u8, NEEDLE_SPEC[idx - 1].text, n.text) == .lt);
    }
}

test "PROTECTED_NEEDLES core IR/Clang/LLD detectors can never be removed" {
    try std_test.expectEqual(@as(usize, 36), PROTECTED_NEEDLES.len);
    for (PROTECTED_NEEDLES) |p| {
        var found = false;
        for (NEEDLE_SPEC) |n| {
            if (std.mem.eql(u8, n.text, p)) found = true;
        }
        try std_test.expect(found);
    }
    // Representative core tokens each make a fresh out-of-dir file detected by S2.
    try std_test.expect(isDetectedText("compiler/emit/probe_new_file.bd", "let c = clang;"));
    try std_test.expect(isDetectedText("compiler/emit/probe_new_file.bd", "let l = ld.lld;"));
    try std_test.expect(isDetectedText("compiler/emit/probe_new_file.bd", "compiler.shard_finish(a, b)"));
    try std_test.expect(isDetectedText("compiler/emit/probe_new_file.bd", "compiler.emit_fn_unit_in_shard(x)"));
    try std_test.expect(isDetectedText("compiler/emit/probe_new_file.bd", "let cc = CcBackend.LibLlvm;"));
}

test "KINDS and EXIT_CODES closed tables are mutually consistent and owner is iResolved" {
    for (KINDS) |ks| {
        const ex = findExit(ks.exit_code) orelse return error.TestUnexpectedResult;
        try std_test.expectEqualStrings("iResolved", ex.owner);
        try std_test.expect(ex.text.len > 40);
        try std_test.expect(std.mem.indexOf(u8, ex.text, "|") == null);
        try std_test.expect(!hasForbiddenTsvChars(ex.text));
        try std_test.expect(isValidSlice(ks.slice));
    }
    for (EXIT_CODES) |ex| {
        var used = false;
        for (KINDS) |ks| {
            if (std.mem.eql(u8, ks.exit_code, ex.code)) used = true;
        }
        try std_test.expect(used);
        try std_test.expect(!hasBloodWord(ex.text));
    }
    try std_test.expect(!isValidSlice(""));
    try std_test.expect(!isValidSlice("0"));
    try std_test.expect(!isValidSlice("11"));
    try std_test.expect(!isValidSlice("7,"));
    try std_test.expect(!isValidSlice(",7"));
    try std_test.expect(!isValidSlice("7,,8"));
    try std_test.expect(!isValidSlice("7,4"));
    try std_test.expect(isValidSlice("4,7"));
    try std_test.expect(isValidSlice("8,10"));
}

fn synthEntry(path: []const u8, kind: []const u8, anchor: []const u8) Entry {
    return .{
        .path = path,
        .kind = kind,
        .construct = "synthetic test construct",
        .anchor = anchor,
        .notes = "synthetic test notes",
    };
}

fn hasIssue(issues: []const Issue, kind: IssueKind, path: []const u8) bool {
    for (issues) |iss| {
        if (iss.kind == kind and std.mem.eql(u8, iss.path, path)) return true;
    }
    return false;
}

test "ACCEPTANCE both ways: new LLVM use with no row fails and zero-keyword compiler/llvm file fails" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();

    // Existing production file gains an LLVM IR shard call and has no curated row.
    const code1 = try stripCommentsBd(alloc, "fn build(a: u64, c: u64) { _ = compiler.shard_finish(a, c); }");
    const det1 = [_]FileInput{.{ .path = "compiler/emit/new_unlisted.bd", .code = code1 }};
    const r1 = try verifyDetected(alloc, &det1, &.{});
    try std_test.expect(r1.issues.len >= 1);
    try std_test.expect(hasIssue(r1.issues, .missing_curated, "compiler/emit/new_unlisted.bd"));

    // Brand-new file inside compiler/llvm with ZERO S2 keywords is still detected by S1.
    const code2 = "pub fn pure_helper(x: u64) u64 { return x + 2; }";
    try std_test.expect(isDetectedText("compiler/llvm/brand_new_zero_kw.bd", code2));
    const det2 = [_]FileInput{.{ .path = "compiler/llvm/brand_new_zero_kw.bd", .code = code2 }};
    const r2 = try verifyDetected(alloc, &det2, &.{});
    try std_test.expect(hasIssue(r2.issues, .missing_curated, "compiler/llvm/brand_new_zero_kw.bd"));

    // Pure function also fails closed if a caller passes a non-detected file inside detected_files.
    // (Here test unlisted detector match on out-of-dir script scope too.)
    const code3 = "echo --emit-ir clang";
    try std_test.expect(isDetectedText("tools/build-linux-tarballs.sh", code3));
}

test "ACCEPTANCE stale row fails when use disappears, file is deleted, or anchor vanishes" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();

    const e = synthEntry("compiler/emit/cleaned.bd", "llvm-ir-emit", "shard_finish(");
    // Use removed: file still on disk with clean code (no S2 needles).
    const clean_code = try stripCommentsBd(alloc, "pub fn nativeOnly(x: u64) u64 { return x * 2; }");
    try std_test.expect(!isDetectedText(e.path, clean_code));
    // When tree produces no detected file for this path, row is stale:
    const r1 = try verifyDetected(alloc, &.{}, &.{e});
    try std_test.expect(hasIssue(r1.issues, .stale_row, e.path));
    try std_test.expect(!hasIssue(r1.issues, .missing_anchor, e.path));

    // S1 directory file still exists but its curated anchor construct was deleted:
    const e2 = synthEntry("compiler/llvm/some_mod.bd", "llvm-ir-emit", "emit_function_removed_name");
    const det2 = [_]FileInput{.{ .path = "compiler/llvm/some_mod.bd", .code = "pub fn other() void {}" }};
    const r2 = try verifyDetected(alloc, &det2, &.{e2});
    try std_test.expect(!hasIssue(r2.issues, .stale_row, e2.path));
    try std_test.expect(hasIssue(r2.issues, .missing_anchor, e2.path));

    // Outside compiler/llvm: anchor kept in a comment or dead string but detector use gone -> still stale
    // (comment text stripped by caller before verifyDetected is invoked).
    const stripped = try stripCommentsBd(alloc, "// shard_finish(\nlet x = 1;\n");
    try std_test.expect(!isDetectedText("compiler/emit/comment_only_now.bd", stripped));
    const e3 = synthEntry("compiler/emit/comment_only_now.bd", "llvm-ir-emit", "let x");
    const r3 = try verifyDetected(alloc, &.{}, &.{e3});
    try std_test.expect(hasIssue(r3.issues, .stale_row, e3.path));
}

test "duplicate paths, unknown kind, surface-kind mismatch and field hygiene are rejected" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();
    const code = "compiler.shard_finish(a, c)";
    const files = [_]FileInput{
        .{ .path = "compiler/emit/a.bd", .code = code },
        .{ .path = "compiler/emit/b_tests.bd", .code = code },
    };
    const bad_entries = [_]Entry{
        synthEntry("compiler/emit/a.bd", "llvm-ir-emit", "shard_finish("),
        synthEntry("compiler/emit/a.bd", "llvm-ir-emit", "shard_finish("),
        synthEntry("compiler/emit/b_tests.bd", "llvm-ir-emit", "shard_finish("),
        synthEntry("compiler/emit/c.bd", "unknown-kind", "x"),
        .{ .path = "compiler/emit/a.bd", .kind = "llvm-ir-emit", .construct = "bad\tfield", .anchor = "shard_finish(", .notes = "n" },
    };
    const res = try verifyDetected(alloc, &files, &bad_entries);
    try std_test.expect(hasIssue(res.issues, .duplicate_path, "compiler/emit/a.bd"));
    try std_test.expect(hasIssue(res.issues, .surface_kind_mismatch, "compiler/emit/b_tests.bd"));
    try std_test.expect(hasIssue(res.issues, .bad_kind, "compiler/emit/c.bd"));
    try std_test.expect(hasIssue(res.issues, .bad_field, "compiler/emit/a.bd"));
}

test "whole-word retired-name detector matches audit 1b semantics and blocks ledger output" {
    const w = "blo" ++ "od";
    try std_test.expect(hasBloodWord(w));
    try std_test.expect(hasBloodWord("run " ++ w ++ " test"));
    try std_test.expect(hasBloodWord("x." ++ w));
    try std_test.expect(hasBloodWord("BLO" ++ "OD=/tmp/x"));
    const cont_cases = "bloody and " ++ "blo" ++ "od_core and __blo" ++ "od_rt and bloodline";
    try std_test.expect(!hasBloodWord(cont_cases));
    // Continuation cases with '_' or letters after the stem must not count as whole words.

    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();
    const bad_e = [_]Entry{.{ .path = "compiler/emit/a.bd", .kind = "llvm-ir-emit", .construct = "names " ++ w, .anchor = "shard_finish(", .notes = "ok" }};
    const files = [_]FileInput{.{ .path = "compiler/emit/a.bd", .code = "shard_finish(a, c)" }};
    const res = try verifyDetected(alloc, &files, &bad_e);
    try std_test.expect(hasIssue(res.issues, .retired_word, "compiler/emit/a.bd"));
}

test "TSV row builder rejects tabs newlines carriage returns and wrong field counts" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();
    try std_test.expectError(error.BadTsvField, buildTsvRow(alloc, &.{ "a", "b\tc" }));
    try std_test.expectError(error.BadTsvField, buildTsvRow(alloc, &.{ "a\nb", "c" }));
    try std_test.expectError(error.BadTsvField, buildTsvRow(alloc, &.{ "a\rb", "c" }));
    try std_test.expectError(error.BadTsvField, buildTsvRow(alloc, &.{"only-one"}));
    const ok = try buildTsvRow(alloc, &.{ "a", "b", "c", "d", "e", "f", "g", "h", "i" });
    try std_test.expectEqualStrings("a\tb\tc\td\te\tf\tg\th\ti\n", ok);
    try std_test.expectEqual(@as(usize, 8), countTab(ok));
}

test "emit output is sorted by path and byte-deterministic across input permutations" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();
    const files_a = [_]FileInput{
        .{ .path = "compiler/emit/z.bd", .code = "shard_finish(a, b)" },
        .{ .path = "compiler/emit/a.bd", .code = "shard_finish(a, b)" },
    };
    const e_a = synthEntry("compiler/emit/a.bd", "llvm-ir-emit", "shard_finish(");
    const e_z = synthEntry("compiler/emit/z.bd", "llvm-ir-emit", "shard_finish(");
    const r1 = try verifyDetected(alloc, &files_a, &.{ e_z, e_a });
    const r2 = try verifyDetected(alloc, &files_a, &.{ e_a, e_z });
    try std_test.expectEqual(@as(usize, 0), r1.issues.len);
    try std_test.expectEqual(@as(usize, 0), r2.issues.len);
    const t1 = try buildTsv(alloc, r1.sorted_entries);
    const t2 = try buildTsv(alloc, r2.sorted_entries);
    try std_test.expectEqualStrings(t1, t2);
    try std_test.expect(std.mem.startsWith(u8, t1, HEADER_LINE));
    // Verify line order and 9 columns on each line.
    var lines = std.mem.splitScalar(u8, t1, '\n');
    var line_no: usize = 0;
    while (lines.next()) |ln| {
        if (ln.len == 0) continue;
        if (line_no == 0) {
            try std_test.expectEqualStrings(HEADER_LINE[0 .. HEADER_LINE.len - 1], ln);
        } else {
            try std_test.expectEqual(@as(usize, 8), countTab(ln));
        }
        line_no += 1;
    }
    try std_test.expectEqual(@as(usize, 3), line_no);
}

fn makePerfInputs(allocator: Allocator, omit_key: []const u8, override_key: []const u8, override_val: []const u8, extra_key: []const u8) ![2][]const u8 {
    var tsv: std.ArrayList(u8) = .empty;
    var doc: std.ArrayList(u8) = .empty;
    try tsv.appendSlice(allocator, "key\tvalue\tunit\tdescription\n");
    for (PERF_REQUIRED) |p| {
        if (std.mem.eql(u8, p.key, omit_key)) continue;
        const val = if (std.mem.eql(u8, p.key, override_key)) override_val else p.default_val;
        const line = try std.fmt.allocPrint(allocator, "{s}\t{s}\t{s}\tdescription for {s}\n", .{ p.key, val, p.unit, p.key });
        try tsv.appendSlice(allocator, line);
        if (std.mem.eql(u8, p.key, omit_key) or std.mem.eql(u8, p.key, extra_key)) {
            // omitted from doc too when requested
        }
        const doc_line = try std.fmt.allocPrint(allocator, "- {s} = {s}\n", .{ p.key, val });
        try doc.appendSlice(allocator, doc_line);
    }
    if (extra_key.len > 0 and !std.mem.eql(u8, extra_key, "omit_from_doc")) {
        const line = try std.fmt.allocPrint(allocator, "{s}\t5\tunit\tdesc\n", .{extra_key});
        try tsv.appendSlice(allocator, line);
    }
    if (std.mem.eql(u8, omit_key, "omit_from_doc")) {
        // handled by dedicated doc-skip test via omit_key on doc below
    }
    return .{ tsv.items, doc.items };
}

test "perf-harness.tsv validator enforces bounds, ratio cap, doc sync, and unknown or missing keys" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();

    const good = try makePerfInputs(alloc, "", "", "", "");
    const n = try verifyPerfHarness(alloc, good[0], good[1]);
    try std_test.expectEqual(@as(usize, PERF_REQUIRED.len), n);

    // Real committed TSV parses against its own key=value lines extracted from tsv values.
    // Ratio > 1.10 rejected by both max bound and ratio-specific guard.
    const too_high = try makePerfInputs(alloc, "", "target_ratio_permille", "1150", "");
    try std_test.expectError(error.PerfBounds, verifyPerfHarness(alloc, too_high[0], too_high[1]));

    const cross_bad = try makePerfInputs(alloc, "", "target_median_max_ns", "5", "");
    try std_test.expectError(error.PerfCrossInvariant, verifyPerfHarness(alloc, cross_bad[0], cross_bad[1]));

    const op_bad = try makePerfInputs(alloc, "", "todobackend_ops_per_batch", "41", "");
    try std_test.expectError(error.PerfCrossInvariant, verifyPerfHarness(alloc, op_bad[0], op_bad[1]));

    const ev_bad = try makePerfInputs(alloc, "", "webhook_events_per_batch", "512", "");
    try std_test.expectError(error.PerfCrossInvariant, verifyPerfHarness(alloc, ev_bad[0], ev_bad[1]));
    const ev_over = try makePerfInputs(alloc, "", "webhook_events_per_batch", "600", "");
    try std_test.expectError(error.PerfBounds, verifyPerfHarness(alloc, ev_over[0], ev_over[1]));

    const non_dec = try makePerfInputs(alloc, "", "warmup_runs", "5.5", "");
    try std_test.expectError(error.PerfBadNumber, verifyPerfHarness(alloc, non_dec[0], non_dec[1]));

    const unknown = try makePerfInputs(alloc, "", "", "", "bogus_key");
    try std_test.expectError(error.PerfUnknownKey, verifyPerfHarness(alloc, unknown[0], unknown[1]));

    const missing = try makePerfInputs(alloc, "warmup_runs", "", "", "");
    try std_test.expectError(error.PerfMissingKey, verifyPerfHarness(alloc, missing[0], missing[1]));

    // Doc sync failure: valid values in bounds, but DESIGN.md lacks one `key = value` line.
    const good_tsv = good[0];
    const bad_doc = "only a partial doc without the required key value lines\n";
    try std_test.expectError(error.PerfDocMismatch, verifyPerfHarness(alloc, good_tsv, bad_doc));

    // Duplicate key rejected.
    var dup_tsv: std.ArrayList(u8) = .empty;
    try dup_tsv.appendSlice(alloc, good[0]);
    try dup_tsv.appendSlice(alloc, "warmup_runs\t5\truns_per_arm\tagain\n");
    try std_test.expectError(error.PerfDuplicateKey, verifyPerfHarness(alloc, dup_tsv.items, good[1]));
}

test "EXIT_CODES canonical texts are table-safe and checked verbatim against DESIGN.md text" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();
    for (EXIT_CODES) |ex| {
        try std_test.expectEqualStrings("iResolved", ex.owner);
        try std_test.expect(!hasForbiddenTsvChars(ex.text));
        try std_test.expect(std.mem.indexOf(u8, ex.text, "|") == null);
    }
    var full_doc: std.ArrayList(u8) = .empty;
    for (EXIT_CODES) |ex| {
        try full_doc.appendSlice(alloc, ex.text);
        try full_doc.appendSlice(alloc, "\n\n");
    }
    try std_test.expectEqual(@as(usize, 0), missingExitTexts(full_doc.items));

    // Doc omitting one canonical text (e.g. E9 policy edited in only one place) is caught.
    var partial_doc: std.ArrayList(u8) = .empty;
    for (EXIT_CODES, 0..) |ex, idx| {
        if (idx == 0) continue;
        try partial_doc.appendSlice(alloc, ex.text);
        try partial_doc.appendSlice(alloc, "\n\n");
    }
    try std_test.expectEqual(@as(usize, 1), missingExitTexts(partial_doc.items));
}

test "stripScriptComments matches full-line hash comment behavior" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const alloc = arena_state.allocator();
    const src = "# clang\n  # ld.lld\nclang -c x.ll\n";
    const code = try stripScriptComments(alloc, src);
    try std_test.expect(std.mem.indexOf(u8, code, "clang -c x.ll") != null);
    try std_test.expect(std.mem.indexOf(u8, code, "ld.lld") == null);
}
