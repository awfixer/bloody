//! Lowering for the W3 spike. The checked tree becomes a flat list of ops over virtual
//! registers. Codegen gives each register its own frame slot, so the spike needs no register
//! allocator. String literals are interned: each entry holds the bytes that `write_out`
//! prints, exactly as written, because the closure's `write_out` adds no newline either.

const std = @import("std");
const Allocator = std.mem.Allocator;
const check = @import("check.zig");
const lex = @import("lex.zig");
const parse = @import("parse.zig");

pub const Reg = u32;

pub const Op = union(enum) {
    const_int: struct { dst: Reg, value: i64 },
    binary: struct { op: parse.BinOp, dst: Reg, lhs: Reg, rhs: Reg },
    /// One `write` syscall on fd 1. When `propagate` is true, a negative syscall return
    /// branches to `main`'s exit-status-1 failure path (`?` on `std.sys.IoError`).
    write_stdout: struct { string: u32, propagate: bool = false },
    ret: Reg,
};

pub const Program = struct {
    ops: []const Op,
    strings: []const []const u8,
    reg_count: u32,
};

pub const Error = error{ OutOfMemory, Unsupported };

const Lowerer = struct {
    arena: Allocator,
    ops: std.ArrayList(Op) = .empty,
    strings: std.ArrayList([]const u8) = .empty,
    names: std.StringHashMap(Reg),
    next_reg: Reg = 0,

    fn fresh(l: *Lowerer) Reg {
        const r = l.next_reg;
        l.next_reg += 1;
        return r;
    }

    fn emit(l: *Lowerer, op: Op) Error!void {
        try l.ops.append(l.arena, op);
    }

    fn constant(l: *Lowerer, value: i64) Error!Reg {
        const dst = l.fresh();
        try l.emit(.{ .const_int = .{ .dst = dst, .value = value } });
        return dst;
    }

    fn expr(l: *Lowerer, e: *const parse.Expr) Error!Reg {
        switch (e.*) {
            .int => |n| return l.constant(n.value),
            .name => |n| {
                if (l.names.get(n.text)) |r| return r;
                return error.Unsupported;
            },
            .binary => |b| {
                const lhs = try l.expr(b.lhs);
                const rhs = try l.expr(b.rhs);
                const dst = l.fresh();
                try l.emit(.{ .binary = .{ .op = b.op, .dst = dst, .lhs = lhs, .rhs = rhs } });
                return dst;
            },
            .string, .call, .propagate => return error.Unsupported,
        }
    }

    fn writeArgs(l: *Lowerer, args: []const *const parse.Expr, propagate: bool) Error!void {
        if (args.len != 1) return error.Unsupported;
        const bytes = switch (args[0].*) {
            .string => |s| s.bytes,
            else => return error.Unsupported,
        };
        const index: u32 = @intCast(l.strings.items.len);
        try l.strings.append(l.arena, bytes);
        try l.emit(.{ .write_stdout = .{ .string = index, .propagate = propagate } });
    }

    fn statement(l: *Lowerer, e: *const parse.Expr) Error!void {
        switch (e.*) {
            .call => |c| try l.writeArgs(c.args, false),
            .propagate => |pr| switch (pr.inner.*) {
                .call => |c| try l.writeArgs(c.args, true),
                else => return error.Unsupported,
            },
            else => return error.Unsupported,
        }
    }
};

pub fn lower(arena: Allocator, c: check.Checked) Error!Program {
    var l: Lowerer = .{ .arena = arena, .names = std.StringHashMap(Reg).init(arena) };
    for (c.main.body.stmts) |s| switch (s) {
        .let => |bind| {
            const r = try l.expr(bind.value);
            try l.names.put(bind.name, r);
        },
        .expr => |e| try l.statement(e),
    };
    const result: Reg = if (c.main.body.tail) |t| switch (t.*) {
        .call, .propagate => blk: {
            try l.statement(t);
            break :blk try l.constant(0);
        },
        else => try l.expr(t),
    } else try l.constant(0);
    try l.emit(.{ .ret = result });
    return .{ .ops = l.ops.items, .strings = l.strings.items, .reg_count = l.next_reg };
}

const hello_src =
    \\pub fn main() -> u8 needs { std.sys.Stdio } fails { std.sys.IoError } {
    \\    std.sys.Stdio.write_out("hello, bloody\n")?
    \\    let answer = 40 + 2
    \\    answer - 42
    \\}
;

test "lowers the hello program to one checked write, two arithmetic ops, and one return" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    var diag: lex.Diag = .{};
    const m = try parse.parseText(a, hello_src, &diag);
    const f = try check.resolve(a, m, &diag);
    const c = try check.typeCheck(a, f, &diag);
    const p = try lower(a, c);
    try std.testing.expectEqual(@as(usize, 7), p.ops.len);
    try std.testing.expect(p.ops[0] == .write_stdout);
    try std.testing.expect(p.ops[0].write_stdout.propagate);
    try std.testing.expect(p.ops[3] == .binary);
    try std.testing.expect(p.ops[5] == .binary);
    try std.testing.expect(p.ops[6] == .ret);
    try std.testing.expectEqualStrings("hello, bloody\n", p.strings[0]);
    try std.testing.expectEqual(@as(u32, 5), p.reg_count);
}
