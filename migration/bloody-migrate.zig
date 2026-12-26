//! bloody-migrate — deterministic migration helpers for Blood -> Bloody.
//!
//! Usage:
//!   zig run migration/bloody-migrate.zig -- plan 1a|1b [--root DIR] [--verbose]
//!   zig run migration/bloody-migrate.zig -- apply 1a|1b [--root DIR] [--verbose] [--force]
//!   zig run migration/bloody-migrate.zig -- audit 1a|1b [--root DIR] [--verbose]
//!
//! `plan` and `audit` never write. `apply` refuses a dirty working tree unless
//! `--force` is passed. The source of truth for each rule is
//! migration/MAPPING.md; this file keeps the mechanical subset in sync.

const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

const Phase = enum { a, b };

const Counts = struct {
    paths: usize = 0,
    files: usize = 0,
    manifest: usize = 0,
    extension: usize = 0,
    cli: usize = 0,
    editor: usize = 0,
    display: usize = 0,
    path_refs: usize = 0,
    internal: usize = 0,
    env: usize = 0,
    symbols: usize = 0,
    hidden: usize = 0,
    tool_names: usize = 0,
    word: usize = 0,
};

const PlanItem = struct {
    old: []const u8,
    new: []const u8,
};

const Options = struct {
    phase: Phase,
    root: []const u8 = ".",
    verbose: bool = false,
    force: bool = false,
};

fn lessStr(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

fn lessPlan(_: void, a: PlanItem, b: PlanItem) bool {
    if (std.mem.eql(u8, a.new, b.new)) return std.mem.order(u8, a.old, b.old) == .lt;
    return std.mem.order(u8, a.new, b.new) == .lt;
}

fn isAsciiAlnum(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9');
}

fn isAsciiLetter(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z');
}

fn isWordChar(c: u8) bool {
    return isAsciiAlnum(c) or c == '_';
}

fn containsAny(haystack: []const u8, needles: []const []const u8) bool {
    for (needles) |n| {
        if (std.mem.indexOf(u8, haystack, n) != null) return true;
    }
    return false;
}

fn hasNul(data: []const u8) bool {
    return std.mem.indexOfScalar(u8, data, 0) != null;
}

fn joinPath(arena: Allocator, root: []const u8, rel: []const u8) ![]const u8 {
    if (root.len == 0 or std.mem.eql(u8, root, ".")) return try arena.dupe(u8, rel);
    return try std.mem.concat(arena, u8, &.{ root, "/", rel });
}

fn dirName(path: []const u8) ?[]const u8 {
    if (std.mem.lastIndexOfScalar(u8, path, '/')) |i| {
        if (i == 0) return "/";
        return path[0..i];
    }
    return null;
}

fn replaceAll(
    arena: Allocator,
    input: []const u8,
    needle: []const u8,
    repl: []const u8,
    count: *usize,
) ![]const u8 {
    if (needle.len == 0) return input;
    if (std.mem.indexOf(u8, input, needle) == null) return input;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, input, i, needle)) |pos| {
        try out.appendSlice(arena, input[i..pos]);
        try out.appendSlice(arena, repl);
        i = pos + needle.len;
        count.* += 1;
    }
    try out.appendSlice(arena, input[i..]);
    return out.items;
}

fn rep(
    arena: Allocator,
    input: []const u8,
    from: []const u8,
    to: []const u8,
    total: *usize,
) ![]const u8 {
    return replaceAll(arena, input, from, to, total);
}

/// Replace `from` with `to` only when the match is not already followed by the
/// `y` of an already-migrated `bloody` token. Used for prefix rules such as
/// `queries/blood` -> `queries/bloody` so repeated plan/apply runs stay
/// idempotent.
fn repUnlessFollowedByY(
    arena: Allocator,
    input: []const u8,
    from: []const u8,
    to: []const u8,
    count: *usize,
) ![]const u8 {
    if (from.len == 0) return input;
    if (std.mem.indexOf(u8, input, from) == null) return input;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, input, i, from)) |pos| {
        try out.appendSlice(arena, input[i..pos]);
        const after = pos + from.len;
        const next: u8 = if (after < input.len) input[after] else 0;
        if (next != 'y') {
            try out.appendSlice(arena, to);
            count.* += 1;
        } else {
            try out.appendSlice(arena, from);
        }
        i = after;
    }
    try out.appendSlice(arena, input[i..]);
    return out.items;
}

// ---------------------------------------------------------------------------
// Path rules
// ---------------------------------------------------------------------------

const path_exact_1a = [_][2][]const u8{
    .{ "editors/textmate/blood.tmLanguage.json", "editors/textmate/bloody.tmLanguage.json" },
    .{ "editors/nvim/ftdetect/blood.lua", "editors/nvim/ftdetect/bloody.lua" },
    .{ "docs/blood-defaults.md", "docs/bloody-defaults.md" },
    .{ "docs/blood-style.md", "docs/bloody-style.md" },
    .{ "docs/assets/blood.svg", "docs/assets/bloody.svg" },
};

fn replacePrefix(arena: Allocator, path: []const u8, from: []const u8, to: []const u8) !?[]const u8 {
    if (!std.mem.startsWith(u8, path, from)) return null;
    return try std.mem.concat(arena, u8, &.{ to, path[from.len..] });
}

/// Replace "blood"/"Blood" occurrences unless the next character is the `y`
/// of the already-renamed "bloody"/"Bloody" form. Idempotent across runs.
fn replaceBloodSubstr(arena: Allocator, input: []const u8, from: []const u8, to: []const u8, count: *usize) !struct { out: []const u8, changed: bool } {
    if (std.mem.indexOf(u8, input, from) == null) return .{ .out = input, .changed = false };
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    var changed = false;
    while (std.mem.indexOfPos(u8, input, i, from)) |pos| {
        try out.appendSlice(arena, input[i..pos]);
        const after = pos + from.len;
        const next: u8 = if (after < input.len) input[after] else 0;
        if (next != 'y') {
            try out.appendSlice(arena, to);
            count.* += 1;
            changed = true;
        } else {
            try out.appendSlice(arena, from);
        }
        i = after;
    }
    try out.appendSlice(arena, input[i..]);
    return .{ .out = if (changed) out.items else input, .changed = changed };
}

fn replacePrefixSegment(arena: Allocator, path: []const u8, from: []const u8, to: []const u8) !?[]const u8 {
    if (!std.mem.startsWith(u8, path, from)) return null;
    if (path.len != from.len and path[from.len] != '/') return null;
    return try std.mem.concat(arena, u8, &.{ to, path[from.len..] });
}

/// Phase 1a path mapping: extension + the user-facing editor/doc path renames.
fn mapPathA(arena: Allocator, path: []const u8) !?[]const u8 {
    if (try replacePrefix(arena, path, "editors/zed/languages/blood/", "editors/zed/languages/bloody/")) |p| return p;
    for (path_exact_1a) |pair| {
        if (std.mem.eql(u8, path, pair[0])) return try arena.dupe(u8, pair[1]);
    }
    if (std.mem.endsWith(u8, path, ".blood")) {
        return try std.mem.concat(arena, u8, &.{ path[0 .. path.len - ".blood".len], ".bd" });
    }
    return null;
}

/// Phase 1b path mapping: internal/tool paths -> bdc/bloody families.
fn mapPathB(arena: Allocator, path: []const u8) !?[]const u8 {
    if (try replacePrefix(arena, path, "apps/blood-", "apps/bdc-")) |p| return p;
    if (try replacePrefix(arena, path, "tools/blood-", "tools/bdc-")) |p| return p;
    if (try replacePrefix(arena, path, "bench/blood-test", "bench/bdc-test")) |p| return p;
    if (try replacePrefix(arena, path, ".github/actions/setup-blood", ".github/actions/setup-bdc")) |p| return p;
    if (try replacePrefixSegment(arena, path, "skills/blood", "skills/bloody")) |p| return p;
    var scratch: usize = 0;
    if (std.mem.startsWith(u8, path, "pkg/ui/") or std.mem.startsWith(u8, path, "site/")) {
        var cur = path;
        var changed = false;
        const r1 = try replaceBloodSubstr(arena, cur, "blood", "bloody", &scratch);
        if (r1.changed) {
            cur = r1.out;
            changed = true;
        }
        const r2 = try replaceBloodSubstr(arena, cur, "Blood", "Bloody", &scratch);
        if (r2.changed) {
            cur = r2.out;
            changed = true;
        }
        if (changed) return cur;
        return null;
    }
    var cur = path;
    var changed = false;
    const r1 = try replaceBloodSubstr(arena, cur, "blood", "bloody", &scratch);
    if (r1.changed) {
        cur = r1.out;
        changed = true;
    }
    const r2 = try replaceBloodSubstr(arena, cur, "Blood", "Bloody", &scratch);
    if (r2.changed) {
        cur = r2.out;
        changed = true;
    }
    if (changed) return cur;
    return null;
}

fn mapPath(arena: Allocator, phase: Phase, path: []const u8) !?[]const u8 {
    return switch (phase) {
        .a => try mapPathA(arena, path),
        .b => try mapPathB(arena, path),
    };
}

// ---------------------------------------------------------------------------
// Exemptions
// ---------------------------------------------------------------------------

fn isHistoricalOrMeta(path: []const u8) bool {
    const exact = [_][]const u8{
        "ROADMAP.md",
        "OLD_GUIDELINES.md",
        "LICENSE",
        "README.md",
        "UNICODE-LICENSE.txt",
    };
    for (exact) |p| if (std.mem.eql(u8, path, p)) return true;
    if (std.mem.startsWith(u8, path, "migration/")) return true;
    if (std.mem.eql(u8, path, "tools/stage-bootstrap-ws.sh")) return true;
    if (std.mem.eql(u8, path, "tools/stage-bootstrap-ws-test.sh")) return true;
    if (std.mem.eql(u8, path, "tools/stage-tool-ws.sh")) return true;
    if (std.mem.eql(u8, path, "tools/stage-tool-ws-test.sh")) return true;
    if (std.mem.eql(u8, path, ".github/release/seed.sh")) return true;
    if (std.mem.eql(u8, path, "tools/release-tarball-lib.sh")) return true;
    return false;
}

fn isDocPath(path: []const u8) bool {
    return std.mem.endsWith(u8, path, ".md") or
        std.mem.endsWith(u8, path, ".txt") or
        std.mem.endsWith(u8, path, ".tsv");
}

fn isCodeLikePath(path: []const u8) bool {
    const exts = [_][]const u8{
        ".blood", ".bd",  ".sh",   ".bash", ".zsh",  ".ps1",  ".yml", ".yaml",
        ".ts",    ".tsx", ".js",   ".mjs",  ".json", ".toml", ".ini", ".c",
        ".h",     ".m",   ".java", ".rs",   ".go",   ".lua",  ".scm", ".py",
        ".sql",
    };
    for (exts) |e| if (std.mem.endsWith(u8, path, e)) return true;
    return false;
}

fn isInstallPath(path: []const u8) bool {
    return std.mem.startsWith(u8, path, "tools/install/");
}

/// Files that intentionally retain old-name tokens in Phase 1b:
/// - seed-window release/CI files that feed the pinned v0.0.21 seed (old `blood`
///   binary/entry/env spellings must stay for the oracle window), including the
///   Depot CI mirrors of the GitHub workflows under `.depot/`;
/// - legacy `.blood` fail-closed cache/store guards and their test fixtures, including the
///   `.BLOOD` edit-path rejection in `span_apply_tests.bd`;
/// - `mac_smoke_tests.bd`: a label that the trim/cap check measures, so renaming it changes
///   what the test measures. It waits for a macOS run (PHASE-1-RESIDUE.md, C6).
fn isPhase1bPathException(path: []const u8) bool {
    const exact = [_][]const u8{
        ".github/release/build.sh",
        ".github/actions/build-bdc-final/action.yml",
        ".github/workflows/bconform.yml",
        ".github/workflows/bench-receipts.yml",
        ".github/workflows/bsqlite-trust.yml",
        ".github/workflows/ci.yml",
        ".github/workflows/compiler-release.yml",
        ".github/workflows/crypto-binsec.yml",
        ".github/workflows/crypto-ctgrind.yml",
        ".github/workflows/crypto-limbo.yml",
        ".github/workflows/crypto-wycheproof.yml",
        ".github/workflows/tool-windows-release.yml",
        ".github/workflows/windows.yml",
        ".depot/actions/build-bdc-final/action.yml",
        ".depot/workflows/bconform.yml",
        ".depot/workflows/bench-receipts.yml",
        ".depot/workflows/bsqlite-trust.yml",
        ".depot/workflows/ci.yml",
        ".depot/workflows/compiler-release-check.yml",
        ".depot/workflows/crypto-binsec.yml",
        ".depot/workflows/crypto-ctgrind.yml",
        ".depot/workflows/crypto-limbo.yml",
        ".depot/workflows/crypto-wycheproof.yml",
        ".depot/workflows/w6-pilot-proof.yml",
        "tools/build-linux-compiler-release.sh",
        "tools/build-linux-tarballs.sh",
        "compiler/drive/cache/roots.bd",
        "compiler/drive/cache/cache_tests.bd",
        "compiler/drive_core/workspace/manifest.bd",
        "compiler/drive_core/workspace/manifest_tests.bd",
        "compiler/drive/span_apply_tests.bd",
        "pkg/ui/mac_smoke_tests.bd",
    };
    for (exact) |p| if (std.mem.eql(u8, path, p)) return true;
    return false;
}

/// C6 residue scope (migration/PHASE-1-RESIDUE.md): a tracked file that no exemption covers
/// must not contain a bare `blood` word. Benchmark receipts are historical records.
fn isResidueScope(path: []const u8) bool {
    if (std.mem.startsWith(u8, path, "bench/receipts/")) return false;
    return !isHistoricalOrMeta(path) and !isPhase1bPathException(path);
}

/// Whether `data` contains `blood` as a whole word, ASCII case-insensitively. `_` and letters
/// continue a word, so `bloody`, `blood_core` and `__blood_rt` do not match, and `x.blood` does.
fn hasBloodWord(data: []const u8) bool {
    const word = "blood";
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

// ---------------------------------------------------------------------------
// Phase 1a content rules
// ---------------------------------------------------------------------------

const extension_cues = [_][]const u8{
    "ends_with",     "starts_with", "endsWith",   "startsWith", "extensions",
    "path_suffixes", "file-types",  "file_types", "glob",       "suffix",
};

const hidden_cues = [_][]const u8{
    "store",   "cache",     "hidden",      "directory", "dir", "skip", "excluding",
    "exclude", "Test-Path", "Remove-Item", "temp",      "tmp",
};

fn inLineComment(data: []const u8, at: usize) bool {
    var start = at;
    while (start > 0 and data[start - 1] != '\n') : (start -= 1) {}
    var i = start;
    while (i + 1 < at) : (i += 1) {
        if (data[i] == '/' and data[i + 1] == '/') return true;
    }
    return false;
}

fn lineAround(data: []const u8, at: usize) []const u8 {
    var start = at;
    while (start > 0 and data[start - 1] != '\n') : (start -= 1) {}
    var end = at;
    while (end < data.len and data[end] != '\n') : (end += 1) {}
    return data[start..end];
}

/// Whether a `.blood` token at `at` is a source-extension reference rather than
/// the legacy hidden `.blood` store directory or a `.blood-*` hidden name.
fn extensionShouldReplace(data: []const u8, at: usize, path: []const u8) bool {
    const prev: u8 = if (at > 0) data[at - 1] else 0;
    const next_idx = at + ".blood".len;
    const next: u8 = if (next_idx < data.len) data[next_idx] else 0;

    if (isAsciiAlnum(next) or next == '_') return false;
    if (next == '-') return false;
    if (prev == '/' or prev == '\\' or prev == '~') return false;
    if (next == '/') return isWordChar(prev) or prev == '*';

    const line = lineAround(data, at);
    // In `.bd` sources, an unquoted code identifier `.blood` without an
    // extension cue is a reviewed member access (`s.blood`, `opts.blood`,
    // `id.blood()`), not a file extension; leave it for the Phase 1b cutover.
    const close_prev = prev == ')' or prev == ']' or prev == '}';
    if (std.mem.endsWith(u8, path, ".bd") and !containsAny(line, &extension_cues) and
        !inLineComment(data, at) and (isWordChar(prev) or close_prev) and
        (close_prev or (next != 0 and next != '\n' and next != '\r')) and
        next != '"' and next != '\'' and next != '`' and next != '/' and next != '\\' and next != '*')
    {
        return false;
    }

    if (isWordChar(prev) or prev == '*' or prev == ')' or prev == ']' or prev == '}') return true;

    if (containsAny(line, &extension_cues)) return true;

    if (std.mem.startsWith(u8, path, "editors/")) return true;

    if (isDocPath(path)) {
        if (containsAny(line, &hidden_cues)) return false;
        return true;
    }

    // In source/config keep ambiguous standalone ".blood" (usually the hidden
    // store directory) for the Phase 1b state cutover; audit reports leftovers.
    return false;
}

fn rewriteExtensions(arena: Allocator, input: []const u8, path: []const u8, count: *usize) ![]const u8 {
    if (std.mem.indexOf(u8, input, ".blood") == null) return input;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, input, i, ".blood")) |pos| {
        try out.appendSlice(arena, input[i..pos]);
        if (extensionShouldReplace(input, pos, path)) {
            try out.appendSlice(arena, ".bd");
            count.* += 1;
        } else {
            try out.appendSlice(arena, ".blood");
        }
        i = pos + ".blood".len;
    }
    try out.appendSlice(arena, input[i..]);
    return out.items;
}

const cli_verbs = [_][]const u8{
    "new",   "check", "test",      "build", "run", "lint",  "map",    "show", "profile",
    "bench", "pkg",   "toolchain", "guide", "lsp", "cache", "update", "fmt",  "list",
};

fn isCliVerbAfterSpace(data: []const u8, at: usize) bool {
    var i = at;
    var saw_ws = false;
    while (i < data.len and (data[i] == ' ' or data[i] == '\t')) : (i += 1) saw_ws = true;
    if (!saw_ws or i >= data.len) return false;
    if (data[i] == '-') return true;
    var end = i;
    while (end < data.len and (isAsciiLetter(data[end]) or data[end] == '-' or data[end] == '_')) : (end += 1) {}
    if (end == i) return false;
    const word = data[i..end];
    for (cli_verbs) |v| if (std.mem.eql(u8, word, v)) return true;
    return false;
}

fn prevAllowsCli(prev: u8) bool {
    if (prev == 0) return true;
    return switch (prev) {
        ' ', '\t', '\n', '\r', '`', '"', '\'', '(', '[', '{', ';', '&', '|', ',', ':', '>' => true,
        else => false,
    };
}

fn nextAllowsCli(next: u8) bool {
    if (next == 0) return true;
    return switch (next) {
        ' ', '\t', '\n', '\r', '`', '"', '\'', ')', ']', '}', ';', ',', ':', '>', '\\' => true,
        else => false,
    };
}

fn rewriteCliWords(arena: Allocator, input: []const u8, count: *usize) ![]const u8 {
    if (std.mem.indexOf(u8, input, "blood") == null) return input;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, input, i, "blood")) |pos| {
        try out.appendSlice(arena, input[i..pos]);
        const prev: u8 = if (pos > 0) input[pos - 1] else 0;
        const next: u8 = if (pos + 5 < input.len) input[pos + 5] else 0;
        if (prevAllowsCli(prev) and nextAllowsCli(next) and isCliVerbAfterSpace(input, pos + 5)) {
            try out.appendSlice(arena, "bdc");
            count.* += 1;
        } else {
            try out.appendSlice(arena, "blood");
        }
        i = pos + 5;
    }
    try out.appendSlice(arena, input[i..]);
    return out.items;
}

fn rewriteBloodDisplay(arena: Allocator, input: []const u8, count: *usize) ![]const u8 {
    if (std.mem.indexOf(u8, input, "Blood") == null) return input;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, input, i, "Blood")) |pos| {
        try out.appendSlice(arena, input[i..pos]);
        const prev: u8 = if (pos > 0) input[pos - 1] else 0;
        const next: u8 = if (pos + 5 < input.len) input[pos + 5] else 0;
        if (prev != '.' and !isAsciiLetter(prev) and !isAsciiLetter(next)) {
            try out.appendSlice(arena, "Bloody");
            count.* += 1;
        } else {
            try out.appendSlice(arena, "Blood");
        }
        i = pos + 5;
    }
    try out.appendSlice(arena, input[i..]);
    return out.items;
}

const path_ref_1a = [_][2][]const u8{
    .{ "docs/blood-defaults.md", "docs/bloody-defaults.md" },
    .{ "docs/blood-style.md", "docs/bloody-style.md" },
    .{ "docs/assets/blood.svg", "docs/assets/bloody.svg" },
    .{ "blood-defaults.md", "bloody-defaults.md" },
    .{ "blood-style.md", "bloody-style.md" },
    .{ "blood.svg", "bloody.svg" },
    .{ "blood.tmLanguage.json", "bloody.tmLanguage.json" },
    .{ "ftdetect/blood.lua", "ftdetect/bloody.lua" },
    .{ "languages/blood/", "languages/bloody/" },
};

/// Replace `source.blood` -> `source.bloody` only when it is not already the
/// `source.bloody` scope (idempotent across repeated plan/apply runs).
fn replaceSourceBlood(arena: Allocator, input: []const u8, count: *usize) ![]const u8 {
    const needle = "source.blood";
    if (std.mem.indexOf(u8, input, needle) == null) return input;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, input, i, needle)) |pos| {
        try out.appendSlice(arena, input[i..pos]);
        const after = pos + needle.len;
        const next: u8 = if (after < input.len) input[after] else 0;
        if (!isAsciiLetter(next)) {
            try out.appendSlice(arena, "source.bloody");
            count.* += 1;
        } else {
            try out.appendSlice(arena, needle);
        }
        i = after;
    }
    try out.appendSlice(arena, input[i..]);
    return out.items;
}

fn transformEditors(arena: Allocator, path: []const u8, input: []const u8, counts: *Counts) ![]const u8 {
    if (!std.mem.startsWith(u8, path, "editors/")) return input;
    if (std.mem.endsWith(u8, path, "LICENSE")) return input;
    var cur = input;
    // Extension metadata and path values first, then scope/grammar identifiers.
    cur = try rep(arena, cur, "[\".blood\"]", "[\".bd\"]", &counts.extension);
    cur = try rep(arena, cur, "\"file-types\": [\n        \"blood\"\n      ]", "\"file-types\": [\n        \"bd\"\n      ]", &counts.extension);
    cur = try rep(arena, cur, "path_suffixes = [\"blood\"]", "path_suffixes = [\"bd\"]", &counts.editor);
    cur = try rep(arena, cur, "blood = \"blood\"", "bd = \"bloody\"", &counts.editor);
    cur = try repUnlessFollowedByY(arena, cur, "blood-lang", "bloody-lang", &counts.editor);
    cur = try rep(arena, cur, ".blood\"", ".bloody\"", &counts.editor);
    cur = try rep(arena, cur, "\"blood\"", "\"bloody\"", &counts.editor);
    cur = try repUnlessFollowedByY(arena, cur, "[grammars.blood]", "[grammars.bloody]", &counts.editor);
    cur = try rep(arena, cur, "grammar = \"blood\"", "grammar = \"bloody\"", &counts.editor);
    cur = try rep(arena, cur, "id = \"blood\"", "id = \"bloody\"", &counts.editor);
    cur = try repUnlessFollowedByY(arena, cur, "parser_config.blood", "parser_config.bloody", &counts.editor);
    cur = try repUnlessFollowedByY(arena, cur, "parsers\").blood", "parsers\").bloody", &counts.editor);
    cur = try repUnlessFollowedByY(arena, cur, "queries/blood", "queries/bloody", &counts.editor);
    cur = try repUnlessFollowedByY(arena, cur, "TSInstall blood", "TSInstall bloody", &counts.editor);
    cur = try repUnlessFollowedByY(arena, cur, "blood.nvim", "bloody.nvim", &counts.editor);
    cur = try rewriteBloodDisplay(arena, cur, &counts.display);
    cur = try rewriteExtensions(arena, cur, path, &counts.extension);
    return cur;
}

fn transformContentA(arena: Allocator, path: []const u8, input: []const u8, counts: *Counts) ![]const u8 {
    if (isHistoricalOrMeta(path)) return input;
    if (hasNul(input)) return input;

    var cur = input;

    // Ordered path-reference and manifest-name tokens.
    for (path_ref_1a) |pair| {
        cur = try rep(arena, cur, pair[0], pair[1], &counts.path_refs);
    }
    cur = try replaceSourceBlood(arena, cur, &counts.path_refs);
    cur = try rep(arena, cur, "package.blood", "package.bd", &counts.manifest);
    cur = try rep(arena, cur, "workspace.blood", "workspace.bd", &counts.manifest);

    // CLI name / dev binary naming (installer scripts stay manual-review).
    if (!isInstallPath(path)) {
        cur = try rep(arena, cur, "DRIVE_CLI_NAME: str = \"blood\"", "DRIVE_CLI_NAME: str = \"bdc\"", &counts.cli);
        cur = try rep(arena, cur, "blood-dev", "bdc-dev", &counts.cli);
        cur = try rewriteCliWords(arena, cur, &counts.cli);
    }

    if (std.mem.startsWith(u8, path, "editors/")) {
        cur = try transformEditors(arena, path, cur, counts);
    } else {
        cur = try rewriteExtensions(arena, cur, path, &counts.extension);
    }

    if (isDocPath(path) and std.mem.startsWith(u8, path, "editors/") == false) {
        cur = try rewriteBloodDisplay(arena, cur, &counts.display);
    } else if (std.mem.startsWith(u8, path, "editors/") and std.mem.endsWith(u8, path, ".md")) {
        cur = try rewriteBloodDisplay(arena, cur, &counts.display);
    }

    if (!std.mem.eql(u8, cur, input)) counts.files += 1;
    return cur;
}

// ---------------------------------------------------------------------------
// Phase 1b content rules
// ---------------------------------------------------------------------------

const explicit_1b = [_][2][]const u8{
    .{ ".github/actions/setup-blood", ".github/actions/setup-bdc" },
    .{ "setup-blood", "setup-bdc" },
    .{ "blood-loc", "bdc-loc" },
    .{ "blood-sd", "bdc-sd" },
    .{ "blood-tools", "bdc-tools" },
    .{ "blood-suggest", "bdc-suggest" },
    .{ "blood-swift", "bdc-swift" },
    .{ "blood-test", "bdc-test" },
    .{ "blood-dev", "bdc-dev" },
    .{ "blood-style", "bloody-style" },
    .{ "blood-defaults", "bloody-defaults" },
    .{ "blood.svg", "bloody.svg" },
    .{ "blood-lang.org", "bloody.dev" },
    .{ "anomalyco/blood", "awfixer/bloody" },
};

fn rewriteHiddenBlood(arena: Allocator, input: []const u8, count: *usize) ![]const u8 {
    if (std.mem.indexOf(u8, input, ".blood") == null) return input;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, input, i, ".blood")) |pos| {
        try out.appendSlice(arena, input[i..pos]);
        const after = pos + ".blood".len;
        const next: u8 = if (after < input.len) input[after] else 0;
        if (!isAsciiAlnum(next) and next != '_') {
            try out.appendSlice(arena, ".bdc");
            count.* += 1;
        } else {
            try out.appendSlice(arena, ".blood");
        }
        i = after;
    }
    try out.appendSlice(arena, input[i..]);
    return out.items;
}

fn rewriteBloodWord(arena: Allocator, input: []const u8, count: *usize) ![]const u8 {
    if (std.mem.indexOf(u8, input, "blood") == null) return input;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, input, i, "blood")) |pos| {
        try out.appendSlice(arena, input[i..pos]);
        const prev: u8 = if (pos > 0) input[pos - 1] else 0;
        const after = pos + 5;
        const next: u8 = if (after < input.len) input[after] else 0;
        const prev_ok = !(isAsciiLetter(prev) or (prev >= '0' and prev <= '9') or prev == '_' or prev == '.' or prev == '-');
        const next_ok = !(next >= 'a' and next <= 'z') and next != '_' and next != '-' and next != '.';
        if (prev_ok and next_ok) {
            try out.appendSlice(arena, "bloody");
            count.* += 1;
        } else {
            try out.appendSlice(arena, "blood");
        }
        i = after;
    }
    try out.appendSlice(arena, input[i..]);
    return out.items;
}

fn transformSiteAll(arena: Allocator, input: []const u8, counts: *Counts) ![]const u8 {
    var cur = input;
    cur = (try replaceBloodSubstr(arena, cur, "blood", "bloody", &counts.word)).out;
    cur = (try replaceBloodSubstr(arena, cur, "Blood", "Bloody", &counts.display)).out;
    return cur;
}

fn transformUiAll(arena: Allocator, input: []const u8, counts: *Counts) ![]const u8 {
    var cur = input;
    cur = (try replaceBloodSubstr(arena, cur, "blood", "bloody", &counts.word)).out;
    cur = (try replaceBloodSubstr(arena, cur, "Blood", "Bloody", &counts.display)).out;
    return cur;
}

fn transformContentB(arena: Allocator, path: []const u8, input: []const u8, counts: *Counts) ![]const u8 {
    if (isHistoricalOrMeta(path)) return input;
    if (isPhase1bPathException(path)) return input;
    if (hasNul(input)) return input;

    if (std.mem.startsWith(u8, path, "site/") or std.mem.startsWith(u8, path, "pkg/ui/")) {
        var pre = input;
        for (explicit_1b) |pair| {
            pre = try rep(arena, pre, pair[0], pair[1], &counts.tool_names);
        }
        const out = if (std.mem.startsWith(u8, path, "site/"))
            try transformSiteAll(arena, pre, counts)
        else
            try transformUiAll(arena, pre, counts);
        if (!std.mem.eql(u8, out, input)) counts.files += 1;
        return out;
    }

    var cur = input;
    for (explicit_1b) |pair| {
        cur = try rep(arena, cur, pair[0], pair[1], &counts.tool_names);
    }
    cur = try rep(arena, cur, "__blood_", "__bloody_", &counts.symbols);
    cur = try rep(arena, cur, "@blood$$", "@bloody$$", &counts.symbols);
    cur = try rep(arena, cur, "blood_", "bloody_", &counts.internal);
    cur = try rep(arena, cur, "BLOOD_", "BDC_", &counts.env);
    cur = try rep(arena, cur, "blood.", "bloody.", &counts.internal);
    cur = try rewriteHiddenBlood(arena, cur, &counts.hidden);
    cur = try rep(arena, cur, "blood-", "bdc-", &counts.tool_names);
    cur = try rewriteBloodWord(arena, cur, &counts.word);
    cur = try rewriteBloodDisplay(arena, cur, &counts.display);

    if (!std.mem.eql(u8, cur, input)) counts.files += 1;
    return cur;
}

fn transformContent(arena: Allocator, phase: Phase, path: []const u8, input: []const u8, counts: *Counts) ![]const u8 {
    return switch (phase) {
        .a => try transformContentA(arena, path, input, counts),
        .b => try transformContentB(arena, path, input, counts),
    };
}

// ---------------------------------------------------------------------------
// Git / filesystem helpers
// ---------------------------------------------------------------------------

fn printOut(io: Io, arena: Allocator, comptime fmt: []const u8, args: anytype) !void {
    const s = try std.fmt.allocPrint(arena, fmt, args);
    try Io.File.stdout().writeStreamingAll(io, s);
}

fn gitRun(arena: Allocator, io: Io, root: []const u8, extra: []const []const u8) !?[]const u8 {
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(arena, &.{ "git", "-C", root });
    try argv.appendSlice(arena, extra);
    const res = try std.process.run(arena, io, .{ .argv = argv.items });
    if (!res.term.success()) return null;
    return res.stdout;
}

fn gitLsFiles(arena: Allocator, io: Io, root: []const u8) ![]const []const u8 {
    const stdout = (try gitRun(arena, io, root, &.{ "ls-files", "-z" })) orelse return error.GitFailed;
    var files: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, stdout, 0);
    while (it.next()) |p| {
        if (p.len > 0) try files.append(arena, p);
    }
    std.mem.sort([]const u8, files.items, {}, lessStr);
    return files.items;
}

fn ensureClean(arena: Allocator, io: Io, root: []const u8) !bool {
    const out = (try gitRun(arena, io, root, &.{ "status", "--porcelain" })) orelse return error.GitFailed;
    return out.len == 0;
}

fn readWhole(arena: Allocator, io: Io, path: []const u8) ![]u8 {
    return try Io.Dir.cwd().readFileAlloc(io, path, arena, .unlimited);
}

fn pathExists(io: Io, path: []const u8) bool {
    _ = Io.Dir.cwd().statFile(io, path, .{}) catch return false;
    return true;
}

fn writeWhole(io: Io, path: []const u8, data: []const u8) !void {
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = data });
}

fn printCounts(io: Io, arena: Allocator, phase: Phase, counts: Counts, files: usize) !void {
    try printOut(io, arena, "phase {s}: scanned {d} files\n", .{ if (phase == .a) "1a" else "1b", files });
    try printOut(io, arena, "  path renames: {d}\n", .{counts.paths});
    try printOut(io, arena, "  content-changed files: {d}\n", .{counts.files});
    if (phase == .a) {
        try printOut(io, arena, "  manifest tokens: {d}; path refs: {d}; extension tokens: {d}\n", .{ counts.manifest, counts.path_refs, counts.extension });
        try printOut(io, arena, "  CLI tokens: {d}; editor tokens: {d}; display tokens: {d}\n", .{ counts.cli, counts.editor, counts.display });
    } else {
        try printOut(io, arena, "  internal: {d}; symbols: {d}; env: {d}; hidden: {d}; tool names: {d}; word/display: {d}/{d}\n", .{
            counts.internal, counts.symbols, counts.env, counts.hidden, counts.tool_names, counts.word, counts.display,
        });
    }
}

const RunResult = struct {
    counts: Counts,
    plans: []PlanItem,
    files_scanned: usize,
    changed_contents: usize,
    residue: []const []const u8,
};

fn computePlan(
    arena: Allocator,
    gpa: Allocator,
    io: Io,
    phase: Phase,
    root: []const u8,
) !RunResult {
    const files = try gitLsFiles(arena, io, root);
    var counts: Counts = .{};
    var plans: std.ArrayList(PlanItem) = .empty;
    var changed_contents: usize = 0;
    var residue: std.ArrayList([]const u8) = .empty;

    for (files) |rel| {
        const new_rel = (try mapPath(arena, phase, rel)) orelse rel;
        if (!std.mem.eql(u8, new_rel, rel)) {
            counts.paths += 1;
            try plans.append(arena, .{ .old = rel, .new = new_rel });
        }
        const full = try joinPath(arena, root, rel);
        var file_arena = std.heap.ArenaAllocator.init(gpa);
        defer file_arena.deinit();
        const fa = file_arena.allocator();
        const data = readWhole(fa, io, full) catch |err| {
            if (err == error.FileNotFound) continue;
            return err;
        };
        const out = try transformContent(fa, phase, rel, data, &counts);
        if (!std.mem.eql(u8, out, data)) changed_contents += 1;
        if (phase == .b and isResidueScope(rel) and !hasNul(data) and hasBloodWord(data)) {
            try residue.append(arena, rel);
        }
    }

    std.mem.sort(PlanItem, plans.items, {}, lessPlan);
    // Collision / existence checks.
    var prev: ?[]const u8 = null;
    for (plans.items) |item| {
        if (prev) |p| {
            if (std.mem.eql(u8, p, item.new)) return error.PathCollision;
        }
        prev = item.new;
        const full_new = try joinPath(arena, root, item.new);
        if (pathExists(io, full_new)) return error.DestinationExists;
    }

    return .{
        .counts = counts,
        .plans = plans.items,
        .files_scanned = files.len,
        .changed_contents = changed_contents,
        .residue = residue.items,
    };
}

fn applyPlan(arena: Allocator, gpa: Allocator, io: Io, phase: Phase, root: []const u8) !void {
    const files = try gitLsFiles(arena, io, root);
    const cwd = Io.Dir.cwd();

    // Rename paths first (directory creation included).
    for (files) |rel| {
        const new_rel = (try mapPath(arena, phase, rel)) orelse continue;
        const full_old = try joinPath(arena, root, rel);
        const full_new = try joinPath(arena, root, new_rel);
        if (dirName(full_new)) |parent| {
            if (!std.mem.eql(u8, parent, "/") and parent.len > 0) try cwd.createDirPath(io, parent);
        }
        try Io.Dir.rename(cwd, full_old, cwd, full_new, io);
    }

    // Rewrite content in place at the new paths.
    for (files) |rel| {
        const new_rel = (try mapPath(arena, phase, rel)) orelse rel;
        const full_new = try joinPath(arena, root, new_rel);
        var file_arena = std.heap.ArenaAllocator.init(gpa);
        defer file_arena.deinit();
        const fa = file_arena.allocator();
        const data = readWhole(fa, io, full_new) catch |err| {
            if (err == error.FileNotFound) continue;
            return err;
        };
        var counts: Counts = .{};
        const out = try transformContent(fa, phase, new_rel, data, &counts);
        if (!std.mem.eql(u8, out, data)) {
            try writeWhole(io, full_new, out);
        }
    }
}

// ---------------------------------------------------------------------------
// CLI
// ---------------------------------------------------------------------------

const usage_text =
    \\usage: bloody-migrate <plan|apply|audit> <1a|1b> [--root DIR] [--verbose] [--force]
    \\  plan   show path/content changes without writing
    \\  apply  apply path/content rules to the working tree
    \\  audit  exit 1 if mechanical migration work for the phase remains
    \\  --force  allow apply on a dirty working tree
    \\
;

fn parsePhase(s: []const u8) ?Phase {
    if (std.mem.eql(u8, s, "1a") or std.mem.eql(u8, s, "a")) return .a;
    if (std.mem.eql(u8, s, "1b") or std.mem.eql(u8, s, "b")) return .b;
    return null;
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const io = init.io;
    const argv = try init.minimal.args.toSlice(arena);
    if (argv.len < 3) {
        try Io.File.stderr().writeStreamingAll(io, usage_text);
        return 2;
    }
    const cmd = argv[1];
    const phase = parsePhase(argv[2]) orelse {
        try Io.File.stderr().writeStreamingAll(io, usage_text);
        return 2;
    };
    var opts: Options = .{ .phase = phase };
    var i: usize = 3;
    while (i < argv.len) : (i += 1) {
        const arg: []const u8 = argv[i];
        if (std.mem.eql(u8, arg, "--verbose")) {
            opts.verbose = true;
        } else if (std.mem.eql(u8, arg, "--force")) {
            opts.force = true;
        } else if (std.mem.eql(u8, arg, "--root")) {
            if (i + 1 >= argv.len) {
                try Io.File.stderr().writeStreamingAll(io, "bloody-migrate: --root requires a directory\n");
                return 2;
            }
            i += 1;
            opts.root = argv[i];
        } else {
            try printOut(io, arena, "bloody-migrate: unknown argument '{s}'\n", .{arg});
            try Io.File.stderr().writeStreamingAll(io, usage_text);
            return 2;
        }
    }

    const is_plan = std.mem.eql(u8, cmd, "plan");
    const is_apply = std.mem.eql(u8, cmd, "apply");
    const is_audit = std.mem.eql(u8, cmd, "audit");
    if (!is_plan and !is_apply and !is_audit) {
        try Io.File.stderr().writeStreamingAll(io, usage_text);
        return 2;
    }

    if (is_apply and !opts.force) {
        const clean = ensureClean(arena, io, opts.root) catch |err| {
            try printOut(io, arena, "bloody-migrate: cannot inspect git state: {s}\n", .{@errorName(err)});
            return 2;
        };
        if (!clean) {
            try printOut(io, arena, "bloody-migrate: working tree is not clean (commit/stash first or pass --force)\n", .{});
            return 2;
        }
    }

    if (is_plan or is_audit) {
        const result = computePlan(arena, init.gpa, io, opts.phase, opts.root) catch |err| {
            try printOut(io, arena, "bloody-migrate: {s}\n", .{@errorName(err)});
            return 2;
        };
        try printCounts(io, arena, opts.phase, result.counts, result.files_scanned);
        if (opts.verbose) {
            for (result.plans) |item| try printOut(io, arena, "  mv {s} -> {s}\n", .{ item.old, item.new });
        }
        if (is_audit) {
            for (result.residue) |path| try printOut(io, arena, "residue: {s}\n", .{path});
            const remaining = result.counts.paths + result.changed_contents + result.residue.len;
            if (remaining > 0) return 1;
            try printOut(io, arena, "audit {s}: clean (mechanical rules{s})\n", .{
                if (opts.phase == .a) "1a" else "1b",
                if (opts.phase == .b) " and residue" else "",
            });
            return 0;
        }
        return 0;
    }

    _ = computePlan(arena, init.gpa, io, opts.phase, opts.root) catch |err| {
        try printOut(io, arena, "bloody-migrate: pre-apply validation failed: {s}\n", .{@errorName(err)});
        return 2;
    };
    applyPlan(arena, init.gpa, io, opts.phase, opts.root) catch |err| {
        try printOut(io, arena, "bloody-migrate: apply failed: {s}\n", .{@errorName(err)});
        return 2;
    };
    const add_out = gitRun(arena, io, opts.root, &.{ "add", "-A" }) catch |err| {
        try printOut(io, arena, "bloody-migrate: git add failed: {s}\n", .{@errorName(err)});
        return 2;
    };
    if (add_out == null) {
        try printOut(io, arena, "bloody-migrate: git add -A exited non-zero\n", .{});
        return 2;
    }
    const after = computePlan(arena, init.gpa, io, opts.phase, opts.root) catch |err| {
        try printOut(io, arena, "bloody-migrate: post-apply check failed: {s}\n", .{@errorName(err)});
        return 2;
    };
    try printOut(io, arena, "applied phase {s}: remaining path changes {d}, content-changed files {d}\n", .{
        if (opts.phase == .a) "1a" else "1b", after.counts.paths, after.changed_contents,
    });
    return 0;
}

// ---------------------------------------------------------------------------
// Unit tests
// ---------------------------------------------------------------------------

test "extension scanner preserves hidden state and internal identifiers" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var c: usize = 0;
    const src =
        \\// a.blood and *.blood and "foo.blood" become .bd
        \\// but .blood/store, ~/.blood, .blood-db, .blood_alloc, .blood-focus stay
        \\// and a.pb.blood/dir becomes a.pb.bd/dir
        \\if file.ends_with(".blood") {}
        \\const d = ".blood/store";
        \\
    ;
    const out = try rewriteExtensions(a, src, "compiler/example.blood", &c);
    try std.testing.expect(std.mem.indexOf(u8, out, "a.bd and *.bd") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "\"foo.bd\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, ".blood/store") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "~/.blood") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, ".blood-db") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, ".blood_alloc") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "a.pb.bd/dir") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "ends_with(\".bd\")") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "const d = \".blood/store\"") != null);
    try std.testing.expect(c > 0);
}

test "1a paths and content" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    try std.testing.expectEqualStrings("compiler/a.bd", (try mapPathA(a, "compiler/a.blood")).?);
    try std.testing.expectEqualStrings("package.bd", (try mapPathA(a, "package.blood")).?);
    try std.testing.expectEqualStrings("editors/zed/languages/bloody/config.toml", (try mapPathA(a, "editors/zed/languages/blood/config.toml")).?);
    try std.testing.expectEqualStrings("editors/textmate/bloody.tmLanguage.json", (try mapPathA(a, "editors/textmate/blood.tmLanguage.json")).?);
    try std.testing.expect((try mapPathA(a, "compiler/a.bloodx")) == null);

    var counts: Counts = .{};
    const src =
        \\// package.blood and workspace.blood
        \\DRIVE_CLI_NAME: str = "blood"
        \\foo = ".blood/store"
        \\// run: blood build app.blood
        \\/// Blood language support in a.blood
        \\
    ;
    const out = try transformContentA(a, "docs/guide/example.md", src, &counts);
    try std.testing.expect(std.mem.indexOf(u8, out, "package.bd") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "workspace.bd") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "DRIVE_CLI_NAME: str = \"bdc\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, ".blood/store") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "bdc build app.bd") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "Bloody language support") != null);

    // Historical/archive and bridge files are never rewritten.
    const bridge = "printf 'old view package.blood .blood'\n";
    const bridge_out = try transformContentA(a, "tools/stage-bootstrap-ws.sh", bridge, &counts);
    try std.testing.expectEqualStrings(bridge, bridge_out);
    const readme_out = try transformContentA(a, "README.md", "built on the base, blood\n", &counts);
    try std.testing.expectEqualStrings("built on the base, blood\n", readme_out);
}

test "1a editor config translation" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var counts: Counts = .{};
    const toml =
        \\id = "blood"
        \\name = "Blood"
        \\path_suffixes = ["blood"]
        \\[grammars.blood]
        \\repository = "https://github.com/anomalyco/tree-sitter-blood"
        \\
    ;
    const out = try transformContentA(a, "editors/zed/extension.toml", toml, &counts);
    try std.testing.expect(std.mem.indexOf(u8, out, "id = \"bloody\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "name = \"Bloody\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "path_suffixes = [\"bd\"]") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "[grammars.bloody]") != null);

    const json =
        \\{"name": "blood", "displayName": "Blood", "scopeName": "source.blood", "extensions": [".blood"], "path": "./blood.tmLanguage.json"}
        \\
    ;
    const jout = try transformContentA(a, "editors/textmate/package.json", json, &counts);
    try std.testing.expect(std.mem.indexOf(u8, jout, "\"name\": \"bloody\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, jout, "\"displayName\": \"Bloody\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, jout, "source.bloody") != null);
    try std.testing.expect(std.mem.indexOf(u8, jout, "[\".bd\"]") != null);
    try std.testing.expect(std.mem.indexOf(u8, jout, "./bloody.tmLanguage.json") != null);

    const ts =
        \\{"name":"tree-sitter-blood","scope":"source.blood","file-types": [
        \\        "blood"
        \\      ]}
        \\
    ;
    const tout = try transformContentA(a, "editors/tree-sitter/package.json", ts, &counts);
    try std.testing.expect(std.mem.indexOf(u8, tout, "\"bd\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, tout, "\"bloody\"") == null);
    try std.testing.expect(std.mem.indexOf(u8, tout, "source.bloody") != null);
}

test "1a editor prefix rules are idempotent" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const doc =
        \\parser_config.blood = {
        \\  require("nvim-treesitter.parsers").blood = {}
        \\}
        \\mkdir -p ~/.config/nvim/queries/blood
        \\:TSInstall blood
        \\blood.nvim and blood-lang
        \\
    ;
    var first_counts: Counts = .{};
    const once = try transformContentA(a, "editors/nvim/README.md", doc, &first_counts);
    try std.testing.expect(std.mem.indexOf(u8, once, "parser_config.bloody") != null);
    try std.testing.expect(std.mem.indexOf(u8, once, "parsers\").bloody") != null);
    try std.testing.expect(std.mem.indexOf(u8, once, "queries/bloody") != null);
    try std.testing.expect(std.mem.indexOf(u8, once, "TSInstall bloody") != null);
    try std.testing.expect(std.mem.indexOf(u8, once, "bloody.nvim") != null);
    try std.testing.expect(std.mem.indexOf(u8, once, "bloody-lang") != null);
    var second_counts: Counts = .{};
    const twice = try transformContentA(a, "editors/nvim/README.md", once, &second_counts);
    try std.testing.expectEqualStrings(once, twice);
    try std.testing.expectEqual(@as(usize, 0), second_counts.editor);
    try std.testing.expectEqual(@as(usize, 0), second_counts.path_refs);
}

test "1b paths and content" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    try std.testing.expectEqualStrings("apps/bdc-loc/README.md", (try mapPathB(a, "apps/blood-loc/README.md")).?);
    try std.testing.expectEqualStrings("tools/bdc-suggest/README.md", (try mapPathB(a, "tools/blood-suggest/README.md")).?);
    try std.testing.expectEqualStrings(".github/actions/setup-bdc/action.yml", (try mapPathB(a, ".github/actions/setup-blood/action.yml")).?);
    try std.testing.expectEqualStrings("skills/bloody/SKILL.md", (try mapPathB(a, "skills/blood/SKILL.md")).?);
    try std.testing.expectEqualStrings("pkg/grammar/include/bloody_grammar.h", (try mapPathB(a, "pkg/grammar/include/blood_grammar.h")).?);
    try std.testing.expectEqualStrings("site/vendor/landing-base/public/wasm/bloody_site.wasm", (try mapPathB(a, "site/vendor/landing-base/public/wasm/blood_site.wasm")).?);

    var counts: Counts = .{};
    const src =
        \\namespace blood
        \\fn f() { blood.drive.main(); __blood_trap(); @blood$$; }
        \\const dir = ".blood/store";
        \\const db = "BLOOD_DB";
        \\const tool = "blood-dev";
        \\// Blood language
        \\
    ;
    const out = try transformContentB(a, "compiler/example.blood", src, &counts);
    try std.testing.expect(std.mem.indexOf(u8, out, "namespace bloody") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "bloody.drive.main()") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "__bloody_trap()") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "@bloody$$") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, ".bdc/store") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "BDC_DB") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "bdc-dev") != null);
    try std.testing.expect(std.mem.indexOf(u8, out, "Bloody language") != null);
}

test "1b seed-window and legacy-store exceptions are preserved and URL maps to bloody.dev" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var counts: Counts = .{};
    const seed = "SOURCE_DATE_EPOCH=0 \"$RUNNER_TEMP/seed/blood\" build blood.drive.main\n";
    const seed_out = try transformContentB(a, ".github/workflows/ci.yml", seed, &counts);
    try std.testing.expectEqualStrings(seed, seed_out);
    const guard = "ascii_eq_ignore_case(folded, \".blood\")\n";
    const guard_out = try transformContentB(a, "compiler/drive/cache/roots.bd", guard, &counts);
    try std.testing.expectEqualStrings(guard, guard_out);
    const url = "visit https://blood-lang.org and https://github.com/anomalyco/blood\n";
    const url_out = try transformContentB(a, "docs/example.md", url, &counts);
    try std.testing.expectEqualStrings("visit https://bloody.dev and https://github.com/awfixer/bloody\n", url_out);
}

test "1b residue check matches whole blood words outside the exemptions" {
    try std.testing.expect(hasBloodWord("Blood is the old name"));
    try std.testing.expect(hasBloodWord("run `blood test` now"));
    try std.testing.expect(hasBloodWord("the file is x.blood"));
    try std.testing.expect(hasBloodWord("BLOOD=/path/to/bdc"));
    try std.testing.expect(!hasBloodWord("bloody and blood_core and __blood_rt and bloodline"));
    try std.testing.expect(isResidueScope("compiler/drive/new_check.bd"));
    try std.testing.expect(!isResidueScope("migration/PHASE-1-RESIDUE.md"));
    try std.testing.expect(!isResidueScope("bench/receipts/2025.txt"));
    try std.testing.expect(!isResidueScope("compiler/drive/span_apply_tests.bd"));
    try std.testing.expect(!isResidueScope("README.md"));
}
