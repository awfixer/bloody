//! ELF64 relocatable objects for the spike. `writeObject` is what codegen emits, and
//! `readObject` is what the linker reads. Both cover only what the spike uses: `.text`,
//! `.rodata`, one symbol table, `.rela.text`, and the two string tables. `readObject` rejects
//! anything else with `BadObject`; it never skips a section it does not understand.

const std = @import("std");
const Allocator = std.mem.Allocator;
const x86 = @import("x86.zig");

pub const Error = error{ BadObject, UndefinedSymbol, OutOfMemory };

pub const EM_X86_64: u16 = 62;
pub const R_X86_64_PC32: u32 = 2;
pub const R_X86_64_PLT32: u32 = 4;

const ET_REL: u16 = 1;
const SHT_PROGBITS: u32 = 1;
const SHT_SYMTAB: u32 = 2;
const SHT_STRTAB: u32 = 3;
const SHT_RELA: u32 = 4;
const SHF_ALLOC: u64 = 0x2;
const SHF_EXECINSTR: u64 = 0x4;
const SHF_INFO_LINK: u64 = 0x40;
const STB_LOCAL: u8 = 0;
const STB_GLOBAL: u8 = 1;
const STT_FUNC: u8 = 2;
const STT_SECTION: u8 = 3;
const shdr_size = 64;
const sym_size = 24;
const rela_size = 24;

pub const Symbol = struct {
    name: []const u8,
    /// Offset in `.text`.
    value: u32,
};

pub const Object = struct {
    text: []const u8,
    rodata: []const u8,
    funcs: []const Symbol,
    relocs: []const x86.Reloc,
};

pub const Section = enum { none, text, rodata, other };

pub const ParsedSymbol = struct {
    name: []const u8,
    section: Section,
    value: u64,
    global: bool,
    is_section: bool,
};

pub const ParsedReloc = struct {
    offset: u64,
    sym: u32,
    kind: u32,
    addend: i64,
};

pub const ParsedObject = struct {
    text: []const u8,
    rodata: []const u8,
    symbols: []const ParsedSymbol,
    relocs: []const ParsedReloc,
};

const Shdr = struct {
    name: u32,
    sh_type: u32,
    offset: u64,
    size: u64,
    link: u32,
    info: u32,
};

const Names = struct {
    bytes: std.ArrayList(u8) = .empty,

    fn add(n: *Names, arena: Allocator, s: []const u8) Allocator.Error!u32 {
        const off: u32 = @intCast(n.bytes.items.len);
        try n.bytes.appendSlice(arena, s);
        try n.bytes.append(arena, 0);
        return off;
    }
};

fn put(comptime T: type, arena: Allocator, list: *std.ArrayList(u8), v: T) Allocator.Error!void {
    var buf: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &buf, v, .little);
    try list.appendSlice(arena, &buf);
}

fn padTo(arena: Allocator, list: *std.ArrayList(u8), alignment: usize) Allocator.Error!void {
    while (list.items.len % alignment != 0) try list.append(arena, 0);
}

fn funcIndex(funcs: []const Symbol, name: []const u8) ?usize {
    for (funcs, 0..) |f, i| {
        if (std.mem.eql(u8, f.name, name)) return i;
    }
    return null;
}

fn putSym(arena: Allocator, list: *std.ArrayList(u8), name: u32, info: u8, shndx: u16, value: u64) Allocator.Error!void {
    try put(u32, arena, list, name);
    try put(u8, arena, list, info);
    try put(u8, arena, list, 0);
    try put(u16, arena, list, shndx);
    try put(u64, arena, list, value);
    try put(u64, arena, list, 0);
}

fn putShdr(arena: Allocator, list: *std.ArrayList(u8), name: u32, sh_type: u32, flags: u64, offset: u64, size: u64, link: u32, info: u32, alignment: u64, entsize: u64) Allocator.Error!void {
    try put(u32, arena, list, name);
    try put(u32, arena, list, sh_type);
    try put(u64, arena, list, flags);
    try put(u64, arena, list, 0);
    try put(u64, arena, list, offset);
    try put(u64, arena, list, size);
    try put(u32, arena, list, link);
    try put(u32, arena, list, info);
    try put(u64, arena, list, alignment);
    try put(u64, arena, list, entsize);
}

pub fn writeObject(arena: Allocator, obj: Object) Error![]u8 {
    var strtab: Names = .{};
    try strtab.bytes.append(arena, 0);
    var shstr: Names = .{};
    try shstr.bytes.append(arena, 0);
    const name_text = try shstr.add(arena, ".text");
    const name_rodata = try shstr.add(arena, ".rodata");
    const name_symtab = try shstr.add(arena, ".symtab");
    const name_strtab = try shstr.add(arena, ".strtab");
    const name_rela = try shstr.add(arena, ".rela.text");
    const name_shstrtab = try shstr.add(arena, ".shstrtab");

    var symtab: std.ArrayList(u8) = .empty;
    try putSym(arena, &symtab, 0, 0, 0, 0);
    try putSym(arena, &symtab, 0, (STB_LOCAL << 4) | STT_SECTION, 1, 0);
    try putSym(arena, &symtab, 0, (STB_LOCAL << 4) | STT_SECTION, 2, 0);
    for (obj.funcs) |f| {
        const name = try strtab.add(arena, f.name);
        try putSym(arena, &symtab, name, (STB_GLOBAL << 4) | STT_FUNC, 1, f.value);
    }

    var rela: std.ArrayList(u8) = .empty;
    for (obj.relocs) |r| {
        const sym: u64 = switch (r.target) {
            .rodata => 2,
            .func => |name| blk: {
                const idx = funcIndex(obj.funcs, name) orelse return error.UndefinedSymbol;
                break :blk 3 + @as(u64, @intCast(idx));
            },
        };
        const kind: u64 = switch (r.kind) {
            .pc32 => R_X86_64_PC32,
            .plt32 => R_X86_64_PLT32,
        };
        try put(u64, arena, &rela, r.offset);
        try put(u64, arena, &rela, (sym << 32) | kind);
        try put(i64, arena, &rela, r.addend);
    }

    var out: std.ArrayList(u8) = .empty;
    try out.appendNTimes(arena, 0, shdr_size);
    const text_off = out.items.len;
    try out.appendSlice(arena, obj.text);
    const rodata_off = out.items.len;
    try out.appendSlice(arena, obj.rodata);
    try padTo(arena, &out, 8);
    const symtab_off = out.items.len;
    try out.appendSlice(arena, symtab.items);
    const strtab_off = out.items.len;
    try out.appendSlice(arena, strtab.bytes.items);
    try padTo(arena, &out, 8);
    const rela_off = out.items.len;
    try out.appendSlice(arena, rela.items);
    const shstr_off = out.items.len;
    try out.appendSlice(arena, shstr.bytes.items);
    try padTo(arena, &out, 8);
    const shoff = out.items.len;

    var shdrs: std.ArrayList(u8) = .empty;
    try putShdr(arena, &shdrs, 0, 0, 0, 0, 0, 0, 0, 0, 0);
    try putShdr(arena, &shdrs, name_text, SHT_PROGBITS, SHF_ALLOC | SHF_EXECINSTR, text_off, obj.text.len, 0, 0, 16, 0);
    try putShdr(arena, &shdrs, name_rodata, SHT_PROGBITS, SHF_ALLOC, rodata_off, obj.rodata.len, 0, 0, 1, 0);
    try putShdr(arena, &shdrs, name_symtab, SHT_SYMTAB, 0, symtab_off, symtab.items.len, 4, 3, 8, sym_size);
    try putShdr(arena, &shdrs, name_strtab, SHT_STRTAB, 0, strtab_off, strtab.bytes.items.len, 0, 0, 1, 0);
    try putShdr(arena, &shdrs, name_rela, SHT_RELA, SHF_INFO_LINK, rela_off, rela.items.len, 3, 1, 8, rela_size);
    try putShdr(arena, &shdrs, name_shstrtab, SHT_STRTAB, 0, shstr_off, shstr.bytes.items.len, 0, 0, 1, 0);
    try out.appendSlice(arena, shdrs.items);

    const h = out.items[0..shdr_size];
    @memcpy(h[0..4], "\x7fELF");
    h[4] = 2;
    h[5] = 1;
    h[6] = 1;
    std.mem.writeInt(u16, h[16..18], ET_REL, .little);
    std.mem.writeInt(u16, h[18..20], EM_X86_64, .little);
    std.mem.writeInt(u32, h[20..24], 1, .little);
    std.mem.writeInt(u64, h[40..48], shoff, .little);
    std.mem.writeInt(u16, h[52..54], shdr_size, .little);
    std.mem.writeInt(u16, h[58..60], shdr_size, .little);
    std.mem.writeInt(u16, h[60..62], 7, .little);
    std.mem.writeInt(u16, h[62..64], 6, .little);
    return out.items;
}

fn slice(b: []const u8, off: u64, len: u64) Error![]const u8 {
    if (off > b.len or len > b.len - off) return error.BadObject;
    const start: usize = @intCast(off);
    const n: usize = @intCast(len);
    return b[start..][0..n];
}

fn rd(comptime T: type, b: []const u8, off: u64) Error!T {
    const bytes = try slice(b, off, @sizeOf(T));
    return std.mem.readInt(T, bytes[0..@sizeOf(T)], .little);
}

fn cstr(tab: []const u8, off: u32) Error![]const u8 {
    const start: usize = off;
    if (start >= tab.len) return error.BadObject;
    const end = std.mem.indexOfScalarPos(u8, tab, start, 0) orelse return error.BadObject;
    return tab[start..end];
}

fn shdrAt(b: []const u8, off: u64) Error!Shdr {
    return .{
        .name = try rd(u32, b, off),
        .sh_type = try rd(u32, b, off + 4),
        .offset = try rd(u64, b, off + 24),
        .size = try rd(u64, b, off + 32),
        .link = try rd(u32, b, off + 40),
        .info = try rd(u32, b, off + 44),
    };
}

fn sectionBytes(b: []const u8, s: Shdr) Error![]const u8 {
    return slice(b, s.offset, s.size);
}

pub fn readObject(arena: Allocator, b: []const u8) Error!ParsedObject {
    if (b.len < shdr_size or !std.mem.eql(u8, b[0..4], "\x7fELF")) return error.BadObject;
    if (b[4] != 2 or b[5] != 1) return error.BadObject;
    if (try rd(u16, b, 16) != ET_REL or try rd(u16, b, 18) != EM_X86_64) return error.BadObject;
    const shoff = try rd(u64, b, 40);
    const shentsize = try rd(u16, b, 58);
    const shnum = try rd(u16, b, 60);
    const shstrndx = try rd(u16, b, 62);
    if (shentsize != shdr_size or shnum == 0 or shstrndx >= shnum) return error.BadObject;

    const table = try slice(b, shoff, @as(u64, shnum) * shdr_size);
    const secs = try arena.alloc(Shdr, shnum);
    for (secs, 0..) |*s, i| s.* = try shdrAt(table, @as(u64, i) * shdr_size);

    const names = try sectionBytes(b, secs[shstrndx]);
    var text_i: ?usize = null;
    var rodata_i: ?usize = null;
    var symtab_i: ?usize = null;
    var rela_i: ?usize = null;
    for (secs, 0..) |s, i| {
        const name = try cstr(names, s.name);
        if (std.mem.eql(u8, name, ".text")) text_i = i;
        if (std.mem.eql(u8, name, ".rodata")) rodata_i = i;
        if (std.mem.eql(u8, name, ".symtab")) symtab_i = i;
        if (std.mem.eql(u8, name, ".rela.text")) rela_i = i;
    }
    const ti = text_i orelse return error.BadObject;
    const ri = rodata_i orelse return error.BadObject;
    const si = symtab_i orelse return error.BadObject;
    if (secs[si].link >= shnum) return error.BadObject;

    const symbytes = try sectionBytes(b, secs[si]);
    const strtab = try sectionBytes(b, secs[secs[si].link]);
    if (symbytes.len % sym_size != 0) return error.BadObject;
    const syms = try arena.alloc(ParsedSymbol, symbytes.len / sym_size);
    for (syms, 0..) |*sym, i| {
        const off = @as(u64, i) * sym_size;
        const info = symbytes[@intCast(off + 4)];
        const shndx: usize = try rd(u16, symbytes, off + 6);
        sym.* = .{
            .name = try cstr(strtab, try rd(u32, symbytes, off)),
            .section = if (shndx == 0) .none else if (shndx == ti) .text else if (shndx == ri) .rodata else .other,
            .value = try rd(u64, symbytes, off + 8),
            .global = info >> 4 == STB_GLOBAL,
            .is_section = info & 0xf == STT_SECTION,
        };
    }

    var relocs: []const ParsedReloc = &.{};
    if (rela_i) |k| {
        if (secs[k].info != ti) return error.BadObject;
        const rb = try sectionBytes(b, secs[k]);
        if (rb.len % rela_size != 0) return error.BadObject;
        const list = try arena.alloc(ParsedReloc, rb.len / rela_size);
        for (list, 0..) |*r, i| {
            const off = @as(u64, i) * rela_size;
            const info = try rd(u64, rb, off + 8);
            r.* = .{
                .offset = try rd(u64, rb, off),
                .sym = @intCast(info >> 32),
                .kind = @intCast(info & 0xffff_ffff),
                .addend = try rd(i64, rb, off + 16),
            };
        }
        relocs = list;
    }

    return .{
        .text = try sectionBytes(b, secs[ti]),
        .rodata = try sectionBytes(b, secs[ri]),
        .symbols = syms,
        .relocs = relocs,
    };
}

test "round-trips an object and keeps its symbols and relocations" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    const text = [_]u8{ 0x31, 0xED, 0xE8, 0, 0, 0, 0, 0xC3 };
    const funcs = [_]Symbol{ .{ .name = "_start", .value = 0 }, .{ .name = "main", .value = 7 } };
    const relocs = [_]x86.Reloc{
        .{ .offset = 3, .kind = .plt32, .target = .{ .func = "main" }, .addend = -4 },
        .{ .offset = 0, .kind = .pc32, .target = .rodata, .addend = 0 },
    };
    const bytes = try writeObject(a, .{ .text = &text, .rodata = "hi\n", .funcs = &funcs, .relocs = &relocs });
    const parsed = try readObject(a, bytes);
    try std.testing.expectEqualSlices(u8, &text, parsed.text);
    try std.testing.expectEqualStrings("hi\n", parsed.rodata);
    try std.testing.expectEqual(@as(usize, 5), parsed.symbols.len);
    try std.testing.expectEqualStrings("main", parsed.symbols[4].name);
    try std.testing.expect(parsed.symbols[4].global);
    try std.testing.expect(parsed.symbols[1].is_section);
    try std.testing.expectEqual(Section.text, parsed.symbols[4].section);
    try std.testing.expectEqual(@as(usize, 2), parsed.relocs.len);
    try std.testing.expectEqual(R_X86_64_PLT32, parsed.relocs[0].kind);
    try std.testing.expectEqual(@as(u32, 4), parsed.relocs[0].sym);
    try std.testing.expectEqual(@as(i64, -4), parsed.relocs[0].addend);
    try std.testing.expectEqual(@as(u32, 2), parsed.relocs[1].sym);
}

test "rejects bytes that are not an ELF relocatable object" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const a = arena_state.allocator();
    try std.testing.expectError(error.BadObject, readObject(a, "not an object file, just text padding."));
}
