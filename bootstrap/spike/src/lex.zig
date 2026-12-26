//! Tokenizer for the W3 spike subset. It accepts the surface syntax of real hello-world
//! Bloody (`pub fn main() -> u8 needs { ... } fails { ... } { ... }`, `let`, integer
//! arithmetic, string literals, and postfix `?` on `write_out`). Anything else is a
//! diagnostic, never a silent skip.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Kind = enum {
    kw_pub,
    kw_fn,
    kw_let,
    kw_needs,
    kw_fails,
    ident,
    int,
    string,
    lparen,
    rparen,
    lbrace,
    rbrace,
    comma,
    semi,
    dot,
    question,
    eq,
    arrow,
    plus,
    minus,
    star,
    eof,
};

pub const Token = struct {
    kind: Kind,
    text: []const u8,
    line: u32,
    col: u32,
};

pub const Diag = struct {
    line: u32 = 0,
    col: u32 = 0,
    message: []const u8 = "",
};

pub const Error = error{ SyntaxError, OutOfMemory };

fn keyword(word: []const u8) ?Kind {
    if (std.mem.eql(u8, word, "pub")) return .kw_pub;
    if (std.mem.eql(u8, word, "fn")) return .kw_fn;
    if (std.mem.eql(u8, word, "let")) return .kw_let;
    if (std.mem.eql(u8, word, "needs")) return .kw_needs;
    if (std.mem.eql(u8, word, "fails")) return .kw_fails;
    return null;
}

fn isIdentStart(c: u8) bool {
    return std.ascii.isAlphabetic(c) or c == '_';
}

fn isIdentPart(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}

fn fail(diag: *Diag, line: u32, col: u32, message: []const u8) Error {
    diag.* = .{ .line = line, .col = col, .message = message };
    return error.SyntaxError;
}

pub fn tokenize(arena: Allocator, src: []const u8, diag: *Diag) Error![]const Token {
    var toks: std.ArrayList(Token) = .empty;
    var i: usize = 0;
    var line: u32 = 1;
    var col: u32 = 1;
    while (true) {
        while (i < src.len) {
            const c = src[i];
            if (c == '\n') {
                i += 1;
                line += 1;
                col = 1;
            } else if (c == ' ' or c == '\t' or c == '\r') {
                i += 1;
                col += 1;
            } else if (c == '/' and i + 1 < src.len and src[i + 1] == '/') {
                while (i < src.len and src[i] != '\n') i += 1;
            } else break;
        }
        if (i >= src.len) break;

        const start = i;
        const tline = line;
        const tcol = col;
        const c = src[i];
        var kind: Kind = undefined;
        if (isIdentStart(c)) {
            while (i < src.len and isIdentPart(src[i])) i += 1;
            kind = keyword(src[start..i]) orelse .ident;
        } else if (std.ascii.isDigit(c)) {
            while (i < src.len and std.ascii.isDigit(src[i])) i += 1;
            kind = .int;
        } else if (c == '"') {
            i += 1;
            while (true) {
                if (i >= src.len or src[i] == '\n') {
                    return fail(diag, tline, tcol, "unterminated string literal");
                }
                if (src[i] == '"') break;
                if (src[i] == '$') {
                    return fail(diag, line, col, "string interpolation is not in the spike subset");
                }
                if (src[i] == '\\') i += 1;
                i += 1;
            }
            i += 1;
            kind = .string;
        } else if (c == '-' and i + 1 < src.len and src[i + 1] == '>') {
            i += 2;
            kind = .arrow;
        } else {
            kind = switch (c) {
                '(' => .lparen,
                ')' => .rparen,
                '{' => .lbrace,
                '}' => .rbrace,
                ',' => .comma,
                ';' => .semi,
                '.' => .dot,
                '?' => .question,
                '=' => .eq,
                '+' => .plus,
                '-' => .minus,
                '*' => .star,
                else => return fail(diag, tline, tcol, "unexpected character"),
            };
            i += 1;
        }
        col += @intCast(i - start);
        try toks.append(arena, .{ .kind = kind, .text = src[start..i], .line = tline, .col = tcol });
    }
    try toks.append(arena, .{ .kind = .eof, .text = "", .line = line, .col = col });
    return toks.items;
}

test "tokenizes the hello program" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var diag: Diag = .{};
    const toks = try tokenize(a, "pub fn main() -> u8 { 40 + 2 }\n// tail comment\n", &diag);
    const want = [_]Kind{ .kw_pub, .kw_fn, .ident, .lparen, .rparen, .arrow, .ident, .lbrace, .int, .plus, .int, .rbrace, .eof };
    try std.testing.expectEqual(want.len, toks.len);
    for (want, toks) |k, t| try std.testing.expectEqual(k, t.kind);
    try std.testing.expectEqual(@as(u32, 1), toks[0].line);
    try std.testing.expectEqual(@as(u32, 1), toks[0].col);
}

test "tokenizes fails and postfix question mark" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var diag: Diag = .{};
    const toks = try tokenize(a, "fails { std.sys.IoError } f()?;", &diag);
    const want = [_]Kind{ .kw_fails, .lbrace, .ident, .dot, .ident, .dot, .ident, .rbrace, .ident, .lparen, .rparen, .question, .semi, .eof };
    try std.testing.expectEqual(want.len, toks.len);
    for (want, toks) |k, t| try std.testing.expectEqual(k, t.kind);
    try std.testing.expectEqual(@as(u32, 30), toks[11].col);
}

test "reports interpolation and unknown bytes as diagnostics" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var diag: Diag = .{};
    try std.testing.expectError(error.SyntaxError, tokenize(a, "let s = \"hi $name\"", &diag));
    try std.testing.expectEqual(@as(u32, 1), diag.line);
    try std.testing.expectError(error.SyntaxError, tokenize(a, "let x = 1 @ 2", &diag));
    try std.testing.expectEqual(@as(u32, 11), diag.col);
}
