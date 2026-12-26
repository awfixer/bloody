//! The spike's static linker (R2, R9). It reads one ELF64 relocatable object and writes a
//! static ET_EXEC with two PT_LOAD segments: read-execute for the ELF and program headers and
//! `.text`, and read-only for `.rodata`. It applies the object's PC-relative relocations and
//! sets the entry point to `_start`. There is no dynamic section and no libc.

const std = @import("std");
const Allocator = std.mem.Allocator;
const elf = @import("elf.zig");

pub const Error = elf.Error || error{ MissingEntry, RelocationOverflow, UnsupportedRelocation };

pub const base_addr: u64 = 0x400000;
const page: u64 = 0x1000;
const ehdr_size: usize = 64;
const phdr_size: usize = 56;
const pt_load: u32 = 1;
const pf_x: u32 = 1;
const pf_r: u32 = 4;

pub fn link(arena: Allocator, object: []const u8) Error![]u8 {
    const obj = try elf.readObject(arena, object);
    const start = for (obj.symbols) |s| {
        if (s.global and s.section == .text and std.mem.eql(u8, s.name, "_start")) break s;
    } else return error.MissingEntry;

    const text_off: u64 = page;
    const text_len: u64 = obj.text.len;
    const rodata_len: u64 = obj.rodata.len;
    const rodata_off = alignUp(text_off + text_len, page);
    const text_va = base_addr + text_off;
    const rodata_va = base_addr + rodata_off;

    const out = try arena.alloc(u8, @intCast(rodata_off + rodata_len));
    @memset(out, 0);
    writeEhdr(out[0..ehdr_size], text_va + start.value);
    writePhdr(out[ehdr_size..][0..phdr_size], 0, base_addr, text_off + text_len, pf_r | pf_x);
    writePhdr(out[ehdr_size + phdr_size ..][0..phdr_size], rodata_off, rodata_va, rodata_len, pf_r);
    @memcpy(out[@intCast(text_off)..][0..obj.text.len], obj.text);
    @memcpy(out[@intCast(rodata_off)..][0..obj.rodata.len], obj.rodata);

    for (obj.relocs) |r| {
        if (r.kind != elf.R_X86_64_PC32 and r.kind != elf.R_X86_64_PLT32) return error.UnsupportedRelocation;
        if (r.sym >= obj.symbols.len) return error.BadObject;
        if (r.offset + 4 > text_len) return error.BadObject;
        const sym = obj.symbols[r.sym];
        const sym_va: u64 = switch (sym.section) {
            .text => text_va + sym.value,
            .rodata => rodata_va + sym.value,
            .none => return error.UndefinedSymbol,
            .other => return error.UnsupportedRelocation,
        };
        const place = text_va + r.offset;
        const value: i64 = @as(i64, @intCast(sym_va)) + r.addend - @as(i64, @intCast(place));
        if (value < std.math.minInt(i32) or value > std.math.maxInt(i32)) return error.RelocationOverflow;
        const at: usize = @intCast(text_off + r.offset);
        std.mem.writeInt(i32, out[at..][0..4], @intCast(value), .little);
    }
    return out;
}

fn alignUp(x: u64, a: u64) u64 {
    return (x + a - 1) / a * a;
}

fn writeEhdr(h: []u8, entry: u64) void {
    @memcpy(h[0..4], "\x7fELF");
    h[4] = 2;
    h[5] = 1;
    h[6] = 1;
    std.mem.writeInt(u16, h[16..18], 2, .little);
    std.mem.writeInt(u16, h[18..20], elf.EM_X86_64, .little);
    std.mem.writeInt(u32, h[20..24], 1, .little);
    std.mem.writeInt(u64, h[24..32], entry, .little);
    std.mem.writeInt(u64, h[32..40], ehdr_size, .little);
    std.mem.writeInt(u16, h[52..54], ehdr_size, .little);
    std.mem.writeInt(u16, h[54..56], phdr_size, .little);
    std.mem.writeInt(u16, h[56..58], 2, .little);
}

fn writePhdr(p: []u8, offset: u64, vaddr: u64, filesz: u64, flags: u32) void {
    std.mem.writeInt(u32, p[0..4], pt_load, .little);
    std.mem.writeInt(u32, p[4..8], flags, .little);
    std.mem.writeInt(u64, p[8..16], offset, .little);
    std.mem.writeInt(u64, p[16..24], vaddr, .little);
    std.mem.writeInt(u64, p[24..32], vaddr, .little);
    std.mem.writeInt(u64, p[32..40], filesz, .little);
    std.mem.writeInt(u64, p[40..48], filesz, .little);
    std.mem.writeInt(u64, p[48..56], page, .little);
}

test "patches a call to a later function and sets the entry to _start" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const text = [_]u8{ 0xE8, 0, 0, 0, 0, 0xC3 };
    const funcs = [_]elf.Symbol{ .{ .name = "_start", .value = 0 }, .{ .name = "main", .value = 5 } };
    const relocs = [_]@import("x86.zig").Reloc{.{ .offset = 1, .kind = .plt32, .target = .{ .func = "main" }, .addend = -4 }};
    const obj = try elf.writeObject(a, .{ .text = &text, .rodata = "", .funcs = &funcs, .relocs = &relocs });
    const exe = try link(a, obj);
    try std.testing.expectEqualSlices(u8, "\x7fELF", exe[0..4]);
    try std.testing.expectEqual(@as(u64, 0x401000), std.mem.readInt(u64, exe[24..32], .little));
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0 }, exe[0x1001..0x1005]);
    try std.testing.expectEqual(@as(u8, 0xC3), exe[0x1005]);
}
