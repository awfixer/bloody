//! Parser for the W3 spike subset. Functions have no parameters; bodies hold `let`
//! statements, expression statements (calls and postfix `?` on calls), and an optional tail
//! expression. A statement may end with `;` or with the next token, as real Bloody allows.
//! Effect and failure rows are parsed into `Fn.needs` and `Fn.fails` and checked by
//! `check.zig`. Postfix `?` binds tighter than `*` and `+` and produces `Expr.propagate`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const lex = @import("lex.zig");

pub const Error = lex.Error;

pub const BinOp = enum { add, sub, mul };

pub const Pos = struct { line: u32, col: u32 };

pub const Expr = union(enum) {
    int: struct { value: i64, line: u32, col: u32 },
    name: struct { text: []const u8, line: u32, col: u32 },
    string: struct { bytes: []const u8, line: u32, col: u32 },
    binary: struct { op: BinOp, lhs: *const Expr, rhs: *const Expr, line: u32, col: u32 },
    call: struct { callee: []const u8, args: []const *const Expr, line: u32, col: u32 },
    propagate: struct { inner: *const Expr, line: u32, col: u32 },
};

pub const Stmt = union(enum) {
    let: struct { name: []const u8, value: *const Expr, line: u32, col: u32 },
    expr: *const Expr,
};

pub const Block = struct {
    stmts: []const Stmt,
    tail: ?*const Expr,
};

pub const Fn = struct {
    name: []const u8,
    is_pub: bool,
    ret: ?[]const u8,
    needs: []const []const u8,
    fails: []const []const u8,
    body: Block,
    line: u32,
    col: u32,
};

pub const Module = struct {
    funcs: []const Fn,
};

pub fn exprPos(e: *const Expr) Pos {
    return switch (e.*) {
        inline else => |n| .{ .line = n.line, .col = n.col },
    };
}

const Parser = struct {
    arena: Allocator,
    toks: []const lex.Token,
    pos: usize = 0,
    diag: *lex.Diag,

    fn peek(p: *const Parser) lex.Token {
        return p.toks[p.pos];
    }

    fn peekKind(p: *const Parser) lex.Kind {
        return p.toks[p.pos].kind;
    }

    fn advance(p: *Parser) lex.Token {
        const t = p.toks[p.pos];
        if (t.kind != .eof) p.pos += 1;
        return t;
    }

    fn fail(p: *Parser, at: lex.Token, what: []const u8) Error {
        const found = if (at.kind == .eof) "end of file" else at.text;
        const message = std.fmt.allocPrint(p.arena, "expected {s}, found '{s}'", .{ what, found }) catch return error.OutOfMemory;
        p.diag.* = .{ .line = at.line, .col = at.col, .message = message };
        return error.SyntaxError;
    }

    fn expect(p: *Parser, kind: lex.Kind, what: []const u8) Error!lex.Token {
        if (p.peekKind() != kind) return p.fail(p.peek(), what);
        return p.advance();
    }

    fn node(p: *Parser, e: Expr) Error!*const Expr {
        const ptr = try p.arena.create(Expr);
        ptr.* = e;
        return ptr;
    }
};

pub fn parseModule(arena: Allocator, toks: []const lex.Token, diag: *lex.Diag) Error!Module {
    var p: Parser = .{ .arena = arena, .toks = toks, .diag = diag };
    var funcs: std.ArrayList(Fn) = .empty;
    while (p.peekKind() != .eof) {
        try funcs.append(arena, try parseFn(&p));
    }
    return .{ .funcs = funcs.items };
}

pub fn parseText(arena: Allocator, src: []const u8, diag: *lex.Diag) Error!Module {
    const toks = try lex.tokenize(arena, src, diag);
    return parseModule(arena, toks, diag);
}

fn parseFn(p: *Parser) Error!Fn {
    var is_pub = false;
    if (p.peekKind() == .kw_pub) {
        _ = p.advance();
        is_pub = true;
    }
    const kw = try p.expect(.kw_fn, "'fn'");
    const name = try p.expect(.ident, "a function name");
    _ = try p.expect(.lparen, "'('");
    _ = try p.expect(.rparen, "')' (the spike has no parameters)");

    var ret: ?[]const u8 = null;
    if (p.peekKind() == .arrow) {
        _ = p.advance();
        ret = (try p.expect(.ident, "a return type")).text;
    }

    var needs: std.ArrayList([]const u8) = .empty;
    var fails: std.ArrayList([]const u8) = .empty;
    var seen_needs = false;
    var seen_fails = false;
    while (p.peekKind() == .kw_needs or p.peekKind() == .kw_fails) {
        const is_needs = p.peekKind() == .kw_needs;
        const row_kw = p.advance();
        if (is_needs and seen_needs) return p.fail(row_kw, "at most one 'needs' clause");
        if (!is_needs and seen_fails) return p.fail(row_kw, "at most one 'fails' clause");
        if (is_needs) seen_needs = true else seen_fails = true;
        _ = try p.expect(.lbrace, "'{' after effect or failure keyword");
        const list = if (is_needs) &needs else &fails;
        while (p.peekKind() != .rbrace) {
            try list.append(p.arena, try parsePath(p));
            if (p.peekKind() == .comma) {
                _ = p.advance();
            } else break;
        }
        _ = try p.expect(.rbrace, "'}' closing the effect or failure list");
    }

    const body = try parseBlock(p);
    return .{
        .name = name.text,
        .is_pub = is_pub,
        .ret = ret,
        .needs = needs.items,
        .fails = fails.items,
        .body = body,
        .line = kw.line,
        .col = kw.col,
    };
}

fn parsePath(p: *Parser) Error![]const u8 {
    var segs: std.ArrayList([]const u8) = .empty;
    try segs.append(p.arena, (try p.expect(.ident, "a name")).text);
    while (p.peekKind() == .dot) {
        _ = p.advance();
        try segs.append(p.arena, (try p.expect(.ident, "a name after '.'")).text);
    }
    return try std.mem.join(p.arena, ".", segs.items);
}

fn parseBlock(p: *Parser) Error!Block {
    _ = try p.expect(.lbrace, "'{'");
    var stmts: std.ArrayList(Stmt) = .empty;
    var tail: ?*const Expr = null;
    while (p.peekKind() != .rbrace) {
        if (p.peekKind() == .kw_let) {
            const kw = p.advance();
            const name = try p.expect(.ident, "a name after 'let'");
            _ = try p.expect(.eq, "'=' after the name");
            const value = try parseExpr(p);
            try stmts.append(p.arena, .{ .let = .{ .name = name.text, .value = value, .line = kw.line, .col = kw.col } });
            if (p.peekKind() == .semi) _ = p.advance();
            continue;
        }
        const e = try parseExpr(p);
        if (p.peekKind() == .semi) {
            _ = p.advance();
            try stmts.append(p.arena, .{ .expr = e });
        } else if (p.peekKind() == .rbrace) {
            tail = e;
        } else {
            try stmts.append(p.arena, .{ .expr = e });
        }
    }
    _ = try p.expect(.rbrace, "'}'");
    return .{ .stmts = stmts.items, .tail = tail };
}

fn parseExpr(p: *Parser) Error!*const Expr {
    var lhs = try parseTerm(p);
    while (p.peekKind() == .plus or p.peekKind() == .minus) {
        const op = p.advance();
        const rhs = try parseTerm(p);
        lhs = try p.node(.{ .binary = .{
            .op = if (op.kind == .plus) .add else .sub,
            .lhs = lhs,
            .rhs = rhs,
            .line = op.line,
            .col = op.col,
        } });
    }
    return lhs;
}

fn parseTerm(p: *Parser) Error!*const Expr {
    var lhs = try parsePostfix(p);
    while (p.peekKind() == .star) {
        const op = p.advance();
        const rhs = try parsePostfix(p);
        lhs = try p.node(.{ .binary = .{ .op = .mul, .lhs = lhs, .rhs = rhs, .line = op.line, .col = op.col } });
    }
    return lhs;
}

fn parsePostfix(p: *Parser) Error!*const Expr {
    var e = try parsePrimary(p);
    while (p.peekKind() == .question) {
        const q = p.advance();
        e = try p.node(.{ .propagate = .{ .inner = e, .line = q.line, .col = q.col } });
    }
    return e;
}

fn parsePrimary(p: *Parser) Error!*const Expr {
    switch (p.peekKind()) {
        .int => {
            const t = p.advance();
            const value = std.fmt.parseInt(i64, t.text, 10) catch {
                p.diag.* = .{ .line = t.line, .col = t.col, .message = "integer literal does not fit the spike's i64" };
                return error.SyntaxError;
            };
            return p.node(.{ .int = .{ .value = value, .line = t.line, .col = t.col } });
        },
        .string => {
            const t = p.advance();
            return p.node(.{ .string = .{ .bytes = try unescape(p, t), .line = t.line, .col = t.col } });
        },
        .ident => {
            const first = p.advance();
            var segs: std.ArrayList([]const u8) = .empty;
            try segs.append(p.arena, first.text);
            while (p.peekKind() == .dot) {
                _ = p.advance();
                try segs.append(p.arena, (try p.expect(.ident, "a name after '.'")).text);
            }
            if (p.peekKind() == .lparen) {
                _ = p.advance();
                var args: std.ArrayList(*const Expr) = .empty;
                while (p.peekKind() != .rparen) {
                    try args.append(p.arena, try parseExpr(p));
                    if (p.peekKind() == .comma) {
                        _ = p.advance();
                    } else break;
                }
                _ = try p.expect(.rparen, "')' closing the call");
                return p.node(.{ .call = .{
                    .callee = try std.mem.join(p.arena, ".", segs.items),
                    .args = args.items,
                    .line = first.line,
                    .col = first.col,
                } });
            }
            if (segs.items.len != 1) {
                p.diag.* = .{ .line = first.line, .col = first.col, .message = "field access is not in the spike subset" };
                return error.SyntaxError;
            }
            return p.node(.{ .name = .{ .text = first.text, .line = first.line, .col = first.col } });
        },
        .lparen => {
            _ = p.advance();
            const e = try parseExpr(p);
            _ = try p.expect(.rparen, "')'");
            return e;
        },
        else => return p.fail(p.peek(), "an expression"),
    }
}

fn unescape(p: *Parser, t: lex.Token) Error![]const u8 {
    const raw = t.text[1 .. t.text.len - 1];
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < raw.len) : (i += 1) {
        if (raw[i] != '\\') {
            try out.append(p.arena, raw[i]);
            continue;
        }
        i += 1;
        const c: u8 = if (i < raw.len) raw[i] else 0;
        switch (c) {
            'n' => try out.append(p.arena, '\n'),
            't' => try out.append(p.arena, '\t'),
            '\\' => try out.append(p.arena, '\\'),
            '"' => try out.append(p.arena, '"'),
            else => {
                p.diag.* = .{ .line = t.line, .col = t.col, .message = "unsupported escape in the spike subset" };
                return error.SyntaxError;
            },
        }
    }
    return out.items;
}

test "parses the hello program's shape with fails and question mark" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var diag: lex.Diag = .{};
    const src =
        \\pub fn main() -> u8 needs { std.sys.Stdio } fails { std.sys.IoError } {
        \\    std.sys.Stdio.write_out("hello, bloody\n")?
        \\    let answer = 40 + 2
        \\    answer - 42
        \\}
    ;
    const m = try parseText(a, src, &diag);
    try std.testing.expectEqual(@as(usize, 1), m.funcs.len);
    const f = m.funcs[0];
    try std.testing.expectEqualStrings("main", f.name);
    try std.testing.expect(f.is_pub);
    try std.testing.expectEqualStrings("u8", f.ret.?);
    try std.testing.expectEqual(@as(usize, 1), f.needs.len);
    try std.testing.expectEqualStrings("std.sys.Stdio", f.needs[0]);
    try std.testing.expectEqual(@as(usize, 1), f.fails.len);
    try std.testing.expectEqualStrings("std.sys.IoError", f.fails[0]);
    try std.testing.expectEqual(@as(usize, 2), f.body.stmts.len);
    try std.testing.expect(f.body.tail != null);
    const pr = f.body.stmts[0].expr.propagate;
    const line2 = "    std.sys.Stdio.write_out(\"hello, bloody\\n\")?";
    const q_col: u32 = @intCast(std.mem.indexOf(u8, line2, "?").? + 1);
    try std.testing.expectEqual(@as(u32, 2), pr.line);
    try std.testing.expectEqual(q_col, pr.col);
    try std.testing.expectEqualStrings("std.sys.Stdio.write_out", pr.inner.call.callee);
    try std.testing.expectEqualStrings("hello, bloody\n", pr.inner.call.args[0].string.bytes);
}

test "parses fails before needs with semicolon, and rejects duplicate rows" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var diag: lex.Diag = .{};
    const m = try parseText(a, "fn main() fails { std.sys.IoError } needs { std.sys.Stdio } { std.sys.Stdio.write_out(\"x\")?; }", &diag);
    const f = m.funcs[0];
    try std.testing.expect(f.ret == null);
    try std.testing.expectEqual(@as(usize, 1), f.fails.len);
    try std.testing.expectEqual(@as(usize, 1), f.needs.len);
    try std.testing.expectEqual(@as(usize, 1), f.body.stmts.len);
    try std.testing.expect(f.body.tail == null);
    try std.testing.expect(f.body.stmts[0].expr.* == .propagate);

    try std.testing.expectError(error.SyntaxError, parseText(a, "fn main() fails { std.sys.IoError } fails { std.sys.IoError } {}", &diag));
    try std.testing.expectEqualStrings("expected at most one 'fails' clause, found 'fails'", diag.message);
    try std.testing.expectError(error.SyntaxError, parseText(a, "fn main() needs { std.sys.Stdio } needs { std.sys.Stdio } {}", &diag));
}

test "reports the first token it cannot place" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var diag: lex.Diag = .{};
    try std.testing.expectError(error.SyntaxError, parseText(a, "fn main( { }", &diag));
    try std.testing.expectEqual(@as(u32, 1), diag.line);
    try std.testing.expectEqual(@as(u32, 10), diag.col);
}
