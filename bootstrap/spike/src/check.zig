//! Name resolution and type checking for the W3 spike subset.
//!
//! `resolve` checks that the module is one function named `main`, that every name is bound
//! before use, and that every call names the one builtin the spike knows. `typeCheck` gives
//! each expression a type (`int`, `str`, or `unit`), checks operators and call arguments, and
//! checks the `-> u8` (or unit) result. Of the effect system, only what the spike models is
//! checked: `std.sys.Stdio.write_out` needs `std.sys.Stdio` in `needs`, and `write_out`'s
//! failure `std.sys.IoError` must be propagated with postfix `?` and covered by `std.sys.IoError`
//! in `main`'s `fails` row. Bare `write_out` without `?` is rejected, matching the closure
//! checker's `FailureMode.Plain` refusal of an unhandled call.

const std = @import("std");
const Allocator = std.mem.Allocator;
const lex = @import("lex.zig");
const parse = @import("parse.zig");

pub const Error = error{ CheckFailed, OutOfMemory };

pub const Ty = enum { int, str, unit };

pub const Local = struct {
    name: []const u8,
    ty: Ty,
};

pub const Checked = struct {
    main: *const parse.Fn,
    locals: []const Local,
    result: ?Ty,
};

pub const builtin_write = "std.sys.Stdio.write_out";
pub const effect_stdio = "std.sys.Stdio";
pub const failure_io = "std.sys.IoError";

fn report(diag: *lex.Diag, line: u32, col: u32, message: []const u8) Error {
    diag.* = .{ .line = line, .col = col, .message = message };
    return error.CheckFailed;
}

fn hasEffect(needs: []const []const u8, name: []const u8) bool {
    for (needs) |n| {
        if (std.mem.eql(u8, n, name)) return true;
    }
    return false;
}

pub fn resolve(arena: Allocator, m: parse.Module, diag: *lex.Diag) Error!*const parse.Fn {
    if (m.funcs.len == 0) return report(diag, 1, 1, "the spike needs a function named main");
    if (m.funcs.len != 1 or !std.mem.eql(u8, m.funcs[0].name, "main")) {
        return report(diag, m.funcs[0].line, m.funcs[0].col, "the spike supports exactly one function, named main");
    }
    const f = &m.funcs[0];
    var scope = std.StringHashMap(void).init(arena);
    for (f.body.stmts) |s| switch (s) {
        .let => |l| {
            try resolveExpr(l.value, &scope, diag);
            try scope.put(l.name, {});
        },
        .expr => |e| try resolveExpr(e, &scope, diag),
    };
    if (f.body.tail) |t| try resolveExpr(t, &scope, diag);
    return f;
}

fn resolveExpr(e: *const parse.Expr, scope: *std.StringHashMap(void), diag: *lex.Diag) Error!void {
    switch (e.*) {
        .int, .string => {},
        .name => |n| {
            if (!scope.contains(n.text)) return report(diag, n.line, n.col, "unknown name");
        },
        .binary => |b| {
            try resolveExpr(b.lhs, scope, diag);
            try resolveExpr(b.rhs, scope, diag);
        },
        .call => |c| {
            if (!std.mem.eql(u8, c.callee, builtin_write)) {
                return report(diag, c.line, c.col, "unknown function; the spike knows only std.sys.Stdio.write_out");
            }
            for (c.args) |arg| try resolveExpr(arg, scope, diag);
        },
        .propagate => |pr| try resolveExpr(pr.inner, scope, diag),
    }
}

pub fn typeCheck(arena: Allocator, f: *const parse.Fn, diag: *lex.Diag) Error!Checked {
    var env = std.StringHashMap(Ty).init(arena);
    var locals: std.ArrayList(Local) = .empty;
    const has_stdio = hasEffect(f.needs, effect_stdio);
    for (f.fails) |fe| {
        if (!std.mem.eql(u8, fe, failure_io)) {
            return report(diag, f.line, f.col, "the spike supports only std.sys.IoError in fails { ... }");
        }
    }
    const has_io_fail = hasEffect(f.fails, failure_io);
    for (f.body.stmts) |s| switch (s) {
        .let => |l| {
            const ty = try typeOf(l.value, &env, has_stdio, has_io_fail, diag);
            if (ty != .int) return report(diag, l.line, l.col, "let bindings are integers in the spike subset");
            try env.put(l.name, ty);
            try locals.append(arena, .{ .name = l.name, .ty = ty });
        },
        .expr => |e| {
            const ty = try typeOf(e, &env, has_stdio, has_io_fail, diag);
            if (ty != .unit) {
                const p = parse.exprPos(e);
                return report(diag, p.line, p.col, "a value in statement position; bind it with let");
            }
        },
    };
    var result: ?Ty = null;
    if (f.body.tail) |t| result = try typeOf(t, &env, has_stdio, has_io_fail, diag);
    if (f.ret) |r| {
        if (!std.mem.eql(u8, r, "u8")) return report(diag, f.line, f.col, "the spike supports only '-> u8' results");
        if (result == null or result.? != .int) return report(diag, f.line, f.col, "main must end with a u8 expression");
    } else if (result != null and result.? != .unit) {
        return report(diag, f.line, f.col, "main without '-> u8' must end with a unit expression");
    }
    return .{ .main = f, .locals = locals.items, .result = result };
}

fn checkWriteArgs(c: anytype, env: *std.StringHashMap(Ty), has_stdio: bool, diag: *lex.Diag) Error!void {
    if (c.args.len != 1) return report(diag, c.line, c.col, "write_out takes one string literal");
    const at = try typeOf(c.args[0], env, has_stdio, true, diag);
    if (at != .str) return report(diag, c.line, c.col, "write_out takes one string literal");
    if (!has_stdio) return report(diag, c.line, c.col, "write_out needs std.sys.Stdio in the function's needs list");
}

fn typeOf(e: *const parse.Expr, env: *std.StringHashMap(Ty), has_stdio: bool, has_io_fail: bool, diag: *lex.Diag) Error!Ty {
    switch (e.*) {
        .int => return .int,
        .string => return .str,
        .name => |n| {
            if (env.get(n.text)) |ty| return ty;
            return report(diag, n.line, n.col, "unknown name");
        },
        .binary => |b| {
            const lt = try typeOf(b.lhs, env, has_stdio, has_io_fail, diag);
            const rt = try typeOf(b.rhs, env, has_stdio, has_io_fail, diag);
            if (lt != .int or rt != .int) return report(diag, b.line, b.col, "arithmetic needs integers");
            return .int;
        },
        .call => |c| {
            try checkWriteArgs(c, env, has_stdio, diag);
            return report(diag, c.line, c.col, "write_out fails std.sys.IoError; propagate it with '?'");
        },
        .propagate => |pr| {
            switch (pr.inner.*) {
                .call => |c| {
                    try checkWriteArgs(c, env, has_stdio, diag);
                    if (!has_io_fail) return report(diag, pr.line, pr.col, "'?' on write_out needs std.sys.IoError in the function's fails row");
                    return .unit;
                },
                else => return report(diag, pr.line, pr.col, "'?' is only supported on std.sys.Stdio.write_out in the spike subset"),
            }
        },
    }
}

test "accepts the hello program and types its result as u8" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var diag: lex.Diag = .{};
    const m = try parse.parseText(a, "pub fn main() -> u8 needs { std.sys.Stdio } fails { std.sys.IoError } {\n std.sys.Stdio.write_out(\"hi\\n\")?\n let answer = 40 + 2\n answer - 42\n}", &diag);
    const f = try resolve(a, m, &diag);
    const c = try typeCheck(a, f, &diag);
    try std.testing.expectEqual(@as(usize, 1), c.locals.len);
    try std.testing.expectEqual(Ty.int, c.locals[0].ty);
    try std.testing.expectEqual(Ty.int, c.result.?);
}

test "accepts unit-return main with propagated write_out" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var diag: lex.Diag = .{};
    const m = try parse.parseText(a, "pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {\n std.sys.Stdio.write_out(\"hi\\n\")?\n}", &diag);
    const f = try resolve(a, m, &diag);
    const c = try typeCheck(a, f, &diag);
    try std.testing.expectEqual(@as(usize, 0), c.locals.len);
    try std.testing.expectEqual(Ty.unit, c.result.?);
}

test "rejects question mark when IoError is missing from fails or an unknown failure is declared" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var diag: lex.Diag = .{};

    const no_fails = try parse.parseText(a, "pub fn main() -> u8 needs { std.sys.Stdio } {\n std.sys.Stdio.write_out(\"hi\")?\n 0\n}", &diag);
    const f1 = try resolve(a, no_fails, &diag);
    try std.testing.expectError(error.CheckFailed, typeCheck(a, f1, &diag));
    try std.testing.expectEqualStrings("'?' on write_out needs std.sys.IoError in the function's fails row", diag.message);
    try std.testing.expectEqual(@as(u32, 2), diag.line);

    const empty_fails = try parse.parseText(a, "pub fn main() -> u8 needs { std.sys.Stdio } fails {} {\n std.sys.Stdio.write_out(\"hi\")?\n 0\n}", &diag);
    const f2 = try resolve(a, empty_fails, &diag);
    try std.testing.expectError(error.CheckFailed, typeCheck(a, f2, &diag));

    const bad_failure = try parse.parseText(a, "pub fn main() -> u8 needs { std.sys.Stdio } fails { std.sys.Other } {\n std.sys.Stdio.write_out(\"hi\")?\n 0\n}", &diag);
    const f3 = try resolve(a, bad_failure, &diag);
    try std.testing.expectError(error.CheckFailed, typeCheck(a, f3, &diag));
    try std.testing.expectEqualStrings("the spike supports only std.sys.IoError in fails { ... }", diag.message);
}

test "rejects question mark on non-failable expressions and bare write_out" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var diag: lex.Diag = .{};

    const on_int = try parse.parseText(a, "pub fn main() -> u8 fails { std.sys.IoError } {\n (40 + 2)?\n}", &diag);
    const f1 = try resolve(a, on_int, &diag);
    try std.testing.expectError(error.CheckFailed, typeCheck(a, f1, &diag));
    try std.testing.expectEqualStrings("'?' is only supported on std.sys.Stdio.write_out in the spike subset", diag.message);
    try std.testing.expectEqual(@as(u32, 2), diag.line);

    const on_name = try parse.parseText(a, "pub fn main() -> u8 fails { std.sys.IoError } {\n let answer = 40\n answer?\n}", &diag);
    const f2 = try resolve(a, on_name, &diag);
    try std.testing.expectError(error.CheckFailed, typeCheck(a, f2, &diag));
    try std.testing.expectEqualStrings("'?' is only supported on std.sys.Stdio.write_out in the spike subset", diag.message);

    const on_double = try parse.parseText(a, "pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {\n std.sys.Stdio.write_out(\"hi\")??\n}", &diag);
    const f3 = try resolve(a, on_double, &diag);
    try std.testing.expectError(error.CheckFailed, typeCheck(a, f3, &diag));

    const bare = try parse.parseText(a, "pub fn main() -> u8 needs { std.sys.Stdio } fails { std.sys.IoError } {\n std.sys.Stdio.write_out(\"hi\")\n 0\n}", &diag);
    const f4 = try resolve(a, bare, &diag);
    try std.testing.expectError(error.CheckFailed, typeCheck(a, f4, &diag));
    try std.testing.expectEqualStrings("write_out fails std.sys.IoError; propagate it with '?'", diag.message);
    try std.testing.expectEqual(@as(u32, 2), diag.line);
}

test "rejects unknown names, unknown calls, and missing effects" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var diag: lex.Diag = .{};

    const unknown = try parse.parseText(a, "pub fn main() -> u8 { answr }", &diag);
    try std.testing.expectError(error.CheckFailed, resolve(a, unknown, &diag));
    try std.testing.expectEqualStrings("unknown name", diag.message);

    const no_effect = try parse.parseText(a, "pub fn main() -> u8 fails { std.sys.IoError } {\n std.sys.Stdio.write_out(\"hi\")?\n 0 }", &diag);
    const f = try resolve(a, no_effect, &diag);
    try std.testing.expectError(error.CheckFailed, typeCheck(a, f, &diag));
    try std.testing.expectEqualStrings("write_out needs std.sys.Stdio in the function's needs list", diag.message);

    const other_call = try parse.parseText(a, "pub fn main() -> u8 { std.fs.open(\"x\")\n 0 }", &diag);
    try std.testing.expectError(error.CheckFailed, resolve(a, other_call, &diag));
}
