//! Codegen for the W3 spike. Each IR op becomes a fixed sequence of forms from `x86.zig`.
//! Every virtual register has its own 8-byte slot below `rbp`, so no value stays in a
//! register between ops. The object has two global functions: `_start`, which calls `main`
//! and exits with its result through `exit_group`, and `main`. String bytes go to `.rodata`.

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
        },
        .ret => |r| {
            try a.movRegFromSlot(.rax, slot(r));
            try a.leave();
            try a.ret();
        },
    };

    const funcs = try arena.dupe(elf.Symbol, &.{
        .{ .name = "_start", .value = start_off },
        .{ .name = "main", .value = main_off },
    });
    return .{ .text = a.bytes.items, .rodata = rodata.items, .funcs = funcs, .relocs = a.relocs.items };
}
