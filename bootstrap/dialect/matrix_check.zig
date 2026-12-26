//! dialect-matrix — W5 bootstrap dialect feature matrix checker (D8, D9, D16).
//!
//! Usage (CI only for `zig run` and `zig test`; local `zig fmt` only):
//!   zig test bootstrap/dialect/matrix_check.zig
//!   zig run bootstrap/dialect/matrix_check.zig -- check --root .
//!
//! Pure functions (`validate` and all helpers below it) perform no file or process I/O:
//! every input TSV, SPEC.md text, and the optional `interp_test.bd` delta text are passed
//! in as byte slices. Expected validation failures are appended to `ctx.issues` and
//! reported cleanly by `check` with exit status 1 (never a Zig error trace). Unit tests
//! call `validate` with in-memory synthetic fixtures only.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

const OWNER: []const u8 = "iResolved";
const MATRIX_HEADER: []const u8 = "id\tcategory\tw1_ref\tdecision\tphase3_slice\towner\tnote";
const AST_KINDS_HEADER: []const u8 = "category\tkind\tcount";
const ATTRIBUTES_HEADER: []const u8 = "attr_path\tattr_count";
const FAMILIES_HEADER: []const u8 = "family\tattr_arg_count\tstub_count\ttotal\tattr_files\tlast_segment\tcanonical_family";
const FFI_HEADER: []const u8 = "key\tcount";
const INTRINSICS_HEADER: []const u8 = "intrinsic_name\tdecl_count\tin_registry";

const CATEGORIES = [_][]const u8{
    "packages_batches",
    "modules",
    "generics_traits_impls",
    "derive_expansion",
    "comptime",
    "ownership_regions",
    "effects_needs_provide",
    "layers_bundles",
    "extern_service",
    "failures",
    "closures",
    "c_ffi_abi",
    "intrinsics",
    "inline_asm",
    "runtime_entry",
    "core_syntax",
};

const FORBIDDEN_EXCLUDE_ATTR_REFS = [_][]const u8{
    "attr:indirect",
    "attr:c_symbol",
    "attr:objc",
    "attr:objc_super",
    "attr:objc_class",
    "attr:objc_block",
    "attr:ptr",
};

const EXPECTED_FFI_KEYS = [_][]const u8{
    "ffi:c_symbol",
    "ffi:indirect",
    "ffi:nonshareable_extern_services",
    "ffi:objc",
    "ffi:plain",
    "ffi:ptr_param_ops",
    "ffi:shareable_extern_services",
    "ffi:variadic",
};

// Exhaustive parser enum variant lists from compiler/syntax/surface.bd (and W1 astscan.bd).
// Used to prove that `ast-kinds.tsv` is the complete 90-variant surface before any
// `ast-no-kind:` absence proof is accepted.
const EXPECTED_ITEM_KINDS = [_][]const u8{
    "Fn",     "Struct", "Enum",        "Const", "Test",    "Sig", "Trait", "Service", "Layer", "LayerLet",
    "Bundle", "Impl",   "DerivedImpl", "Alias", "Cleanup",
};
const EXPECTED_EXPR_KINDS = [_][]const u8{
    "Lit",        "Format",        "TaggedFormat", "Path",      "Pinned",      "Unary",       "Binary",      "Field",
    "Call",       "DotCall",       "Index",        "ByteSlice", "Is",          "Closure",     "Provide",     "Applied",
    "Return",     "Hole",          "Quote",        "Splice",    "SpliceList",  "QuoteRecord", "SpliceField", "ImplicitVariant",
    "QuoteMatch", "TryResult",     "LetPat",       "Construct", "Propagate",   "Fail",        "Default",     "Assign",
    "List",       "Comprehension", "Repeat",       "Tuple",     "Let",         "Block",       "If",          "Match",
    "Try",        "For",           "TailLoop",     "While",     "Recur",       "Break",       "Assert",      "Defer",
    "Scope",      "All",           "Race",         "Fork",      "WithTimeout", "Errdefer",    "Move",
};
const EXPECTED_TYPE_KINDS = [_][]const u8{
    "Unit", "Path", "Slice", "Buf", "Array", "Tuple", "Fn", "Closure", "Simd", "View", "Splice", "Any",
};
const EXPECTED_PAT_KINDS = [_][]const u8{
    "Wildcard", "Name", "Lit", "Variant", "Tuple", "Or", "Splice", "QuoteVariant",
};

const Decision = enum { implement, pre_expand, rewrite, exclude };

fn decisionText(d: Decision) []const u8 {
    return switch (d) {
        .implement => "implement",
        .pre_expand => "pre-expand",
        .rewrite => "rewrite",
        .exclude => "exclude",
    };
}

fn parseDecision(s: []const u8) ?Decision {
    if (eq(s, "implement")) return .implement;
    if (eq(s, "pre-expand")) return .pre_expand;
    if (eq(s, "rewrite")) return .rewrite;
    if (eq(s, "exclude")) return .exclude;
    return null;
}

const MatrixRow = struct {
    line_no: usize,
    id: []const u8,
    category: []const u8,
    w1_ref: []const u8,
    decision: Decision,
    slice: u8,
    owner: []const u8,
    note: []const u8,
    count: u64 = 0,
    ref_valid: bool = false,
};

const KindEntry = struct { category: []const u8, kind: []const u8, count: u64 };
const AttrEntry = struct { path: []const u8, count: u64 };
const FamilyEntry = struct { family: []const u8, arg_count: u64, stub_count: u64, total: u64, canonical: []const u8 };
const FfiEntry = struct { key: []const u8, count: u64 };
const IntrinsicEntry = struct { name: []const u8, decls: u64, in_registry: u64 };

const ClosureTable = struct {
    header: []const []const u8 = &.{},
    metric_sums: []u64 = &.{}, // indexed by header index (0..2 are non-numeric meta columns)
    module_rows: usize = 0,
    manifest_rows: usize = 0,
};

const Inputs = struct {
    matrix_tsv: []const u8,
    ast_kinds_tsv: []const u8,
    attributes_tsv: []const u8,
    derive_families_tsv: []const u8,
    ffi_kinds_tsv: []const u8,
    intrinsics_tsv: []const u8,
    closure_tsv: []const u8,
    spec_md: ?[]const u8 = null,
    interp_test_bd: ?[]const u8 = null,
    strict_w1_shape: bool = false,
};

const CategoryCount = struct {
    category: []const u8,
    implement: usize = 0,
    pre_expand: usize = 0,
    rewrite: usize = 0,
    exclude: usize = 0,
    total: usize = 0,
};

const Summary = struct {
    matrix_rows: usize = 0,
    implement: usize = 0,
    pre_expand: usize = 0,
    rewrite: usize = 0,
    exclude: usize = 0,
    ast_kinds_nonzero_covered: usize = 0,
    ast_kinds_nonzero_total: usize = 0,
    ast_kinds_total_rows: usize = 0,
    attr_nonzero_covered: usize = 0,
    attr_nonzero_total: usize = 0,
    attr_total_rows: usize = 0,
    families_covered: usize = 0,
    families_total: usize = 0,
    intrinsics_covered: usize = 0,
    intrinsics_total: usize = 0,
    intrinsic_decl_sum: u64 = 0,
    ffi_covered: usize = 0,
    ffi_total: usize = 0,
    covered_nonzero_constructs: usize = 0,
    cross_checks_run: usize = 0,
    interp_words_checked: usize = 0,
    closure_module_rows: usize = 0,
    closure_manifest_rows: usize = 0,
    by_category: [16]CategoryCount,
};

const Outcome = struct {
    summary: Summary,
    issues: []const []const u8,
};

const Ctx = struct {
    arena: Allocator,
    issues: std.ArrayList([]const u8) = .empty,

    fn fail(self: *Ctx, comptime fmt: []const u8, args: anytype) !void {
        const msg = try std.fmt.allocPrint(self.arena, fmt, args);
        try self.issues.append(self.arena, msg);
    }
};

fn defaultCategoryCounts() [16]CategoryCount {
    var out: [16]CategoryCount = undefined;
    for (CATEGORIES, 0..) |name, idx| {
        out[idx] = .{ .category = name };
    }
    return out;
}

fn eq(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b);
}

fn hasPrefix(s: []const u8, prefix: []const u8) bool {
    return std.mem.startsWith(u8, s, prefix);
}

fn hasSuffix(s: []const u8, suffix: []const u8) bool {
    return std.mem.endsWith(u8, s, suffix);
}

fn isDigit(c: u8) bool {
    return c >= '0' and c <= '9';
}

fn isWordByte(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or isDigit(c) or c == '_';
}

fn parseU64Strict(s: []const u8) ?u64 {
    if (s.len == 0) return null;
    for (s) |c| {
        if (!isDigit(c)) return null;
    }
    if (s.len > 1 and s[0] == '0') return null;
    return std.fmt.parseInt(u64, s, 10) catch null;
}

fn parseSliceNumber(s: []const u8) ?u8 {
    if (s.len == 0) return null;
    for (s) |c| {
        if (!isDigit(c)) return null;
    }
    if (s.len > 1 and s[0] == '0') return null;
    const v = std.fmt.parseInt(u16, s, 10) catch return null;
    if (v < 1 or v > 10) return null;
    return @intCast(v);
}

fn hasCleanTokenChars(s: []const u8) bool {
    if (s.len == 0) return false;
    for (s) |c| {
        if (c <= 0x20 or c == 0x7f) return false;
    }
    return true;
}

fn isInList(s: []const u8, list: []const []const u8) bool {
    for (list) |x| {
        if (eq(s, x)) return true;
    }
    return false;
}

fn isKindCategory(s: []const u8) bool {
    return eq(s, "item") or eq(s, "expr") or eq(s, "type") or eq(s, "pat");
}

/// Split LF-delimited TSV text into lines. Rejects CR bytes, missing final LF, and blank lines.
fn splitTsvLines(ctx: *Ctx, label: []const u8, text: []const u8) ![]const []const u8 {
    if (std.mem.indexOfScalar(u8, text, '\r') != null) {
        try ctx.fail("{s}: contains CR byte (only LF line endings are allowed)", .{label});
    }
    if (text.len == 0) {
        try ctx.fail("{s}: file is empty (expected header line)", .{label});
        return &.{};
    }
    if (!hasSuffix(text, "\n")) {
        try ctx.fail("{s}: missing final LF newline", .{label});
    }
    var lines: std.ArrayList([]const u8) = .empty;
    var start: usize = 0;
    var line_no: usize = 1;
    while (start < text.len) : (line_no += 1) {
        const nl = std.mem.indexOfScalarPos(u8, text, start, '\n') orelse text.len;
        const line = text[start..nl];
        if (line.len == 0) {
            try ctx.fail("{s}: blank line at line {d} (no blank lines allowed)", .{ label, line_no });
        } else {
            try lines.append(ctx.arena, line);
        }
        start = nl + 1;
    }
    return lines.items;
}

fn splitTabs(ctx: *Ctx, line: []const u8) ![]const []const u8 {
    var it = std.mem.splitScalar(u8, line, '\t');
    var out: std.ArrayList([]const u8) = .empty;
    while (it.next()) |f| {
        try out.append(ctx.arena, f);
    }
    return out.items;
}

fn checkHeader(ctx: *Ctx, label: []const u8, lines: []const []const u8, expected: []const u8) bool {
    if (lines.len == 0) return false;
    if (!eq(lines[0], expected)) {
        ctx.fail("{s}: header mismatch: expected '{s}', got '{s}'", .{ label, expected, lines[0] }) catch return false;
        return false;
    }
    return true;
}

fn countWholeWord(text: []const u8, word: []const u8) usize {
    if (word.len == 0 or text.len < word.len) return 0;
    var n: usize = 0;
    var i: usize = 0;
    while (i + word.len <= text.len) : (i += 1) {
        if (!std.mem.eql(u8, text[i .. i + word.len], word)) continue;
        const before_ok = i == 0 or !isWordByte(text[i - 1]);
        const after_idx = i + word.len;
        const after_ok = after_idx >= text.len or !isWordByte(text[after_idx]);
        if (before_ok and after_ok) n += 1;
    }
    return n;
}

fn countSubstring(text: []const u8, needle: []const u8) usize {
    if (needle.len == 0) return 0;
    var n: usize = 0;
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, text, pos, needle)) |idx| {
        n += 1;
        pos = idx + needle.len;
    }
    return n;
}

/// True when `## <num>.` or `## <num> ` appears at the start of a line in SPEC.md.
fn specHasSection(spec_md: []const u8, num: u32) bool {
    var it = std.mem.splitScalar(u8, spec_md, '\n');
    while (it.next()) |line| {
        if (!hasPrefix(line, "## ")) continue;
        const rest = line[3..];
        var j: usize = 0;
        while (j < rest.len and isDigit(rest[j])) : (j += 1) {}
        if (j == 0) continue;
        if (j < rest.len and rest[j] != '.' and rest[j] != ' ') continue;
        const parsed = std.fmt.parseInt(u32, rest[0..j], 10) catch continue;
        if (parsed == num) return true;
    }
    return false;
}

/// Validates `SPEC §<N>` citations in `note` and (when `spec_md` provided) that section N exists.
fn checkNoteSpecRef(ctx: *Ctx, row_id: []const u8, note: []const u8, spec_md: ?[]const u8) !void {
    if (note.len == 0 or std.mem.trim(u8, note, " ").len != note.len) {
        try ctx.fail("row '{s}': note must be non-empty with no leading/trailing space", .{row_id});
    }
    const marker = "SPEC §";
    var found: usize = 0;
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, note, pos, marker)) |idx| {
        const start = idx + marker.len;
        var end = start;
        while (end < note.len and isDigit(note[end])) : (end += 1) {}
        if (end == start) {
            try ctx.fail("row '{s}': malformed SPEC citation after 'SPEC §' in note", .{row_id});
            pos = end;
            continue;
        }
        const sec_num = std.fmt.parseInt(u32, note[start..end], 10) catch 0;
        found += 1;
        if (spec_md) |doc| {
            if (sec_num == 0 or !specHasSection(doc, sec_num)) {
                try ctx.fail("row '{s}': note cites SPEC §{d} but SPEC.md has no top-level '## {d}.' section", .{ row_id, sec_num, sec_num });
            }
        }
        pos = end;
    }
    if (found == 0) {
        try ctx.fail("row '{s}': note must cross-reference SPEC with 'SPEC §<n>'", .{row_id});
    }
}

fn findKind(kinds: []const KindEntry, category: []const u8, kind: []const u8) ?u64 {
    for (kinds) |k| {
        if (eq(k.category, category) and eq(k.kind, kind)) return k.count;
    }
    return null;
}

fn hasKindRow(kinds: []const KindEntry, category: []const u8, kind: []const u8) bool {
    return findKind(kinds, category, kind) != null;
}

fn findAttr(attrs: []const AttrEntry, path: []const u8) ?u64 {
    for (attrs) |a| {
        if (eq(a.path, path)) return a.count;
    }
    return null;
}

fn findFamily(fams: []const FamilyEntry, family: []const u8) ?FamilyEntry {
    for (fams) |f| {
        if (eq(f.family, family)) return f;
    }
    return null;
}

fn findFfi(ffis: []const FfiEntry, key: []const u8) ?u64 {
    for (ffis) |f| {
        if (eq(f.key, key)) return f.count;
    }
    return null;
}

fn findIntrinsic(intrs: []const IntrinsicEntry, name: []const u8) ?u64 {
    for (intrs) |i| {
        if (eq(i.name, name)) return i.decls;
    }
    return null;
}

fn closureMetric(closure: ClosureTable, col: []const u8) ?u64 {
    for (closure.header, 0..) |h, idx| {
        if (idx < 3) continue;
        if (eq(h, col)) return closure.metric_sums[idx];
    }
    return null;
}

fn parseAstKinds(ctx: *Ctx, text: []const u8) ![]const KindEntry {
    const lines = try splitTsvLines(ctx, "ast-kinds.tsv", text);
    _ = checkHeader(ctx, "ast-kinds.tsv", lines, AST_KINDS_HEADER);
    var out: std.ArrayList(KindEntry) = .empty;
    var i: usize = 1;
    while (i < lines.len) : (i += 1) {
        const fields = try splitTabs(ctx, lines[i]);
        if (fields.len != 3) {
            try ctx.fail("ast-kinds.tsv line {d}: expected 3 fields, got {d}", .{ i + 1, fields.len });
            continue;
        }
        const c = fields[0];
        const k = fields[1];
        if (!isKindCategory(c)) {
            try ctx.fail("ast-kinds.tsv line {d}: invalid category '{s}'", .{ i + 1, c });
            continue;
        }
        if (k.len == 0) {
            try ctx.fail("ast-kinds.tsv line {d}: empty kind", .{i + 1});
            continue;
        }
        const cnt = parseU64Strict(fields[2]) orelse {
            try ctx.fail("ast-kinds.tsv line {d}: invalid u64 count '{s}'", .{ i + 1, fields[2] });
            continue;
        };
        if (hasKindRow(out.items, c, k)) {
            try ctx.fail("ast-kinds.tsv line {d}: duplicate (category, kind) ({s}, {s})", .{ i + 1, c, k });
            continue;
        }
        try out.append(ctx.arena, .{ .category = c, .kind = k, .count = cnt });
    }
    return out.items;
}

fn parseAttributes(ctx: *Ctx, text: []const u8) ![]const AttrEntry {
    const lines = try splitTsvLines(ctx, "attributes.tsv", text);
    _ = checkHeader(ctx, "attributes.tsv", lines, ATTRIBUTES_HEADER);
    var out: std.ArrayList(AttrEntry) = .empty;
    var i: usize = 1;
    while (i < lines.len) : (i += 1) {
        const fields = try splitTabs(ctx, lines[i]);
        if (fields.len != 2) {
            try ctx.fail("attributes.tsv line {d}: expected 2 fields, got {d}", .{ i + 1, fields.len });
            continue;
        }
        if (fields[0].len == 0) {
            try ctx.fail("attributes.tsv line {d}: empty attr_path", .{i + 1});
            continue;
        }
        const cnt = parseU64Strict(fields[1]) orelse {
            try ctx.fail("attributes.tsv line {d}: invalid u64 attr_count '{s}'", .{ i + 1, fields[1] });
            continue;
        };
        if (findAttr(out.items, fields[0]) != null) {
            try ctx.fail("attributes.tsv line {d}: duplicate attr_path '{s}'", .{ i + 1, fields[0] });
            continue;
        }
        try out.append(ctx.arena, .{ .path = fields[0], .count = cnt });
    }
    return out.items;
}

fn parseFamilies(ctx: *Ctx, text: []const u8) ![]const FamilyEntry {
    const lines = try splitTsvLines(ctx, "derive-families.tsv", text);
    _ = checkHeader(ctx, "derive-families.tsv", lines, FAMILIES_HEADER);
    var out: std.ArrayList(FamilyEntry) = .empty;
    var i: usize = 1;
    while (i < lines.len) : (i += 1) {
        const fields = try splitTabs(ctx, lines[i]);
        if (fields.len != 7) {
            try ctx.fail("derive-families.tsv line {d}: expected 7 fields, got {d}", .{ i + 1, fields.len });
            continue;
        }
        if (fields[0].len == 0) {
            try ctx.fail("derive-families.tsv line {d}: empty family", .{i + 1});
            continue;
        }
        const ac = parseU64Strict(fields[1]) orelse {
            try ctx.fail("derive-families.tsv line {d}: invalid attr_arg_count '{s}'", .{ i + 1, fields[1] });
            continue;
        };
        const sc = parseU64Strict(fields[2]) orelse {
            try ctx.fail("derive-families.tsv line {d}: invalid stub_count '{s}'", .{ i + 1, fields[2] });
            continue;
        };
        const tot = parseU64Strict(fields[3]) orelse {
            try ctx.fail("derive-families.tsv line {d}: invalid total '{s}'", .{ i + 1, fields[3] });
            continue;
        };
        _ = parseU64Strict(fields[4]) orelse {
            try ctx.fail("derive-families.tsv line {d}: invalid attr_files '{s}'", .{ i + 1, fields[4] });
            continue;
        };
        if (fields[5].len == 0) {
            try ctx.fail("derive-families.tsv line {d}: empty last_segment", .{i + 1});
        }
        if (fields[6].len == 0) {
            try ctx.fail("derive-families.tsv line {d}: empty canonical_family", .{i + 1});
        }
        const dot_pos = std.mem.lastIndexOfScalar(u8, fields[0], '.');
        const expected_ls = if (dot_pos) |dp| fields[0][dp + 1 ..] else fields[0];
        if (!eq(expected_ls, fields[5])) {
            try ctx.fail("derive-families.tsv line {d}: last_segment '{s}' does not match last dot segment '{s}' of family '{s}'", .{ i + 1, fields[5], expected_ls, fields[0] });
        }
        if (std.math.add(u64, ac, sc)) |sum| {
            if (sum != tot) {
                try ctx.fail("derive-families.tsv line {d} family '{s}': attr_arg_count ({d}) + stub_count ({d}) != total ({d})", .{ i + 1, fields[0], ac, sc, tot });
            }
        } else |_| {
            try ctx.fail("derive-families.tsv line {d} family '{s}': attr_arg_count + stub_count overflow u64", .{ i + 1, fields[0] });
        }
        if (findFamily(out.items, fields[0]) != null) {
            try ctx.fail("derive-families.tsv line {d}: duplicate family '{s}'", .{ i + 1, fields[0] });
            continue;
        }
        try out.append(ctx.arena, .{ .family = fields[0], .arg_count = ac, .stub_count = sc, .total = tot, .canonical = fields[6] });
    }
    return out.items;
}

fn parseFfi(ctx: *Ctx, text: []const u8) ![]const FfiEntry {
    const lines = try splitTsvLines(ctx, "ffi-kinds.tsv", text);
    _ = checkHeader(ctx, "ffi-kinds.tsv", lines, FFI_HEADER);
    var out: std.ArrayList(FfiEntry) = .empty;
    var i: usize = 1;
    while (i < lines.len) : (i += 1) {
        const fields = try splitTabs(ctx, lines[i]);
        if (fields.len != 2) {
            try ctx.fail("ffi-kinds.tsv line {d}: expected 2 fields, got {d}", .{ i + 1, fields.len });
            continue;
        }
        const cnt = parseU64Strict(fields[1]) orelse {
            try ctx.fail("ffi-kinds.tsv line {d}: invalid u64 count '{s}'", .{ i + 1, fields[1] });
            continue;
        };
        if (findFfi(out.items, fields[0]) != null) {
            try ctx.fail("ffi-kinds.tsv line {d}: duplicate key '{s}'", .{ i + 1, fields[0] });
            continue;
        }
        try out.append(ctx.arena, .{ .key = fields[0], .count = cnt });
    }
    return out.items;
}

fn parseIntrinsics(ctx: *Ctx, text: []const u8) ![]const IntrinsicEntry {
    const lines = try splitTsvLines(ctx, "intrinsics.tsv", text);
    _ = checkHeader(ctx, "intrinsics.tsv", lines, INTRINSICS_HEADER);
    var out: std.ArrayList(IntrinsicEntry) = .empty;
    var i: usize = 1;
    while (i < lines.len) : (i += 1) {
        const fields = try splitTabs(ctx, lines[i]);
        if (fields.len != 3) {
            try ctx.fail("intrinsics.tsv line {d}: expected 3 fields, got {d}", .{ i + 1, fields.len });
            continue;
        }
        if (fields[0].len == 0) {
            try ctx.fail("intrinsics.tsv line {d}: empty intrinsic_name", .{i + 1});
            continue;
        }
        const decls = parseU64Strict(fields[1]) orelse {
            try ctx.fail("intrinsics.tsv line {d}: invalid u64 decl_count '{s}'", .{ i + 1, fields[1] });
            continue;
        };
        if (!eq(fields[2], "0") and !eq(fields[2], "1")) {
            try ctx.fail("intrinsics.tsv line {d}: in_registry must be 0 or 1, got '{s}'", .{ i + 1, fields[2] });
            continue;
        }
        const reg: u64 = if (eq(fields[2], "1")) 1 else 0;
        if (findIntrinsic(out.items, fields[0]) != null) {
            try ctx.fail("intrinsics.tsv line {d}: duplicate intrinsic_name '{s}'", .{ i + 1, fields[0] });
            continue;
        }
        try out.append(ctx.arena, .{ .name = fields[0], .decls = decls, .in_registry = reg });
    }
    return out.items;
}

fn parseClosure(ctx: *Ctx, text: []const u8) !ClosureTable {
    const lines = try splitTsvLines(ctx, "closure.tsv", text);
    if (lines.len == 0) return .{};
    const header = try splitTabs(ctx, lines[0]);
    if (header.len < 4 or !eq(header[0], "path") or !eq(header[1], "row_kind") or !eq(header[2], "ns")) {
        try ctx.fail("closure.tsv: header must start with path, row_kind, ns columns (got {d} fields)", .{header.len});
        return .{ .header = header };
    }
    for (header, 0..) |h, idx| {
        if (h.len == 0) try ctx.fail("closure.tsv header: empty column name at index {d}", .{idx});
        var j: usize = 0;
        while (j < idx) : (j += 1) {
            if (eq(header[j], h)) try ctx.fail("closure.tsv header: duplicate column '{s}'", .{h});
        }
    }
    const sums = try ctx.arena.alloc(u64, header.len);
    @memset(sums, 0);
    var table = ClosureTable{ .header = header, .metric_sums = sums };
    var i: usize = 1;
    while (i < lines.len) : (i += 1) {
        const fields = try splitTabs(ctx, lines[i]);
        if (fields.len != header.len) {
            try ctx.fail("closure.tsv line {d}: expected {d} fields, got {d}", .{ i + 1, header.len, fields.len });
            continue;
        }
        if (eq(fields[1], "module")) {
            table.module_rows += 1;
            var c: usize = 3;
            while (c < header.len) : (c += 1) {
                const v = parseU64Strict(fields[c]) orelse {
                    try ctx.fail("closure.tsv line {d} path '{s}': non-numeric u64 metric in column '{s}': '{s}'", .{ i + 1, fields[0], header[c], fields[c] });
                    continue;
                };
                if (std.math.add(u64, sums[c], v)) |next| {
                    sums[c] = next;
                } else |_| {
                    try ctx.fail("closure.tsv column '{s}': module sum overflows u64", .{header[c]});
                }
            }
        } else if (eq(fields[1], "manifest")) {
            table.manifest_rows += 1;
        } else {
            try ctx.fail("closure.tsv line {d}: invalid row_kind '{s}' (expected module or manifest)", .{ i + 1, fields[1] });
        }
    }
    return table;
}

fn parseMatrix(ctx: *Ctx, text: []const u8, closure: ClosureTable, kinds: []const KindEntry, attrs: []const AttrEntry, fams: []const FamilyEntry, ffis: []const FfiEntry, intrs: []const IntrinsicEntry, spec_md: ?[]const u8, summary: *Summary) ![]MatrixRow {
    const lines = try splitTsvLines(ctx, "MATRIX.tsv", text);
    _ = checkHeader(ctx, "MATRIX.tsv", lines, MATRIX_HEADER);
    var rows: std.ArrayList(MatrixRow) = .empty;
    var i: usize = 1;
    while (i < lines.len) : (i += 1) {
        const line_no = i + 1;
        const fields = try splitTabs(ctx, lines[i]);
        if (fields.len != 7) {
            try ctx.fail("MATRIX.tsv line {d}: expected exactly 7 tab-separated fields, got {d}", .{ line_no, fields.len });
            continue;
        }
        const id = fields[0];
        const category = fields[1];
        const w1_ref = fields[2];
        const decision_text = fields[3];
        const slice_text = fields[4];
        const owner = fields[5];
        const note = fields[6];

        if (!hasCleanTokenChars(id)) {
            try ctx.fail("MATRIX.tsv line {d}: id must be non-empty with no whitespace or control characters, got '{s}'", .{ line_no, id });
        } else {
            for (rows.items) |prev| {
                if (eq(prev.id, id)) {
                    try ctx.fail("MATRIX.tsv line {d}: duplicate id '{s}' (first at line {d})", .{ line_no, id, prev.line_no });
                }
            }
            if (rows.items.len > 0 and std.mem.order(u8, rows.items[rows.items.len - 1].id, id) != .lt) {
                try ctx.fail("MATRIX.tsv line {d}: id '{s}' is not strictly byte-ascending after '{s}' (rows must be sorted by id)", .{ line_no, id, rows.items[rows.items.len - 1].id });
            }
        }
        if (!isInList(category, &CATEGORIES)) {
            try ctx.fail("MATRIX.tsv line {d} row '{s}': invalid category '{s}'", .{ line_no, id, category });
        }
        const decision = parseDecision(decision_text) orelse blk: {
            try ctx.fail("MATRIX.tsv line {d} row '{s}': invalid decision '{s}' (expected implement, pre-expand, rewrite, exclude)", .{ line_no, id, decision_text });
            break :blk Decision.implement;
        };
        const slice_num = parseSliceNumber(slice_text) orelse blk: {
            try ctx.fail("MATRIX.tsv line {d} row '{s}': invalid phase3_slice '{s}' (must be decimal integer 1..10 with no leading + or 0)", .{ line_no, id, slice_text });
            break :blk 1;
        };
        if (!eq(owner, OWNER)) {
            try ctx.fail("MATRIX.tsv line {d} row '{s}': owner must be '{s}', got '{s}'", .{ line_no, id, OWNER, owner });
        }
        try checkNoteSpecRef(ctx, if (id.len > 0) id else "<line>", note, spec_md);
        if (!hasCleanTokenChars(w1_ref)) {
            try ctx.fail("MATRIX.tsv line {d} row '{s}': w1_ref must be non-empty with no whitespace", .{ line_no, id });
        }

        var row = MatrixRow{
            .line_no = line_no,
            .id = id,
            .category = category,
            .w1_ref = w1_ref,
            .decision = decision,
            .slice = slice_num,
            .owner = owner,
            .note = note,
        };
        summary.matrix_rows += 1;
        switch (decision) {
            .implement => summary.implement += 1,
            .pre_expand => summary.pre_expand += 1,
            .rewrite => summary.rewrite += 1,
            .exclude => summary.exclude += 1,
        }
        for (&summary.by_category) |*cc| {
            if (eq(cc.category, category)) {
                cc.total += 1;
                switch (decision) {
                    .implement => cc.implement += 1,
                    .pre_expand => cc.pre_expand += 1,
                    .rewrite => cc.rewrite += 1,
                    .exclude => cc.exclude += 1,
                }
            }
        }

        resolveRef(ctx, &row, closure, kinds, attrs, fams, ffis, intrs);
        if (decision == .exclude and row.ref_valid and row.count != 0) {
            try ctx.fail("exclude row '{s}' has w1_ref '{s}' with nonzero count {d} (exclude requires proven count 0)", .{ row.id, row.w1_ref, row.count });
        }
        try rows.append(ctx.arena, row);
    }
    if (summary.matrix_rows == 0) {
        try ctx.fail("MATRIX.tsv has zero data rows", .{});
    }
    if (summary.exclude == 0) {
        try ctx.fail("MATRIX.tsv has zero exclude rows (W5 requires provably absent exclude rows)", .{});
    }
    for (summary.by_category) |cc| {
        if (cc.total == 0) {
            try ctx.fail("MATRIX.tsv category '{s}' has zero rows (all 16 categories must be populated)", .{cc.category});
        }
    }
    return rows.items;
}

fn resolveRef(ctx: *Ctx, row: *MatrixRow, closure: ClosureTable, kinds: []const KindEntry, attrs: []const AttrEntry, fams: []const FamilyEntry, ffis: []const FfiEntry, intrs: []const IntrinsicEntry) void {
    const r = row.w1_ref;
    if (hasPrefix(r, "kind:")) {
        const rest = r["kind:".len..];
        const colon = std.mem.indexOfScalar(u8, rest, ':') orelse {
            ctx.fail("row '{s}': malformed kind ref '{s}' (expected kind:<item|expr|type|pat>:<Kind>)", .{ row.id, r }) catch {};
            return;
        };
        const cat = rest[0..colon];
        const kind = rest[colon + 1 ..];
        if (!isKindCategory(cat) or kind.len == 0 or std.mem.indexOfScalar(u8, kind, ':') != null) {
            ctx.fail("row '{s}': malformed kind ref '{s}' (category must be item/expr/type/pat and kind a single identifier)", .{ row.id, r }) catch {};
            return;
        }
        if (findKind(kinds, cat, kind)) |cnt| {
            row.count = cnt;
            row.ref_valid = true;
        } else {
            ctx.fail("row '{s}': unknown kind ref '{s}' (not present in ast-kinds.tsv)", .{ row.id, r }) catch {};
        }
        return;
    }
    if (hasPrefix(r, "attr:")) {
        const path = r["attr:".len..];
        if (path.len == 0) {
            ctx.fail("row '{s}': empty attr path in '{s}'", .{ row.id, r }) catch {};
            return;
        }
        if (row.decision == .exclude and isInList(r, &FORBIDDEN_EXCLUDE_ATTR_REFS)) {
            ctx.fail("row '{s}': exclude on '{s}' is invalid because the parser folds this binding/param attribute out of attrs into extern_binding/SurfaceSymbol; use an ffi: ref (ffi:indirect, ffi:c_symbol, ffi:objc, ffi:ptr_param_ops) instead", .{ row.id, r }) catch {};
        }
        row.count = findAttr(attrs, path) orelse 0;
        row.ref_valid = true;
        return;
    }
    if (hasPrefix(r, "family:")) {
        const fam = r["family:".len..];
        if (fam.len == 0) {
            ctx.fail("row '{s}': empty family in '{s}'", .{ row.id, r }) catch {};
            return;
        }
        if (findFamily(fams, fam)) |entry| {
            row.count = entry.total;
            row.ref_valid = true;
        } else {
            ctx.fail("row '{s}': unknown family '{s}' (exact raw family spelling not found in derive-families.tsv)", .{ row.id, fam }) catch {};
        }
        return;
    }
    if (hasPrefix(r, "ffi:")) {
        if (findFfi(ffis, r)) |cnt| {
            row.count = cnt;
            row.ref_valid = true;
        } else {
            ctx.fail("row '{s}': unknown ffi key '{s}' (exact key not found in ffi-kinds.tsv)", .{ row.id, r }) catch {};
        }
        return;
    }
    if (hasPrefix(r, "intrinsic:")) {
        const name = r["intrinsic:".len..];
        if (name.len == 0) {
            ctx.fail("row '{s}': empty intrinsic name in '{s}'", .{ row.id, r }) catch {};
            return;
        }
        if (findIntrinsic(intrs, name)) |cnt| {
            row.count = cnt;
            row.ref_valid = true;
        } else {
            ctx.fail("row '{s}': unknown intrinsic '{s}' (intrinsic_name not found in intrinsics.tsv)", .{ row.id, name }) catch {};
        }
        return;
    }
    if (hasPrefix(r, "metric:")) {
        const col = r["metric:".len..];
        if (col.len == 0 or eq(col, "path") or eq(col, "row_kind") or eq(col, "ns")) {
            ctx.fail("row '{s}': invalid metric column '{s}' (path/row_kind/ns are non-numeric)", .{ row.id, col }) catch {};
            return;
        }
        if (closureMetric(closure, col)) |sum| {
            row.count = sum;
            row.ref_valid = true;
        } else {
            ctx.fail("row '{s}': unknown metric column '{s}' in closure.tsv header", .{ row.id, col }) catch {};
        }
        return;
    }
    if (hasPrefix(r, "ast-no-kind:")) {
        const key = r["ast-no-kind:".len..];
        verifyAstNoKind(ctx, row, key, kinds);
        return;
    }
    ctx.fail("row '{s}': unknown or malformed w1_ref '{s}' (allowed prefixes: kind:, attr:, family:, ffi:, intrinsic:, metric:, ast-no-kind:)", .{ row.id, r }) catch {};
}

fn astKindsExhaustive(ctx: *Ctx, kinds: []const KindEntry) bool {
    var ok = true;
    const expected_total = EXPECTED_ITEM_KINDS.len + EXPECTED_EXPR_KINDS.len + EXPECTED_TYPE_KINDS.len + EXPECTED_PAT_KINDS.len;
    if (kinds.len != expected_total) {
        ctx.fail("ast-kinds.tsv must be exhaustive over all {d} variants for ast-no-kind proof, found {d} rows", .{ expected_total, kinds.len }) catch {};
        ok = false;
    }
    const groups = [_]struct { cat: []const u8, names: []const []const u8 }{
        .{ .cat = "item", .names = &EXPECTED_ITEM_KINDS },
        .{ .cat = "expr", .names = &EXPECTED_EXPR_KINDS },
        .{ .cat = "type", .names = &EXPECTED_TYPE_KINDS },
        .{ .cat = "pat", .names = &EXPECTED_PAT_KINDS },
    };
    for (groups) |g| {
        for (g.names) |name| {
            if (!hasKindRow(kinds, g.cat, name)) {
                ctx.fail("ast-kinds.tsv is missing canonical variant {s}:{s}; exhaustive ast-no-kind proof cannot run", .{ g.cat, name }) catch {};
                ok = false;
            }
        }
    }
    // Catch substitutions (same row count 90 but a variant renamed/added).
    for (kinds) |k| {
        const valid = if (eq(k.category, "item"))
            isInList(k.kind, &EXPECTED_ITEM_KINDS)
        else if (eq(k.category, "expr"))
            isInList(k.kind, &EXPECTED_EXPR_KINDS)
        else if (eq(k.category, "type"))
            isInList(k.kind, &EXPECTED_TYPE_KINDS)
        else
            isInList(k.kind, &EXPECTED_PAT_KINDS);
        if (!valid) {
            ctx.fail("ast-kinds.tsv contains non-canonical variant ({s}, {s}) outside the exhaustive enum list", .{ k.category, k.kind }) catch {};
            ok = false;
        }
    }
    return ok;
}

fn verifyAstNoKind(ctx: *Ctx, row: *MatrixRow, key: []const u8, kinds: []const KindEntry) void {
    const forbidden: []const []const u8 = if (eq(key, "asm"))
        &.{ "Asm", "InlineAsm", "AsmBlock", "AsmExpr", "AsmItem" }
    else if (eq(key, "comptime"))
        &.{ "Comptime", "ComptimeBlock", "ComptimeExpr", "ComptimeItem" }
    else if (eq(key, "import"))
        &.{ "Import", "Use", "ImportDecl", "UseDecl" }
    else {
        ctx.fail("row '{s}': unknown ast-no-kind key '{s}' (supported: asm, comptime, import)", .{ row.id, key }) catch {};
        return;
    };
    var ok = astKindsExhaustive(ctx, kinds);
    for (kinds) |k| {
        if (isInList(k.kind, forbidden)) {
            ctx.fail("row '{s}': ast-no-kind:{s} disproven — ast-kinds.tsv contains AST node kind '{s}'", .{ row.id, key, k.kind }) catch {};
            ok = false;
        }
    }
    if (ok) {
        row.count = 0;
        row.ref_valid = true;
    }
}

fn runCoverage(ctx: *Ctx, rows: []const MatrixRow, kinds: []const KindEntry, attrs: []const AttrEntry, fams: []const FamilyEntry, ffis: []const FfiEntry, intrs: []const IntrinsicEntry, summary: *Summary) !void {
    summary.ast_kinds_total_rows = kinds.len;
    summary.attr_total_rows = attrs.len;
    summary.families_total = fams.len;
    summary.intrinsics_total = intrs.len;
    summary.ffi_total = ffis.len;

    for (kinds) |k| {
        if (k.count == 0) continue;
        summary.ast_kinds_nonzero_total += 1;
        const ref = try std.fmt.allocPrint(ctx.arena, "kind:{s}:{s}", .{ k.category, k.kind });
        if (isRefCovered(rows, ref)) {
            summary.ast_kinds_nonzero_covered += 1;
        } else {
            try ctx.fail("coverage rule 1: nonzero AST kind '{s}' (count {d}) has no MATRIX.tsv row with w1_ref = '{s}'", .{ ref, k.count, ref });
        }
    }
    for (attrs) |a| {
        if (a.count == 0) continue;
        summary.attr_nonzero_total += 1;
        const ref = try std.fmt.allocPrint(ctx.arena, "attr:{s}", .{a.path});
        if (isRefCovered(rows, ref)) {
            summary.attr_nonzero_covered += 1;
        } else {
            try ctx.fail("coverage rule 2: nonzero attribute '{s}' (attr_count {d}) has no MATRIX.tsv row with w1_ref = '{s}'", .{ a.path, a.count, ref });
        }
    }
    for (fams) |f| {
        const ref = try std.fmt.allocPrint(ctx.arena, "family:{s}", .{f.family});
        if (isRefCovered(rows, ref)) {
            summary.families_covered += 1;
        } else {
            try ctx.fail("coverage rule 3: derive family '{s}' (total {d}) has no MATRIX.tsv row with w1_ref = '{s}'", .{ f.family, f.total, ref });
        }
    }
    for (intrs) |intr| {
        summary.intrinsic_decl_sum += intr.decls;
        const ref = try std.fmt.allocPrint(ctx.arena, "intrinsic:{s}", .{intr.name});
        if (isRefCovered(rows, ref)) {
            summary.intrinsics_covered += 1;
        } else {
            try ctx.fail("coverage rule 4: intrinsic '{s}' (decl_count {d}) has no MATRIX.tsv row with w1_ref = '{s}'", .{ intr.name, intr.decls, ref });
        }
    }
    for (ffis) |f| {
        if (isRefCovered(rows, f.key)) {
            summary.ffi_covered += 1;
        } else {
            try ctx.fail("coverage rule 5: ffi-kinds key '{s}' (count {d}) has no MATRIX.tsv row with w1_ref = '{s}'", .{ f.key, f.count, f.key });
        }
    }
    summary.covered_nonzero_constructs = summary.ast_kinds_nonzero_covered + summary.attr_nonzero_covered + summary.families_covered + summary.intrinsics_covered + summary.ffi_covered;
}

fn isRefCovered(rows: []const MatrixRow, ref: []const u8) bool {
    for (rows) |r| {
        if (r.ref_valid and eq(r.w1_ref, ref)) return true;
    }
    return false;
}

fn checkEqualMetric(ctx: *Ctx, summary: *Summary, label: []const u8, expected: ?u64, actual: ?u64) !void {
    if (expected) |e| {
        if (actual) |a| {
            summary.cross_checks_run += 1;
            if (e != a) {
                try ctx.fail("cross-check failed for {s}: expected {d}, got {d} (W1 TSV outputs disagree or column misread)", .{ label, e, a });
            }
        }
    }
}

fn runCrossChecks(ctx: *Ctx, summary: *Summary, closure: ClosureTable, kinds: []const KindEntry, attrs: []const AttrEntry, fams: []const FamilyEntry, ffis: []const FfiEntry, intrs: []const IntrinsicEntry, interp_src: ?[]const u8, strict: bool) !void {
    summary.closure_module_rows = closure.module_rows;
    summary.closure_manifest_rows = closure.manifest_rows;

    var item_sum: u64 = 0;
    var expr_sum: u64 = 0;
    var type_sum: u64 = 0;
    var pat_sum: u64 = 0;
    for (kinds) |k| {
        if (eq(k.category, "item")) item_sum += k.count;
        if (eq(k.category, "expr")) expr_sum += k.count;
        if (eq(k.category, "type")) type_sum += k.count;
        if (eq(k.category, "pat")) pat_sum += k.count;
    }
    const items_m = closureMetric(closure, "items");
    const members_m = closureMetric(closure, "members");
    if (items_m != null and members_m != null) {
        try checkEqualMetric(ctx, summary, "ast-kinds item sum vs closure.tsv items+members", item_sum, items_m.? + members_m.?);
    }
    try checkEqualMetric(ctx, summary, "ast-kinds expr sum vs closure.tsv expr_arena_nodes", expr_sum, closureMetric(closure, "expr_arena_nodes"));
    try checkEqualMetric(ctx, summary, "ast-kinds type sum vs closure.tsv type_arena_nodes", type_sum, closureMetric(closure, "type_arena_nodes"));
    try checkEqualMetric(ctx, summary, "ast-kinds pat sum vs closure.tsv pat_arena_nodes", pat_sum, closureMetric(closure, "pat_arena_nodes"));

    var attr_sum: u64 = 0;
    for (attrs) |a| attr_sum += a.count;
    try checkEqualMetric(ctx, summary, "attributes.tsv attr_count sum vs closure.tsv attr_nodes", attr_sum, closureMetric(closure, "attr_nodes"));

    var fam_arg_sum: u64 = 0;
    var fam_stub_sum: u64 = 0;
    for (fams) |f| {
        fam_arg_sum += f.arg_count;
        fam_stub_sum += f.stub_count;
    }
    try checkEqualMetric(ctx, summary, "derive-families attr_arg_count sum vs closure.tsv derive_args", fam_arg_sum, closureMetric(closure, "derive_args"));
    try checkEqualMetric(ctx, summary, "derive-families stub_count sum vs closure.tsv derived_impl_items", fam_stub_sum, closureMetric(closure, "derived_impl_items"));

    var intr_decl_sum: u64 = 0;
    for (intrs) |intr| intr_decl_sum += intr.decls;
    try checkEqualMetric(ctx, summary, "intrinsics.tsv decl_count sum vs closure.tsv intrinsic_decls", intr_decl_sum, closureMetric(closure, "intrinsic_decls"));

    const FfiMetricPair = struct { key: []const u8, metric: []const u8 };
    const ffi_pairs = [_]FfiMetricPair{
        .{ .key = "ffi:plain", .metric = "ffi_plain_ops" },
        .{ .key = "ffi:indirect", .metric = "ffi_indirect_ops" },
        .{ .key = "ffi:c_symbol", .metric = "ffi_c_symbol_ops" },
        .{ .key = "ffi:objc", .metric = "ffi_objc_ops" },
        .{ .key = "ffi:variadic", .metric = "extern_variadic_ops" },
        .{ .key = "ffi:ptr_param_ops", .metric = "extern_ptr_mask_ops" },
        .{ .key = "ffi:shareable_extern_services", .metric = "shareable_extern_services" },
        .{ .key = "ffi:nonshareable_extern_services", .metric = "nonshareable_extern_services" },
    };
    for (ffi_pairs) |p| {
        try checkEqualMetric(ctx, summary, "ffi-kinds vs closure metric", findFfi(ffis, p.key), closureMetric(closure, p.metric));
    }
    const f_plain = findFfi(ffis, "ffi:plain");
    const f_ind = findFfi(ffis, "ffi:indirect");
    const f_csym = findFfi(ffis, "ffi:c_symbol");
    const f_objc = findFfi(ffis, "ffi:objc");
    if (f_plain != null and f_ind != null and f_csym != null and f_objc != null) {
        try checkEqualMetric(ctx, summary, "4 ffi binding buckets sum vs extern_ops", f_plain.? + f_ind.? + f_csym.? + f_objc.?, closureMetric(closure, "extern_ops"));
    }
    const f_sh = findFfi(ffis, "ffi:shareable_extern_services");
    const f_nsh = findFfi(ffis, "ffi:nonshareable_extern_services");
    if (f_sh != null and f_nsh != null) {
        try checkEqualMetric(ctx, summary, "shareable + nonshareable extern services vs extern_services", f_sh.? + f_nsh.?, closureMetric(closure, "extern_services"));
    }

    const KindMetricPair = struct { cat: []const u8, kind: []const u8, metric: []const u8 };
    const km_pairs = [_]KindMetricPair{
        .{ .cat = "item", .kind = "Fn", .metric = "fn_items" },
        .{ .cat = "item", .kind = "Struct", .metric = "struct_items" },
        .{ .cat = "item", .kind = "Enum", .metric = "enum_items" },
        .{ .cat = "item", .kind = "Const", .metric = "const_items" },
        .{ .cat = "item", .kind = "Test", .metric = "test_items" },
        .{ .cat = "item", .kind = "Sig", .metric = "sig_items" },
        .{ .cat = "item", .kind = "Trait", .metric = "trait_items" },
        .{ .cat = "item", .kind = "Service", .metric = "service_items" },
        .{ .cat = "item", .kind = "Layer", .metric = "layer_items" },
        .{ .cat = "item", .kind = "LayerLet", .metric = "layer_let_items" },
        .{ .cat = "item", .kind = "Bundle", .metric = "bundle_items" },
        .{ .cat = "item", .kind = "Impl", .metric = "impl_items" },
        .{ .cat = "item", .kind = "DerivedImpl", .metric = "derived_impl_items" },
        .{ .cat = "item", .kind = "Alias", .metric = "alias_items" },
        .{ .cat = "item", .kind = "Cleanup", .metric = "cleanup_items" },
        .{ .cat = "expr", .kind = "Closure", .metric = "closures" },
        .{ .cat = "expr", .kind = "Provide", .metric = "provide_exprs" },
        .{ .cat = "expr", .kind = "Match", .metric = "match_exprs" },
        .{ .cat = "expr", .kind = "Quote", .metric = "quote_exprs" },
        .{ .cat = "expr", .kind = "QuoteMatch", .metric = "quote_match_exprs" },
        .{ .cat = "expr", .kind = "Try", .metric = "try_catch_exprs" },
        .{ .cat = "expr", .kind = "TryResult", .metric = "try_result_exprs" },
        .{ .cat = "expr", .kind = "Propagate", .metric = "propagate_exprs" },
        .{ .cat = "expr", .kind = "Default", .metric = "default_exprs" },
        .{ .cat = "expr", .kind = "Fail", .metric = "fail_exprs" },
        .{ .cat = "expr", .kind = "Move", .metric = "move_exprs" },
        .{ .cat = "expr", .kind = "Defer", .metric = "defer_exprs" },
        .{ .cat = "expr", .kind = "Errdefer", .metric = "errdefer_exprs" },
        .{ .cat = "expr", .kind = "Is", .metric = "is_exprs" },
        .{ .cat = "expr", .kind = "Scope", .metric = "scope_exprs" },
        .{ .cat = "expr", .kind = "All", .metric = "all_exprs" },
        .{ .cat = "expr", .kind = "Race", .metric = "race_exprs" },
        .{ .cat = "expr", .kind = "Fork", .metric = "fork_exprs" },
        .{ .cat = "expr", .kind = "WithTimeout", .metric = "with_timeout_exprs" },
        .{ .cat = "type", .kind = "Any", .metric = "dyn_types" },
    };
    for (km_pairs) |p| {
        try checkEqualMetric(ctx, summary, p.kind, findKind(kinds, p.cat, p.kind), closureMetric(closure, p.metric));
    }

    if (strict) {
        _ = astKindsExhaustive(ctx, kinds);
        if (ffis.len != EXPECTED_FFI_KEYS.len) {
            try ctx.fail("strict check: ffi-kinds.tsv must have exactly 8 keys, found {d}", .{ffis.len});
        }
        for (EXPECTED_FFI_KEYS) |k| {
            if (findFfi(ffis, k) == null) try ctx.fail("strict check: ffi-kinds.tsv missing key '{s}'", .{k});
        }
        if (closure.module_rows != 1523 or closure.manifest_rows != 6) {
            try ctx.fail("strict check: closure.tsv must have 1,523 module rows and 6 manifest rows, got module={d} manifest={d}", .{ closure.module_rows, closure.manifest_rows });
        }
    }

    if (interp_src) |src| {
        const WordCheck = struct { word: []const u8, whole: bool };
        const checks = [_]WordCheck{
            .{ .word = "dyn", .whole = true },
            .{ .word = "region", .whole = true },
            .{ .word = "comptime", .whole = true },
            .{ .word = "import", .whole = true },
            .{ .word = "recur", .whole = true },
            .{ .word = "asm", .whole = true },
            .{ .word = "unsafe", .whole = true },
            .{ .word = "@llvm", .whole = false },
            .{ .word = "let mut", .whole = false },
        };
        for (checks) |wc| {
            const n = if (wc.whole) countWholeWord(src, wc.word) else countSubstring(src, wc.word);
            summary.interp_words_checked += 1;
            if (n != 0) {
                try ctx.fail("interp_test.bd Ordinary-delta check: found {d} occurrence(s) of excluded token '{s}' in compiler/eval/interp_test.bd (1,523 module rows exclude this file)", .{ n, wc.word });
            }
        }
    }
}

pub fn validate(allocator: Allocator, inputs: Inputs) Allocator.Error!Outcome {
    var ctx = Ctx{ .arena = allocator };
    var summary = Summary{ .by_category = defaultCategoryCounts() };

    const kinds = try parseAstKinds(&ctx, inputs.ast_kinds_tsv);
    const attrs = try parseAttributes(&ctx, inputs.attributes_tsv);
    const fams = try parseFamilies(&ctx, inputs.derive_families_tsv);
    const ffis = try parseFfi(&ctx, inputs.ffi_kinds_tsv);
    const intrs = try parseIntrinsics(&ctx, inputs.intrinsics_tsv);
    const closure = try parseClosure(&ctx, inputs.closure_tsv);
    const rows = try parseMatrix(&ctx, inputs.matrix_tsv, closure, kinds, attrs, fams, ffis, intrs, inputs.spec_md, &summary);

    try runCoverage(&ctx, rows, kinds, attrs, fams, ffis, intrs, &summary);
    try runCrossChecks(&ctx, &summary, closure, kinds, attrs, fams, ffis, intrs, inputs.interp_test_bd, inputs.strict_w1_shape);

    return .{ .summary = summary, .issues = ctx.issues.items };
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

fn joinPath(arena: Allocator, root: []const u8, rel: []const u8) ![]const u8 {
    if (std.mem.endsWith(u8, root, "/")) return std.fmt.allocPrint(arena, "{s}{s}", .{ root, rel });
    return std.fmt.allocPrint(arena, "{s}/{s}", .{ root, rel });
}

fn readRootFile(arena: Allocator, io: Io, root: []const u8, rel: []const u8) ![]u8 {
    const full = try joinPath(arena, root, rel);
    return try Io.Dir.cwd().readFileAlloc(io, full, arena, .unlimited);
}

fn runCheck(arena: Allocator, io: Io, root: []const u8) !u8 {
    const inv = "bootstrap/inventory/";
    const matrix_path = "bootstrap/dialect/MATRIX.tsv";
    const spec_path = "bootstrap/dialect/SPEC.md";
    const interp_path = "compiler/eval/interp_test.bd";

    const closure_tsv = readRootFile(arena, io, root, inv ++ "closure.tsv") catch |err| {
        try printErr(io, arena, "dialect-matrix: FAIL cannot read closure.tsv: {s}\n", .{@errorName(err)});
        return 2;
    };
    const ast_kinds_tsv = readRootFile(arena, io, root, inv ++ "ast-kinds.tsv") catch |err| {
        try printErr(io, arena, "dialect-matrix: FAIL cannot read ast-kinds.tsv: {s}\n", .{@errorName(err)});
        return 2;
    };
    const attributes_tsv = readRootFile(arena, io, root, inv ++ "attributes.tsv") catch |err| {
        try printErr(io, arena, "dialect-matrix: FAIL cannot read attributes.tsv: {s}\n", .{@errorName(err)});
        return 2;
    };
    const families_tsv = readRootFile(arena, io, root, inv ++ "derive-families.tsv") catch |err| {
        try printErr(io, arena, "dialect-matrix: FAIL cannot read derive-families.tsv: {s}\n", .{@errorName(err)});
        return 2;
    };
    const ffi_tsv = readRootFile(arena, io, root, inv ++ "ffi-kinds.tsv") catch |err| {
        try printErr(io, arena, "dialect-matrix: FAIL cannot read ffi-kinds.tsv: {s}\n", .{@errorName(err)});
        return 2;
    };
    const intr_tsv = readRootFile(arena, io, root, inv ++ "intrinsics.tsv") catch |err| {
        try printErr(io, arena, "dialect-matrix: FAIL cannot read intrinsics.tsv: {s}\n", .{@errorName(err)});
        return 2;
    };
    const matrix_tsv = readRootFile(arena, io, root, matrix_path) catch |err| {
        try printErr(io, arena, "dialect-matrix: FAIL cannot read MATRIX.tsv: {s}\n", .{@errorName(err)});
        return 2;
    };
    const spec_md = readRootFile(arena, io, root, spec_path) catch |err| {
        try printErr(io, arena, "dialect-matrix: FAIL cannot read SPEC.md: {s}\n", .{@errorName(err)});
        return 2;
    };
    const interp_bd: ?[]const u8 = readRootFile(arena, io, root, interp_path) catch |err| blk: {
        try printErr(io, arena, "dialect-matrix: WARN cannot read {s} ({s}); Ordinary 1-file delta token proof skipped\n", .{ interp_path, @errorName(err) });
        break :blk null;
    };

    const outcome = try validate(arena, .{
        .matrix_tsv = matrix_tsv,
        .ast_kinds_tsv = ast_kinds_tsv,
        .attributes_tsv = attributes_tsv,
        .derive_families_tsv = families_tsv,
        .ffi_kinds_tsv = ffi_tsv,
        .intrinsics_tsv = intr_tsv,
        .closure_tsv = closure_tsv,
        .spec_md = spec_md,
        .interp_test_bd = interp_bd,
        .strict_w1_shape = true,
    });

    if (outcome.issues.len > 0) {
        for (outcome.issues) |msg| {
            try printErr(io, arena, "dialect-matrix: FAIL {s}\n", .{msg});
        }
        try printErr(io, arena, "dialect-matrix: FAILED with {d} issue(s)\n", .{outcome.issues.len});
        return 1;
    }

    const s = outcome.summary;
    try printOut(io, arena, "dialect-matrix: OK\n", .{});
    try printOut(io, arena, "  matrix_rows: {d}\n", .{s.matrix_rows});
    try printOut(io, arena, "  decisions: implement={d} pre-expand={d} rewrite={d} exclude={d}\n", .{ s.implement, s.pre_expand, s.rewrite, s.exclude });
    try printOut(io, arena, "  exclude_rows_verified_at_zero: {d}\n", .{s.exclude});
    try printOut(io, arena, "  total_covered_w1_nonzero_constructs: {d}\n", .{s.covered_nonzero_constructs});
    try printOut(io, arena, "  coverage_ast_kinds_nonzero: {d}/{d} (ast-kinds.tsv rows total {d}; exhaustive 90-variant check passed)\n", .{ s.ast_kinds_nonzero_covered, s.ast_kinds_nonzero_total, s.ast_kinds_total_rows });
    try printOut(io, arena, "  coverage_attributes_nonzero: {d}/{d} (attributes.tsv rows total {d}; absence convention for absent attr paths)\n", .{ s.attr_nonzero_covered, s.attr_nonzero_total, s.attr_total_rows });
    try printOut(io, arena, "  coverage_derive_families_all_rows: {d}/{d}\n", .{ s.families_covered, s.families_total });
    try printOut(io, arena, "  coverage_intrinsics_all_rows: {d}/{d} (decl_count sum {d})\n", .{ s.intrinsics_covered, s.intrinsics_total, s.intrinsic_decl_sum });
    try printOut(io, arena, "  coverage_ffi_keys_all_rows: {d}/{d} (all 8 ffi-kinds keys)\n", .{ s.ffi_covered, s.ffi_total });
    try printOut(io, arena, "  cross_checks_passed: {d} (W1 TSV internal sums + AST kind/metric identities)\n", .{s.cross_checks_run});
    try printOut(io, arena, "  closure_basis: module rows={d} (exclude sums basis), manifest rows={d}; SPEC section refs verified; interp_test.bd delta forbidden-token checks passed={d}\n", .{ s.closure_module_rows, s.closure_manifest_rows, s.interp_words_checked });
    for (s.by_category) |cc| {
        try printOut(io, arena, "  category {s}: total={d} implement={d} pre-expand={d} rewrite={d} exclude={d}\n", .{ cc.category, cc.total, cc.implement, cc.pre_expand, cc.rewrite, cc.exclude });
    }
    return 0;
}

const usage_text =
    \\usage: matrix_check check [--root DIR]
    \\
    \\  check  Verify bootstrap/dialect/MATRIX.tsv against bootstrap/inventory/*.tsv, SPEC.md section refs,
    \\         exclude==0 proofs (including interp_test.bd delta tokens), coverage sets, and cross-checks.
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
        if (eq(arg, "--root")) {
            if (i + 1 >= argv.len) {
                try Io.File.stderr().writeStreamingAll(io, "matrix-check: --root requires a directory\n");
                return 2;
            }
            i += 1;
            root = argv[i];
        } else {
            try printErr(io, arena, "matrix-check: unknown argument '{s}'\n", .{arg});
            try Io.File.stderr().writeStreamingAll(io, usage_text);
            return 2;
        }
    }
    if (eq(cmd, "check")) return try runCheck(arena, io, root);
    try Io.File.stderr().writeStreamingAll(io, usage_text);
    return 2;
}

// ---------------------------------------------------------------------------
// Pure unit tests (in-memory byte slices only; no filesystem or process I/O)
// ---------------------------------------------------------------------------

const t = std.testing;

const TestFixture = struct {
    arena: Allocator,
    matrix: std.ArrayList(u8) = .empty,
    ast_kinds: []const u8,
    attributes: []const u8,
    families: []const u8,
    ffis: []const u8,
    intrinsics: []const u8,
    closure: []const u8,
    spec_md: []const u8 = "# Mini SPEC\n\n## 4. Core syntax\n\n## 5. Effects and ownership\n\n## 7. Intrinsics and inline asm\n",

    fn init(arena: Allocator) TestFixture {
        var f = TestFixture{
            .arena = arena,
            .ast_kinds = "category\tkind\tcount\n" ++
                "expr\tCall\t3\n" ++
                "expr\tLit\t5\n" ++
                "item\tFn\t2\n" ++
                "pat\tName\t6\n" ++
                "type\tAny\t0\n" ++
                "type\tPath\t4\n",
            .attributes = "attr_path\tattr_count\n" ++
                "derive\t10\n" ++
                "inline\t4\n",
            .families = "family\tattr_arg_count\tstub_count\ttotal\tattr_files\tlast_segment\n" ++
                "Eq\t5\t0\t5\t3\tEq\tstd.Eq\n" ++
                "Unused\t0\t0\t0\t0\tUnused\tUnused\n" ++
                "std.Eq\t2\t1\t3\t2\tEq\tstd.Eq\n",
            .ffis = "key\tcount\n" ++
                "ffi:c_symbol\t1\n" ++
                "ffi:indirect\t2\n" ++
                "ffi:nonshareable_extern_services\t3\n" ++
                "ffi:objc\t0\n" ++
                "ffi:plain\t7\n" ++
                "ffi:ptr_param_ops\t0\n" ++
                "ffi:shareable_extern_services\t2\n" ++
                "ffi:variadic\t1\n",
            .intrinsics = "intrinsic_name\tdecl_count\tin_registry\n" ++
                "rt_load_u8\t5\t1\n" ++
                "size_of\t10\t1\n",
            .closure = "path\trow_kind\tns\texpr_arena_nodes\tattr_nodes\tderive_args\tintrinsic_decls\tlinear_items\tregion_kw_tokens\n" ++
                "std/a.bd\tmodule\tstd\t8\t14\t7\t15\t3\t0\n" ++
                "std/package.bd\tmanifest\t\t0\t0\t0\t0\t88\t0\n",
        };
        f.matrix = .empty;
        f.setMatrix(
            "c-fn\tcore_syntax\tkind:item:Fn\timplement\t4\tiResolved\tFunctions implemented (SPEC §4)\n" ++
                "a-lit\tcore_syntax\tkind:expr:Lit\timplement\t4\tiResolved\tLiterals (SPEC §4)\n" ++
                "b-call\tcore_syntax\tkind:expr:Call\timplement\t4\tiResolved\tCalls (SPEC §4)\n" ++
                "d-pat\tcore_syntax\tkind:pat:Name\timplement\t4\tiResolved\tName patterns (SPEC §4)\n" ++
                "e-path\tcore_syntax\tkind:type:Path\timplement\t4\tiResolved\tPath types (SPEC §4)\n" ++
                "f-inline\tcore_syntax\tattr:inline\timplement\t7\tiResolved\tInline attr (SPEC §7)\n" ++
                "g-mod\tmodules\tattr:caller\texclude\t4\tiResolved\tNo caller attr (SPEC §4)\n" ++
                "h-eq\tgenerics_traits_impls\tfamily:Eq\timplement\t6\tiResolved\tEq native (SPEC §4)\n" ++
                "i-std-eq\tgenerics_traits_impls\tfamily:std.Eq\timplement\t6\tiResolved\tStd Eq native (SPEC §4)\n" ++
                "j-dyn\tgenerics_traits_impls\tkind:type:Any\texclude\t4\tiResolved\tNo dyn (SPEC §4)\n" ++
                "k-derive\tderive_expansion\tattr:derive\timplement\t6\tiResolved\tDerive attr (SPEC §4)\n" ++
                "l-unused\tderive_expansion\tfamily:Unused\tpre-expand\t6\tiResolved\tPre-expand family (SPEC §4)\n" ++
                "m-comptime\tcomptime\tattr:intrinsic\texclude\t6\tiResolved\tNo intrinsic attr (SPEC §4)\n" ++
                "n-linear\townership_regions\tmetric:linear_items\timplement\t5\tiResolved\tLinear items (SPEC §5)\n" ++
                "o-region\townership_regions\tmetric:region_kw_tokens\texclude\t5\tiResolved\tNo region kw (SPEC §5)\n" ++
                "p-tf\teffects_needs_provide\tattr:target_feature\texclude\t4\tiResolved\tNo target_feature (SPEC §4)\n" ++
                "q-layer\tlayers_bundles\tattr:todo\texclude\t5\tiResolved\tNo todo attr (SPEC §5)\n" ++
                "r-esh\textern_service\tffi:shareable_extern_services\timplement\t5\tiResolved\tShareable extern services (SPEC §5)\n" ++
                "s-ensh\textern_service\tffi:nonshareable_extern_services\timplement\t5\tiResolved\tPlain extern services (SPEC §5)\n" ++
                "t-fail\tfailures\tkind:item:Fn\timplement\t4\tiResolved\tFail-returning fns overlap kind ref (SPEC §4)\n" ++
                "u-clo\tclosures\tkind:item:Fn\timplement\t4\tiResolved\tClosure fns overlap kind ref (SPEC §4)\n" ++
                "v-ffi-plain\tc_ffi_abi\tffi:plain\timplement\t7\tiResolved\tPlain C (SPEC §7)\n" ++
                "w-ffi-ind\tc_ffi_abi\tffi:indirect\timplement\t7\tiResolved\tIndirect C (SPEC §7)\n" ++
                "x-ffi-csym\tc_ffi_abi\tffi:c_symbol\timplement\t7\tiResolved\tC symbol (SPEC §7)\n" ++
                "y-ffi-var\tc_ffi_abi\tffi:variadic\timplement\t7\tiResolved\tVariadic C (SPEC §7)\n" ++
                "z-ffi-objc\tc_ffi_abi\tffi:objc\texclude\t7\tiResolved\tNo ObjC (SPEC §7)\n" ++
                "za-ffi-ptr\tc_ffi_abi\tffi:ptr_param_ops\texclude\t7\tiResolved\tNo ptr ops (SPEC §7)\n" ++
                "zb-intr1\tintrinsics\tintrinsic:rt_load_u8\timplement\t7\tiResolved\tLoad u8 (SPEC §7)\n" ++
                "zc-intr2\tintrinsics\tintrinsic:size_of\timplement\t7\tiResolved\tSize of (SPEC §7)\n" ++
                "zd-asm\tinline_asm\tattr:llvm\texclude\t7\tiResolved\tNo llvm attr (SPEC §7)\n" ++
                "ze-entry\truntime_entry\tmetric:expr_arena_nodes\timplement\t7\tiResolved\tEntry code exprs overlap metric (SPEC §7)\n" ++
                "zf-pkg\tpackages_batches\tattr:load\texclude\t1\tiResolved\tNo batch loader attr (SPEC §4)\n",
        );
        return f;
    }

    fn setMatrix(self: *TestFixture, text: []const u8) void {
        self.matrix = .empty;
        self.matrix.appendSlice(self.arena, "id\tcategory\tw1_ref\tdecision\tphase3_slice\towner\tnote\n") catch unreachable;
        self.matrix.appendSlice(self.arena, text) catch unreachable;
        self.sortMatrixLines();
    }

    fn sortMatrixLines(self: *TestFixture) void {
        var lines: std.ArrayList([]const u8) = .empty;
        var it = std.mem.splitScalar(u8, self.matrix.items, '\n');
        while (it.next()) |l| {
            if (l.len > 0) lines.append(self.arena, l) catch unreachable;
        }
        var i: usize = 2;
        while (i < lines.items.len) : (i += 1) {
            const key = lines.items[i];
            var j: usize = i;
            while (j > 1 and std.mem.order(u8, lines.items[j - 1], key) == .gt) : (j -= 1) {
                lines.items[j] = lines.items[j - 1];
            }
            lines.items[j] = key;
        }
        self.matrix = .empty;
        for (lines.items) |l| {
            self.matrix.appendSlice(self.arena, l) catch unreachable;
            self.matrix.append(self.arena, '\n') catch unreachable;
        }
    }

    fn replaceRefRow(self: *TestFixture, match_substr: []const u8, new_row_text: []const u8) void {
        var out: std.ArrayList(u8) = .empty;
        var it = std.mem.splitScalar(u8, self.matrix.items, '\n');
        var replaced = false;
        while (it.next()) |line| {
            if (line.len == 0) continue;
            if (!replaced and std.mem.indexOf(u8, line, match_substr) != null) {
                out.appendSlice(self.arena, new_row_text) catch unreachable;
                out.append(self.arena, '\n') catch unreachable;
                replaced = true;
            } else {
                out.appendSlice(self.arena, line) catch unreachable;
                out.append(self.arena, '\n') catch unreachable;
            }
        }
        self.matrix = out;
        self.sortMatrixLines();
    }

    fn removeRowsContaining(self: *TestFixture, match_substr: []const u8) void {
        var out: std.ArrayList(u8) = .empty;
        var it = std.mem.splitScalar(u8, self.matrix.items, '\n');
        while (it.next()) |line| {
            if (line.len == 0 or std.mem.indexOf(u8, line, match_substr) != null) continue;
            out.appendSlice(self.arena, line) catch unreachable;
            out.append(self.arena, '\n') catch unreachable;
        }
        self.matrix = out;
    }

    fn setClosureModuleCell(self: *TestFixture, col_name: []const u8, new_val: []const u8) void {
        const arena = self.arena;
        var it = std.mem.splitScalar(u8, self.closure, '\n');
        const hdr_line = it.next().?;
        var hdr_list: std.ArrayList([]const u8) = .empty;
        var hit = std.mem.splitScalar(u8, hdr_line, '\t');
        while (hit.next()) |h| hdr_list.append(arena, h) catch unreachable;
        const header = hdr_list.items;
        var target_col: usize = 0;
        for (header, 0..) |h, idx| {
            if (eq(h, col_name)) target_col = idx;
        }
        var row_list: std.ArrayList([]const u8) = .empty;
        var rit = std.mem.splitScalar(u8, it.next().?, '\t');
        while (rit.next()) |r| row_list.append(arena, r) catch unreachable;
        row_list.items[target_col] = new_val;

        var out: std.ArrayList(u8) = .empty;
        out.appendSlice(arena, hdr_line) catch unreachable;
        out.append(arena, '\n') catch unreachable;
        for (row_list.items, 0..) |f, idx| {
            if (idx > 0) out.append(arena, '\t') catch unreachable;
            out.appendSlice(arena, f) catch unreachable;
        }
        out.append(arena, '\n') catch unreachable;
        while (it.next()) |rest| {
            if (rest.len == 0) continue;
            out.appendSlice(arena, rest) catch unreachable;
            out.append(arena, '\n') catch unreachable;
        }
        self.closure = out.items;
    }

    fn inputs(self: *const TestFixture) Inputs {
        return .{
            .matrix_tsv = self.matrix.items,
            .ast_kinds_tsv = self.ast_kinds,
            .attributes_tsv = self.attributes,
            .derive_families_tsv = self.families,
            .ffi_kinds_tsv = self.ffis,
            .intrinsics_tsv = self.intrinsics,
            .closure_tsv = self.closure,
            .spec_md = self.spec_md,
            .interp_test_bd = null,
            .strict_w1_shape = false,
        };
    }

    fn validateAlloc(self: *const TestFixture) Outcome {
        return validate(self.arena, self.inputs()) catch unreachable;
    }
};

fn expectOk(f: *const TestFixture) !void {
    const out = f.validateAlloc();
    if (out.issues.len != 0) {
        std.debug.print("unexpected issues ({d}):\n", .{out.issues.len});
        for (out.issues) |m| std.debug.print("  {s}\n", .{m});
        return error.UnexpectedIssues;
    }
}

fn expectFailWith(f: *const TestFixture, needle: []const u8) !void {
    const out = f.validateAlloc();
    if (out.issues.len == 0) {
        std.debug.print("expected failure containing '{s}', but validation passed\n", .{needle});
        return error.ExpectedFailure;
    }
    for (out.issues) |m| {
        if (std.mem.indexOf(u8, m, needle) != null) return;
    }
    std.debug.print("expected issue containing '{s}', got {d} issues:\n", .{ needle, out.issues.len });
    for (out.issues) |m| std.debug.print("  {s}\n", .{m});
    return error.MissingExpectedIssue;
}

fn buildFullExhaustiveAstKinds(arena: Allocator, extra_kind: ?[]const u8, drop_kind: ?[]const u8) []const u8 {
    var buf: std.ArrayList(u8) = .empty;
    buf.appendSlice(arena, AST_KINDS_HEADER ++ "\n") catch unreachable;
    const groups = [_]struct { cat: []const u8, names: []const []const u8 }{
        .{ .cat = "expr", .names = &EXPECTED_EXPR_KINDS },
        .{ .cat = "item", .names = &EXPECTED_ITEM_KINDS },
        .{ .cat = "pat", .names = &EXPECTED_PAT_KINDS },
        .{ .cat = "type", .names = &EXPECTED_TYPE_KINDS },
    };
    for (groups) |g| {
        for (g.names) |name| {
            if (drop_kind) |dk| {
                if (eq(name, dk)) continue;
            }
            const line = std.fmt.allocPrint(arena, "{s}\t{s}\t0\n", .{ g.cat, name }) catch unreachable;
            buf.appendSlice(arena, line) catch unreachable;
        }
    }
    if (extra_kind) |ek| {
        const line = std.fmt.allocPrint(arena, "expr\t{s}\t0\n", .{ek}) catch unreachable;
        buf.appendSlice(arena, line) catch unreachable;
    }
    return buf.items;
}

fn makeAstNoKindFixture(arena: Allocator) TestFixture {
    var f = TestFixture.init(arena);
    f.matrix = .empty;
    f.setMatrix(
        "a-lit\tcore_syntax\tkind:expr:Lit\timplement\t4\tiResolved\tLit (SPEC §4)\n" ++
            "b-call\tcore_syntax\tkind:expr:Call\timplement\t4\tiResolved\tCall (SPEC §4)\n" ++
            "c-fn\tcore_syntax\tkind:item:Fn\timplement\t4\tiResolved\tFn (SPEC §4)\n" ++
            "d-pat\tcore_syntax\tkind:pat:Name\timplement\t4\tiResolved\tName pat (SPEC §4)\n" ++
            "e-path\tcore_syntax\tkind:type:Path\timplement\t4\tiResolved\tPath ty (SPEC §4)\n" ++
            "f-ad\tderive_expansion\tattr:derive\timplement\t6\tiResolved\tDerive (SPEC §4)\n" ++
            "g-ai\tcore_syntax\tattr:inline\timplement\t7\tiResolved\tInline (SPEC §4)\n" ++
            "h-f1\tgenerics_traits_impls\tfamily:Eq\timplement\t6\tiResolved\tEq (SPEC §4)\n" ++
            "h-f2\tgenerics_traits_impls\tfamily:std.Eq\timplement\t6\tiResolved\tStdEq (SPEC §4)\n" ++
            "h-f3\tderive_expansion\tfamily:Unused\timplement\t6\tiResolved\tUnused (SPEC §4)\n" ++
            "i-obj\tc_ffi_abi\tffi:objc\texclude\t7\tiResolved\tObjc 0 (SPEC §7)\n" ++
            "j-ffi1\tc_ffi_abi\tffi:c_symbol\timplement\t7\tiResolved\tCsym (SPEC §7)\n" ++
            "k-ffi2\tc_ffi_abi\tffi:indirect\timplement\t7\tiResolved\tInd (SPEC §7)\n" ++
            "l-ffi3\textern_service\tffi:nonshareable_extern_services\timplement\t5\tiResolved\tNsh (SPEC §5)\n" ++
            "m-ffi4\textern_service\tffi:shareable_extern_services\timplement\t5\tiResolved\tSh (SPEC §5)\n" ++
            "n-ffi5\tc_ffi_abi\tffi:plain\timplement\t7\tiResolved\tPlain (SPEC §7)\n" ++
            "o-ffi6\tc_ffi_abi\tffi:ptr_param_ops\texclude\t7\tiResolved\tPtr 0 (SPEC §7)\n" ++
            "p-ffi7\tc_ffi_abi\tffi:variadic\timplement\t7\tiResolved\tVar (SPEC §7)\n" ++
            "q-i1\tintrinsics\tintrinsic:rt_load_u8\timplement\t7\tiResolved\tLoad (SPEC §7)\n" ++
            "r-i2\tintrinsics\tintrinsic:size_of\timplement\t6\tiResolved\tSize (SPEC §7)\n" ++
            "s-asm\tinline_asm\tast-no-kind:asm\texclude\t7\tiResolved\tNo asm AST kind (SPEC §7)\n" ++
            "t-reg\townership_regions\tmetric:region_kw_tokens\texclude\t5\tiResolved\tNo region kw (SPEC §5)\n" ++
            "u-eff\teffects_needs_provide\tattr:eff_none\texclude\t5\tiResolved\tAbsent eff attr (SPEC §5)\n" ++
            "v-lay\tlayers_bundles\tattr:lay_none\texclude\t5\tiResolved\tAbsent lay attr (SPEC §5)\n" ++
            "w-pkg\tpackages_batches\tattr:pkg_none\texclude\t1\tiResolved\tAbsent pkg attr (SPEC §4)\n" ++
            "x-clo\tclosures\tattr:clo_none\texclude\t7\tiResolved\tAbsent clo attr (SPEC §4)\n" ++
            "y-ent\truntime_entry\tattr:llvm\texclude\t7\tiResolved\tNo llvm attr (SPEC §7)\n" ++
            "z-com\tcomptime\tast-no-kind:comptime\texclude\t6\tiResolved\tNo comptime AST kind (SPEC §7)\n" ++
            "za-fail\tfailures\tattr:fail_none\texclude\t5\tiResolved\tAbsent fail attr (SPEC §5)\n" ++
            "zb-imp\tmodules\tast-no-kind:import\texclude\t3\tiResolved\tNo import AST kind (SPEC §4)\n",
    );
    var kb: std.ArrayList(u8) = .empty;
    kb.appendSlice(arena, AST_KINDS_HEADER ++ "\n") catch unreachable;
    for (EXPECTED_EXPR_KINDS) |k| {
        const c: u64 = if (eq(k, "Lit")) 5 else if (eq(k, "Call")) 3 else 0;
        kb.appendSlice(arena, std.fmt.allocPrint(arena, "expr\t{s}\t{d}\n", .{ k, c }) catch unreachable) catch unreachable;
    }
    for (EXPECTED_ITEM_KINDS) |k| {
        const c: u64 = if (eq(k, "Fn")) 2 else 0;
        kb.appendSlice(arena, std.fmt.allocPrint(arena, "item\t{s}\t{d}\n", .{ k, c }) catch unreachable) catch unreachable;
    }
    for (EXPECTED_PAT_KINDS) |k| {
        const c: u64 = if (eq(k, "Name")) 6 else 0;
        kb.appendSlice(arena, std.fmt.allocPrint(arena, "pat\t{s}\t{d}\n", .{ k, c }) catch unreachable) catch unreachable;
    }
    for (EXPECTED_TYPE_KINDS) |k| {
        const c: u64 = if (eq(k, "Path")) 4 else 0;
        kb.appendSlice(arena, std.fmt.allocPrint(arena, "type\t{s}\t{d}\n", .{ k, c }) catch unreachable) catch unreachable;
    }
    f.ast_kinds = kb.items;
    return f;
}

test "happy path mini fixture passes and reports exact decision and coverage counts" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const f = TestFixture.init(arena_state.allocator());
    try expectOk(&f);
    const out = f.validateAlloc();
    try t.expectEqual(out.summary.matrix_rows, out.summary.implement + out.summary.pre_expand + out.summary.rewrite + out.summary.exclude);
    try t.expect(out.summary.exclude > 0);
    try t.expectEqual(out.summary.ast_kinds_nonzero_total, out.summary.ast_kinds_nonzero_covered);
    try t.expectEqual(out.summary.families_total, out.summary.families_covered);
    try t.expectEqual(@as(usize, 8), out.summary.ffi_total);
    try t.expectEqual(@as(usize, 8), out.summary.ffi_covered);
    try t.expectEqual(out.summary.closure_module_rows, 1);
    try t.expectEqual(out.summary.closure_manifest_rows, 1);
    try t.expect(out.summary.cross_checks_run > 3);
    try t.expectEqual(@as(usize, 5), out.summary.ast_kinds_nonzero_total); // Call, Lit, Fn, Name, Path (Any is 0)
}

test "overlapping w1_ref across multiple rows is allowed" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const f = TestFixture.init(arena_state.allocator());
    // Fixture references kind:item:Fn on three different rows (core_syntax, failures, closures).
    try expectOk(&f);
}

test "MATRIX header mismatch, wrong field count, and trailing tab rejected" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const f = TestFixture.init(arena);
    f.matrix.items[3] = 'X';
    try expectFailWith(&f, "header mismatch");

    var f2 = TestFixture.init(arena);
    var buf: std.ArrayList(u8) = .empty;
    buf.appendSlice(arena, std.mem.trimEnd(u8, f2.matrix.items, "\n")) catch unreachable;
    buf.appendSlice(arena, "\textra\n") catch unreachable;
    f2.matrix = buf;
    try expectFailWith(&f2, "expected exactly 7 tab-separated fields");

    var f3 = TestFixture.init(arena);
    var buf3: std.ArrayList(u8) = .empty;
    buf3.appendSlice(arena, std.mem.trimEnd(u8, f3.matrix.items, "\n")) catch unreachable;
    buf3.appendSlice(arena, "\t\n") catch unreachable;
    f3.matrix = buf3;
    try expectFailWith(&f3, "expected exactly 7 tab-separated fields");
}

test "CRLF and bare CR rejected" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var f = TestFixture.init(arena);
    var buf: std.ArrayList(u8) = .empty;
    for (f.matrix.items) |c| {
        if (c == '\n') buf.append(arena, '\r') catch unreachable;
        buf.append(arena, c) catch unreachable;
    }
    f.matrix = buf;
    try expectFailWith(&f, "contains CR byte");
}

test "blank interior line and missing final LF rejected" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var f = TestFixture.init(arena);
    const first_nl = std.mem.indexOfScalar(u8, f.matrix.items, '\n').?;
    var buf: std.ArrayList(u8) = .empty;
    try buf.appendSlice(arena, f.matrix.items[0 .. first_nl + 1]);
    try buf.appendSlice(arena, "\n");
    try buf.appendSlice(arena, f.matrix.items[first_nl + 1 ..]);
    f.matrix = buf;
    try expectFailWith(&f, "blank line");

    var f2 = TestFixture.init(arena);
    f2.matrix.items = f2.matrix.items[0 .. f2.matrix.items.len - 1];
    try expectFailWith(&f2, "missing final LF");
}

test "duplicate id and unsorted id rejected" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var f = TestFixture.init(arena);
    var buf: std.ArrayList(u8) = .empty;
    try buf.appendSlice(arena, f.matrix.items);
    try buf.appendSlice(arena, "a-lit\tcore_syntax\tkind:expr:Lit\timplement\t4\tiResolved\tDup (SPEC §4)\n");
    f.matrix = buf;
    try expectFailWith(&f, "duplicate id 'a-lit'");

    var f2 = TestFixture.init(arena);
    const first_nl = std.mem.indexOfScalar(u8, f2.matrix.items, '\n').?;
    const second_nl = std.mem.indexOfScalarPos(u8, f2.matrix.items, first_nl + 1, '\n').?;
    const third_nl = std.mem.indexOfScalarPos(u8, f2.matrix.items, second_nl + 1, '\n').?;
    var b2: std.ArrayList(u8) = .empty;
    try b2.appendSlice(arena, f2.matrix.items[0 .. first_nl + 1]);
    try b2.appendSlice(arena, f2.matrix.items[second_nl + 1 .. third_nl + 1]);
    try b2.appendSlice(arena, f2.matrix.items[first_nl + 1 .. second_nl + 1]);
    try b2.appendSlice(arena, f2.matrix.items[third_nl + 1 ..]);
    f2.matrix = b2;
    try expectFailWith(&f2, "not strictly byte-ascending");
}

test "empty id, whitespace id, and wrong owner rejected" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var f = TestFixture.init(arena);
    f.replaceRefRow("kind:expr:Lit\timplement", "z-bad\tcore_syntax\tkind:expr:Lit\timplement\t4\tOtherOwner\tBad owner (SPEC §4)\n");
    try expectFailWith(&f, "owner must be 'iResolved'");

    var f2 = TestFixture.init(arena);
    f2.replaceRefRow("kind:expr:Lit\timplement", "has space\tcore_syntax\tkind:expr:Lit\timplement\t4\tiResolved\tWhitespace id (SPEC §4)\n");
    try expectFailWith(&f2, "no whitespace");

    var f3 = TestFixture.init(arena);
    f3.replaceRefRow("kind:expr:Lit\timplement", "\tcore_syntax\tkind:expr:Lit\timplement\t4\tiResolved\tEmpty id (SPEC §4)\n");
    try expectFailWith(&f3, "id must be non-empty");
}

test "invalid category and invalid decision rejected" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var f = TestFixture.init(arena);
    f.replaceRefRow("kind:expr:Lit\timplement", "z-bad\tbogus_category\tkind:expr:Lit\timplement\t4\tiResolved\tBad cat (SPEC §4)\n");
    try expectFailWith(&f, "invalid category 'bogus_category'");

    var f2 = TestFixture.init(arena);
    f2.replaceRefRow("kind:expr:Lit\timplement", "z-bad\tcore_syntax\tkind:expr:Lit\tpreexpand\t4\tiResolved\tBad decision (SPEC §4)\n");
    try expectFailWith(&f2, "invalid decision 'preexpand'");
}

test "invalid phase3_slice values 0, 11, +1, -1, 01, abc rejected while 1 and 10 pass" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    for ([_][]const u8{ "0", "11", "+1", "-1", "01", "abc", "", "1.5" }) |bad| {
        var f = TestFixture.init(arena);
        const row = std.fmt.allocPrint(arena, "z-bad\tcore_syntax\tkind:expr:Lit\timplement\t{s}\tiResolved\tBad slice (SPEC §4)\n", .{bad}) catch unreachable;
        f.replaceRefRow("kind:expr:Lit\timplement", row);
        try expectFailWith(&f, "invalid phase3_slice");
    }
    for ([_][]const u8{ "1", "10" }) |good| {
        var f = TestFixture.init(arena);
        const row = std.fmt.allocPrint(arena, "z-bad\tcore_syntax\tkind:expr:Lit\timplement\t{s}\tiResolved\tGood slice (SPEC §4)\n", .{good}) catch unreachable;
        f.replaceRefRow("kind:expr:Lit\timplement", row);
        try expectOk(&f);
    }
}

test "note must be non-empty and cite an existing SPEC section number" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var f = TestFixture.init(arena);
    f.replaceRefRow("kind:expr:Lit\timplement", "z-bad\tcore_syntax\tkind:expr:Lit\timplement\t4\tiResolved\t\n");
    try expectFailWith(&f, "note must be non-empty");

    var f2 = TestFixture.init(arena);
    f2.replaceRefRow("kind:expr:Lit\timplement", "z-bad\tcore_syntax\tkind:expr:Lit\timplement\t4\tiResolved\tNo ref here\n");
    try expectFailWith(&f2, "must cross-reference SPEC");

    var f3 = TestFixture.init(arena);
    f3.replaceRefRow("kind:expr:Lit\timplement", "z-bad\tcore_syntax\tkind:expr:Lit\timplement\t4\tiResolved\tMissing section (SPEC §99)\n");
    try expectFailWith(&f3, "SPEC.md has no top-level '## 99.' section");

    var f4 = TestFixture.init(arena);
    f4.replaceRefRow("kind:expr:Lit\timplement", "z-bad\tcore_syntax\tkind:expr:Lit\timplement\t4\tiResolved\tMalformed (SPEC §x)\n");
    try expectFailWith(&f4, "malformed SPEC citation");
}

test "nonzero exclude rejected with row id, ref, and count" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    var f = TestFixture.init(arena_state.allocator());
    f.replaceRefRow("kind:type:Any", "j-dyn\tgenerics_traits_impls\tkind:expr:Lit\texclude\t4\tiResolved\tWrong exclude (SPEC §4)\n");
    try expectFailWith(&f, "exclude row 'j-dyn' has w1_ref 'kind:expr:Lit' with nonzero count 5");

    var f2 = TestFixture.init(arena_state.allocator());
    f2.replaceRefRow("kind:type:Any", "j-dyn\tgenerics_traits_impls\tattr:derive\texclude\t4\tiResolved\tWrong exclude (SPEC §4)\n");
    try expectFailWith(&f2, "with nonzero count 10");
}

test "matrix with zero exclude rows rejected" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var f = TestFixture.init(arena);
    var buf: std.ArrayList(u8) = .empty;
    var it = std.mem.splitScalar(u8, f.matrix.items, '\n');
    while (it.next()) |line| {
        if (line.len == 0) continue;
        var parts: std.ArrayList([]const u8) = .empty;
        var pit = std.mem.splitScalar(u8, line, '\t');
        while (pit.next()) |p| parts.append(arena, p) catch unreachable;
        if (parts.items.len == 7 and eq(parts.items[3], "exclude")) {
            parts.items[3] = "implement";
        }
        for (parts.items, 0..) |p, idx| {
            if (idx > 0) buf.append(arena, '\t') catch unreachable;
            buf.appendSlice(arena, p) catch unreachable;
        }
        buf.append(arena, '\n') catch unreachable;
    }
    f.matrix = buf;
    try expectFailWith(&f, "zero exclude rows");
}

test "coverage rule 1: missing nonzero AST kind rejected, zero-count kind optional" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    var f = TestFixture.init(arena_state.allocator());
    f.removeRowsContaining("\tkind:expr:Lit\t");
    try expectFailWith(&f, "coverage rule 1");
    try expectFailWith(&f, "kind:expr:Lit");
}

test "coverage rule 2: missing nonzero attribute rejected" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    var f = TestFixture.init(arena_state.allocator());
    f.removeRowsContaining("\tattr:inline\t");
    try expectFailWith(&f, "coverage rule 2");
    try expectFailWith(&f, "attr:inline");
}

test "coverage rule 3: every derive family row required even when total is zero" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    var f = TestFixture.init(arena_state.allocator());
    f.removeRowsContaining("\tfamily:Unused\t");
    try expectFailWith(&f, "coverage rule 3");
    try expectFailWith(&f, "family:Unused");
}

test "coverage rule 4: every intrinsic row required" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    var f = TestFixture.init(arena_state.allocator());
    f.removeRowsContaining("\tintrinsic:size_of\t");
    try expectFailWith(&f, "coverage rule 4");
    try expectFailWith(&f, "intrinsic:size_of");
}

test "coverage rule 5: all 8 ffi keys required including zero-count keys" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    var f = TestFixture.init(arena_state.allocator());
    f.removeRowsContaining("\tffi:objc\t");
    try expectFailWith(&f, "coverage rule 5");
    try expectFailWith(&f, "ffi:objc");
}

test "parser-folded attributes rejected on exclude with ffi hint but allowed on non-exclude" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    for (FORBIDDEN_EXCLUDE_ATTR_REFS) |ref| {
        var f = TestFixture.init(arena);
        const row = std.fmt.allocPrint(arena, "zz-guard\tc_ffi_abi\t{s}\texclude\t7\tiResolved\tFolded attr guard (SPEC §7)\n", .{ref}) catch unreachable;
        f.replaceRefRow("kind:type:Any", row);
        try expectFailWith(&f, "parser folds this binding/param attribute");
        try expectFailWith(&f, "ffi:");
    }
    var fok = TestFixture.init(arena);
    fok.replaceRefRow("kind:type:Any", "zz-guard\tc_ffi_abi\tattr:indirect\timplement\t7\tiResolved\tAllowed non-exclude on absent attr (SPEC §7)\n");
    try expectOk(&fok);
}

test "attr absence convention gives count 0 for exclude while present attr count is used" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    var f = TestFixture.init(arena_state.allocator());
    try expectOk(&f);
    f.attributes =
        "attr_path\tattr_count\n" ++
        "derive\t10\n" ++
        "inline\t4\n" ++
        "target_feature\t1\n";
    f.setClosureModuleCell("attr_nodes", "15");
    try expectFailWith(&f, "exclude row 'p-tf'");
    try expectFailWith(&f, "with nonzero count 1");
}

test "unknown kind, family, ffi, intrinsic, metric refs and unknown prefixes rejected" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const cases = [_]struct { ref_text: []const u8, needle: []const u8 }{
        .{ .ref_text = "kind:expr:Littt", .needle = "unknown kind ref" },
        .{ .ref_text = "kind:bogus:Lit", .needle = "malformed kind ref" },
        .{ .ref_text = "kind:expr", .needle = "malformed kind ref" },
        .{ .ref_text = "family:NopeFamily", .needle = "unknown family 'NopeFamily'" },
        .{ .ref_text = "ffi:bogus_key", .needle = "unknown ffi key 'ffi:bogus_key'" },
        .{ .ref_text = "intrinsic:not_real", .needle = "unknown intrinsic 'not_real'" },
        .{ .ref_text = "metric:nonexistent_col", .needle = "unknown metric column 'nonexistent_col'" },
        .{ .ref_text = "metric:path", .needle = "invalid metric column 'path'" },
        .{ .ref_text = "metric:row_kind", .needle = "invalid metric column 'row_kind'" },
        .{ .ref_text = "metric:ns", .needle = "invalid metric column 'ns'" },
        .{ .ref_text = "manual", .needle = "unknown or malformed w1_ref 'manual'" },
        .{ .ref_text = "-", .needle = "unknown or malformed w1_ref '-'" },
        .{ .ref_text = "ast:expr:Lit", .needle = "unknown or malformed w1_ref" },
    };
    for (cases) |c| {
        var f = TestFixture.init(arena);
        const row = std.fmt.allocPrint(arena, "zz-unknown\tcore_syntax\t{s}\timplement\t4\tiResolved\tUnknown ref (SPEC §4)\n", .{c.ref_text}) catch unreachable;
        // Append without removing any existing coverage row.
        var buf: std.ArrayList(u8) = .empty;
        try buf.appendSlice(arena, f.matrix.items);
        try buf.appendSlice(arena, row);
        f.matrix = buf;
        f.sortMatrixLines();
        try expectFailWith(&f, c.needle);
    }
}

test "metric sums only module rows and rejects non-numeric module cell" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    var f = TestFixture.init(arena_state.allocator());
    // Manifest row carries linear_items=88; module sum must be 3 (not 91).
    f.replaceRefRow("metric:linear_items\timplement", "n-linear\townership_regions\tmetric:linear_items\texclude\t5\tiResolved\tCheck sum (SPEC §5)\n");
    try expectFailWith(&f, "with nonzero count 3");

    var f2 = TestFixture.init(arena_state.allocator());
    f2.setClosureModuleCell("linear_items", "12x");
    try expectFailWith(&f2, "non-numeric u64 metric in column 'linear_items'");
}

test "derive-families total mismatch rejected and category non-empty enforced" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    var f = TestFixture.init(arena_state.allocator());
    f.families =
        "family\tattr_arg_count\tstub_count\ttotal\tattr_files\tlast_segment\n" ++
        "Eq\t5\t0\t6\t3\tEq\tstd.Eq\n" ++
        "Unused\t0\t0\t0\t0\tUnused\tUnused\n" ++
        "std.Eq\t2\t1\t3\t2\tEq\tstd.Eq\n";
    try expectFailWith(&f, "attr_arg_count (5) + stub_count (0) != total (6)");

    var f2 = TestFixture.init(arena_state.allocator());
    f2.replaceRefRow("attr:llvm\texclude", "zd-asm\tcore_syntax\tattr:llvm\texclude\t7\tiResolved\tRecategorized (SPEC §4)\n");
    try expectFailWith(&f2, "category 'inline_asm' has zero rows");
}

test "cross-check mismatch between W1 tables detected" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    var f = TestFixture.init(arena_state.allocator());
    f.intrinsics =
        "intrinsic_name\tdecl_count\tin_registry\n" ++
        "rt_load_u8\t4\t1\n" ++
        "size_of\t10\t1\n";
    try expectFailWith(&f, "intrinsics.tsv decl_count sum vs closure.tsv intrinsic_decls");
}

test "ast-no-kind proofs succeed only on complete canonical 90-kind AST surface" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const f = makeAstNoKindFixture(arena);
    try expectOk(&f);

    var f2 = makeAstNoKindFixture(arena);
    f2.ast_kinds = buildFullExhaustiveAstKinds(arena, null, "WithTimeout");
    try expectFailWith(&f2, "missing canonical variant");

    var f3 = makeAstNoKindFixture(arena);
    f3.ast_kinds = buildFullExhaustiveAstKinds(arena, "AsmBlock", "WithTimeout");
    try expectFailWith(&f3, "ast-no-kind:asm disproven");

    var f4 = makeAstNoKindFixture(arena);
    f4.replaceRefRow("ast-no-kind:asm", "s-asm\tinline_asm\tast-no-kind:wat\texclude\t7\tiResolved\tBad key (SPEC §7)\n");
    try expectFailWith(&f4, "unknown ast-no-kind key 'wat'");
}

test "interp_test.bd Ordinary delta forbidden token scan passes clean source and catches dyn or let mut" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const f = TestFixture.init(arena_state.allocator());
    var inp = f.inputs();
    inp.interp_test_bd = "pub fn f(mut x: u64) -> u64 { x + 1 }\n";
    const ok = try validate(f.arena, inp);
    try t.expectEqual(@as(usize, 0), ok.issues.len);
    try t.expectEqual(@as(usize, 9), ok.summary.interp_words_checked);

    inp.interp_test_bd = "pub fn g(x: dyn Shape) -> u64 { 0 }\n";
    const bad = try validate(f.arena, inp);
    try t.expect(bad.issues.len > 0);
    var found = false;
    for (bad.issues) |m| {
        if (std.mem.indexOf(u8, m, "interp_test.bd") != null and std.mem.indexOf(u8, m, "'dyn'") != null) found = true;
    }
    try t.expect(found);

    inp.interp_test_bd = "// let mut marker in comment\n";
    const bad2 = try validate(f.arena, inp);
    try t.expect(bad2.issues.len > 0);
}

test "strict_w1_shape enforces exact 90 kinds, 8 ffi keys, and 1523/6 closure row split" {
    var arena_state = std.heap.ArenaAllocator.init(t.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const f = TestFixture.init(arena);
    var inp = f.inputs();
    inp.strict_w1_shape = true;
    const out = try validate(arena, inp);
    try t.expect(out.issues.len > 0);
    var saw_exhaustive = false;
    var saw_rows = false;
    for (out.issues) |m| {
        if (std.mem.indexOf(u8, m, "exhaustive over all 90") != null) saw_exhaustive = true;
        if (std.mem.indexOf(u8, m, "1,523 module rows and 6 manifest rows") != null) saw_rows = true;
    }
    try t.expect(saw_exhaustive);
    try t.expect(saw_rows);
}
