//! x86-64 encoder for the forms the W3 spike emits (R5). Each method writes one instruction.
//! `migration/PHASE-2-SPIKE.md` lists these forms as the encoder's coverage. Codegen uses no
//! other form, and nothing here falls back to another encoding.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Gpr = enum(u3) { rax = 0, rcx = 1, rdx = 2, rbx = 3, rsp = 4, rbp = 5, rsi = 6, rdi = 7 };

pub const Target = union(enum) {
    rodata,
    func: []const u8,
};

pub const Reloc = struct {
    /// Offset of the 4-byte field in `.text` that the linker patches.
    offset: u32,
    kind: Kind,
    target: Target,
    /// The field's address is subtracted at link time, so a field that ends its instruction
    /// carries the target offset minus 4.
    addend: i64,

    pub const Kind = enum { pc32, plt32 };
};

pub const Asm = struct {
    gpa: Allocator,
    bytes: std.ArrayList(u8) = .empty,
    relocs: std.ArrayList(Reloc) = .empty,

    pub fn here(a: *const Asm) u32 {
        return @intCast(a.bytes.items.len);
    }

    fn put(a: *Asm, bs: []const u8) Allocator.Error!void {
        try a.bytes.appendSlice(a.gpa, bs);
    }

    fn imm32(a: *Asm, v: i32) Allocator.Error!void {
        var buf: [4]u8 = undefined;
        std.mem.writeInt(i32, &buf, v, .little);
        try a.put(&buf);
    }

    fn imm64(a: *Asm, v: i64) Allocator.Error!void {
        var buf: [8]u8 = undefined;
        std.mem.writeInt(i64, &buf, v, .little);
        try a.put(&buf);
    }

    fn modrmRbpDisp32(reg: Gpr) u8 {
        return 0x85 | (@as(u8, @backingInt(reg)) << 3);
    }

    fn modrmRipRel(reg: Gpr) u8 {
        return 0x05 | (@as(u8, @backingInt(reg)) << 3);
    }

    pub fn pushRbp(a: *Asm) Allocator.Error!void {
        try a.put(&.{0x55});
    }

    pub fn movRbpRsp(a: *Asm) Allocator.Error!void {
        try a.put(&.{ 0x48, 0x89, 0xE5 });
    }

    pub fn subRspImm32(a: *Asm, v: i32) Allocator.Error!void {
        try a.put(&.{ 0x48, 0x81, 0xEC });
        try a.imm32(v);
    }

    pub fn xorEbpEbp(a: *Asm) Allocator.Error!void {
        try a.put(&.{ 0x31, 0xED });
    }

    pub fn movEdiEax(a: *Asm) Allocator.Error!void {
        try a.put(&.{ 0x89, 0xC7 });
    }

    pub fn movEaxImm32(a: *Asm, v: u32) Allocator.Error!void {
        try a.put(&.{0xB8});
        try a.imm32(@bitCast(v));
    }

    pub fn movEdiImm32(a: *Asm, v: u32) Allocator.Error!void {
        try a.put(&.{0xBF});
        try a.imm32(@bitCast(v));
    }

    pub fn movEdxImm32(a: *Asm, v: u32) Allocator.Error!void {
        try a.put(&.{0xBA});
        try a.imm32(@bitCast(v));
    }

    pub fn movRaxImm64(a: *Asm, v: i64) Allocator.Error!void {
        try a.put(&.{ 0x48, 0xB8 });
        try a.imm64(v);
    }

    pub fn movRegFromSlot(a: *Asm, reg: Gpr, disp: i32) Allocator.Error!void {
        try a.put(&.{ 0x48, 0x8B, modrmRbpDisp32(reg) });
        try a.imm32(disp);
    }

    pub fn movSlotFromReg(a: *Asm, disp: i32, reg: Gpr) Allocator.Error!void {
        try a.put(&.{ 0x48, 0x89, modrmRbpDisp32(reg) });
        try a.imm32(disp);
    }

    pub fn addRaxRcx(a: *Asm) Allocator.Error!void {
        try a.put(&.{ 0x48, 0x01, 0xC8 });
    }

    pub fn subRaxRcx(a: *Asm) Allocator.Error!void {
        try a.put(&.{ 0x48, 0x29, 0xC8 });
    }

    pub fn imulRaxRcx(a: *Asm) Allocator.Error!void {
        try a.put(&.{ 0x48, 0x0F, 0xAF, 0xC1 });
    }

    pub fn leaRipRodata(a: *Asm, reg: Gpr, rodata_off: u32) Allocator.Error!void {
        try a.put(&.{ 0x48, 0x8D, modrmRipRel(reg) });
        try a.relocs.append(a.gpa, .{ .offset = a.here(), .kind = .pc32, .target = .rodata, .addend = @as(i64, rodata_off) - 4 });
        try a.imm32(0);
    }

    pub fn callFunc(a: *Asm, name: []const u8) Allocator.Error!void {
        try a.put(&.{0xE8});
        try a.relocs.append(a.gpa, .{ .offset = a.here(), .kind = .plt32, .target = .{ .func = name }, .addend = -4 });
        try a.imm32(0);
    }

    pub fn leave(a: *Asm) Allocator.Error!void {
        try a.put(&.{0xC9});
    }

    pub fn ret(a: *Asm) Allocator.Error!void {
        try a.put(&.{0xC3});
    }

    pub fn syscall(a: *Asm) Allocator.Error!void {
        try a.put(&.{ 0x0F, 0x05 });
    }

    pub fn testRaxRax(a: *Asm) Allocator.Error!void {
        try a.put(&.{ 0x48, 0x85, 0xC0 });
    }

    /// Near `js rel32` (`0F 88 cd`) with a placeholder zero displacement. Returns the offset
    /// of the 4-byte displacement field for `patchRel32`; resolved inside `.text` with no
    /// ELF relocation.
    pub fn jsRel32(a: *Asm) Allocator.Error!u32 {
        try a.put(&.{ 0x0F, 0x88 });
        const field = a.here();
        try a.imm32(0);
        return field;
    }

    /// Near `jmp rel32` (`E9 cd`) with a placeholder zero displacement. Returns the offset
    /// of the 4-byte displacement field for `patchRel32`; resolved inside `.text` with no
    /// ELF relocation.
    pub fn jmpRel32(a: *Asm) Allocator.Error!u32 {
        try a.put(&.{0xE9});
        const field = a.here();
        try a.imm32(0);
        return field;
    }

    /// Resolves an internal `.text` jump's `rel32` field (`field`) to `target`, an offset in
    /// the same `.text` buffer: `disp32 = target - (field + 4)`.
    pub fn patchRel32(a: *Asm, field: u32, target: u32) void {
        const rel: i64 = @as(i64, target) - @as(i64, field) - 4;
        std.mem.writeInt(i32, a.bytes.items[field..][0..4], @intCast(rel), .little);
    }
};

test "encodes frame, slot, and arithmetic forms byte for byte" {
    var a: Asm = .{ .gpa = std.testing.allocator };
    defer a.bytes.deinit(a.gpa);
    defer a.relocs.deinit(a.gpa);
    try a.pushRbp();
    try a.movRbpRsp();
    try a.subRspImm32(48);
    try a.movSlotFromReg(-8, .rax);
    try a.movRegFromSlot(.rcx, -16);
    try a.addRaxRcx();
    try a.imulRaxRcx();
    try a.movRaxImm64(40);
    try a.movEaxImm32(231);
    try a.leave();
    try a.ret();
    try std.testing.expectEqualSlices(u8, &.{
        0x55, 0x48, 0x89, 0xE5, 0x48, 0x81, 0xEC, 0x30, 0x00, 0x00, 0x00,
        0x48, 0x89, 0x85, 0xF8, 0xFF, 0xFF, 0xFF, 0x48, 0x8B, 0x8D, 0xF0,
        0xFF, 0xFF, 0xFF, 0x48, 0x01, 0xC8, 0x48, 0x0F, 0xAF, 0xC1, 0x48,
        0xB8, 0x28, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xB8, 0xE7,
        0x00, 0x00, 0x00, 0xC9, 0xC3,
    }, a.bytes.items);
}

test "encodes test, js, and jmp and patches relative displacements without relocations" {
    var a: Asm = .{ .gpa = std.testing.allocator };
    defer a.bytes.deinit(a.gpa);
    defer a.relocs.deinit(a.gpa);
    try a.testRaxRax();
    const js_field = try a.jsRel32();
    try a.movEaxImm32(1);
    const jmp_field = try a.jmpRel32();
    const leave_off = a.here();
    try a.leave();
    const ret_off = a.here();
    try a.ret();
    a.patchRel32(js_field, leave_off);
    a.patchRel32(jmp_field, ret_off);
    try std.testing.expectEqual(@as(u32, 5), js_field);
    try std.testing.expectEqual(@as(u32, 15), jmp_field);
    try std.testing.expectEqual(@as(usize, 0), a.relocs.items.len);
    try std.testing.expectEqualSlices(u8, &.{
        0x48, 0x85, 0xC0, 0x0F, 0x88, 0x0A, 0x00, 0x00, 0x00, 0xB8,
        0x01, 0x00, 0x00, 0x00, 0xE9, 0x01, 0x00, 0x00, 0x00, 0xC9,
        0xC3,
    }, a.bytes.items);

    a.patchRel32(jmp_field, 0);
    try std.testing.expectEqualSlices(u8, &.{ 0xED, 0xFF, 0xFF, 0xFF }, a.bytes.items[jmp_field..][0..4]);
}

test "records PC-relative relocations for rodata and calls" {
    var a: Asm = .{ .gpa = std.testing.allocator };
    defer a.bytes.deinit(a.gpa);
    defer a.relocs.deinit(a.gpa);
    try a.leaRipRodata(.rsi, 6);
    try a.callFunc("main");
    try std.testing.expectEqualSlices(u8, &.{ 0x48, 0x8D, 0x35, 0, 0, 0, 0, 0xE8, 0, 0, 0, 0 }, a.bytes.items);
    try std.testing.expectEqual(@as(u32, 3), a.relocs.items[0].offset);
    try std.testing.expectEqual(@as(i64, 2), a.relocs.items[0].addend);
    try std.testing.expectEqual(@as(u32, 8), a.relocs.items[1].offset);
    try std.testing.expectEqual(@as(i64, -4), a.relocs.items[1].addend);
}
