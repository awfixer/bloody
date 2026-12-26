//! Codegen for the W3 spike. Each IR op becomes a fixed sequence of forms from `x86.zig`.
//! Every virtual register has its own 8-byte slot below `rbp`, so no value stays in a
//! register between ops. The object has two global functions: `_start`, which calls `main`
//! and exits with its result through `exit_group`, and `main`. String bytes go to `.rodata`.
//! `?` on `write_out` tests `rax` after the `write` syscall and jumps (`js`) to a failure
//! stub that loads `eax = 1` and shares `main`'s `leave; ret` epilogue.

const std = @import("std");
const Allocator = std.mem.Allocator;
const elf = @import("elf.zig");
const lower = @import("lower.zig");
const x86 = @import("x86.zig");

pub const Error = Allocator.Error;

const sys_write: u32 = 1;
const sys_exit_group: u32 = 231;
const stdout_fd: u32 = 1;

fn slot(r: lower.Reg) i32 {
    return -8 * (@as(i32, @intCast(r)) + 1);
}

pub fn generate(arena: Allocator, p: lower.Program) Error!elf.Object {
    var a: x86.Asm = .{ .gpa = arena };
    var rodata: std.ArrayList(u8) = .empty;
    const offsets = try arena.alloc(u32, p.strings.len);
    for (p.strings, offsets) |s, *off| {
        off.* = @intCast(rodata.items.len);
        try rodata.appendSlice(arena, s);
    }

    const start_off = a.here();
    try a.xorEbpEbp();
    try a.callFunc("main");
    try a.movEdiEax();
    try a.movEaxImm32(sys_exit_group);
    try a.syscall();

    const main_off = a.here();
    try a.pushRbp();
    try a.movRbpRsp();
    const frame: i32 = @intCast(std.mem.alignForward(u32, 8 * p.reg_count, 16));
    try a.subRspImm32(frame);
    var fail_jumps: std.ArrayList(u32) = .empty;
    var ret_jumps: std.ArrayList(u32) = .empty;
    for (p.ops) |op| switch (op) {
        .const_int => |c| {
            try a.movRaxImm64(c.value);
            try a.movSlotFromReg(slot(c.dst), .rax);
        },
        .binary => |b| {
            try a.movRegFromSlot(.rax, slot(b.lhs));
            try a.movRegFromSlot(.rcx, slot(b.rhs));
            switch (b.op) {
                .add => try a.addRaxRcx(),
                .sub => try a.subRaxRcx(),
                .mul => try a.imulRaxRcx(),
            }
            try a.movSlotFromReg(slot(b.dst), .rax);
        },
        .write_stdout => |w| {
            try a.movEaxImm32(sys_write);
            try a.movEdiImm32(stdout_fd);
            try a.leaRipRodata(.rsi, offsets[w.string]);
            try a.movEdxImm32(@intCast(p.strings[w.string].len));
            try a.syscall();
            if (w.propagate) {
                try a.testRaxRax();
                try fail_jumps.append(arena, try a.jsRel32());
            }
        },
        .ret => |r| {
            try a.movRegFromSlot(.rax, slot(r));
            try ret_jumps.append(arena, try a.jmpRel32());
        },
    };

    // Shared failure exit for `?`: `rax < 0` after `write` branches here, loads exit status 1
    // into `eax`, and falls through to `main`'s epilogue (`leave; ret`), so `_start` exits
    // with `exit_group(1)`. Normal `.ret` ops jump over this stub to `epilogue_off`.
    const fail_off = a.here();
    try a.movEaxImm32(1);
    const epilogue_off = a.here();
    try a.leave();
    try a.ret();
    for (fail_jumps.items) |field| a.patchRel32(field, fail_off);
    for (ret_jumps.items) |field| a.patchRel32(field, epilogue_off);

    const funcs = try arena.dupe(elf.Symbol, &.{
        .{ .name = "_start", .value = start_off },
        .{ .name = "main", .value = main_off },
    });
    return .{ .text = a.bytes.items, .rodata = rodata.items, .funcs = funcs, .relocs = a.relocs.items };
}

test "codegen resolves the write-out failure branch inside .text with no new relocations or symbols" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const parse = @import("parse.zig");
    const check = @import("check.zig");
    const lex = @import("lex.zig");
    var diag: lex.Diag = .{};
    const src =
        \\pub fn main() -> u8 needs { std.sys.Stdio } fails { std.sys.IoError } {
        \\    std.sys.Stdio.write_out("hello, bloody\n")?
        \\    let answer = 40 + 2
        \\    answer - 42
        \\}
    ;
    const m = try parse.parseText(a, src, &diag);
    const f = try check.resolve(a, m, &diag);
    const c = try check.typeCheck(a, f, &diag);
    const p = try lower.lower(a, c);
    const obj = try generate(a, p);

    try std.testing.expectEqual(@as(usize, 2), obj.funcs.len);
    try std.testing.expectEqual(@as(usize, 2), obj.relocs.len);

    const marker = [_]u8{ 0x48, 0x85, 0xC0, 0x0F, 0x88 };
    const js_op_off = std.mem.indexOf(u8, obj.text, &marker) orelse return error.TestExpectedEqual;
    const js_field: u32 = @intCast(js_op_off + marker.len);
    const disp = std.mem.readInt(i32, obj.text[js_field..][0..4], .little);
    const target: i64 = @as(i64, js_field) + 4 + @as(i64, disp);
    try std.testing.expect(target > 0);
    const t_off: usize = @intCast(target);
    // Failure stub: `mov eax, 1` (`B8 01 00 00 00`) falling into `leave; ret` (`C9 C3`).
    try std.testing.expectEqualSlices(u8, &.{ 0xB8, 0x01, 0x00, 0x00, 0x00, 0xC9, 0xC3 }, obj.text[t_off..][0..7]);

    // Normal return jumps over the 5-byte failure stub straight to the shared `leave; ret`.
    const jmp_pos = std.mem.indexOf(u8, obj.text, &.{ 0xE9, 0x05, 0x00, 0x00, 0x00 }) orelse return error.TestExpectedEqual;
    const jmp_target: usize = jmp_pos + 5 + 5;
    try std.testing.expectEqualSlices(u8, &.{ 0xC9, 0xC3 }, obj.text[jmp_target..][0..2]);
}
