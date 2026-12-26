//! W3 spike driver. `bdc0-spike <input.bd> <out-dir>` runs source → lex → parse → resolve →
//! check → lower → x86-64 → ELF object → link. It writes `<out-dir>/program.o` and the
//! executable `<out-dir>/program`, and prints one timing line per stage to stderr. A
//! diagnostic is printed as `file:line:col: message`, and the driver exits 1.

const std = @import("std");
const Io = std.Io;
const check = @import("check.zig");
const codegen = @import("codegen.zig");
const elf = @import("elf.zig");
const lex = @import("lex.zig");
const link = @import("link.zig");
const lower = @import("lower.zig");
const parse = @import("parse.zig");
const x86 = @import("x86.zig");

const Stages = struct {
    io: Io,
    last: Io.Timestamp,

    fn mark(s: *Stages, name: []const u8) !void {
        const now = Io.Clock.awake.now(s.io);
        const ns = s.last.durationTo(now).nanoseconds;
        s.last = now;
        var buf: [128]u8 = undefined;
        const line = try std.fmt.bufPrint(&buf, "spike: {s} {d} ns\n", .{ name, ns });
        try Io.File.stderr().writeStreamingAll(s.io, line);
    }
};

fn failure(io: Io, path: []const u8, diag: lex.Diag, err: anyerror) !u8 {
    if (err == error.OutOfMemory) return err;
    var buf: [1024]u8 = undefined;
    const line = try std.fmt.bufPrint(&buf, "{s}:{d}:{d}: {s}\n", .{ path, diag.line, diag.col, diag.message });
    try Io.File.stderr().writeStreamingAll(io, line);
    return 1;
}

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const io = init.io;
    const argv = try init.minimal.args.toSlice(arena);
    if (argv.len != 3) {
        try Io.File.stderr().writeStreamingAll(io, "usage: bdc0-spike <input.bd> <out-dir>\n");
        return 2;
    }
    const input = argv[1];
    const out_dir = argv[2];

    var stages: Stages = .{ .io = io, .last = Io.Clock.awake.now(io) };
    const src = try Io.Dir.cwd().readFileAlloc(io, input, arena, .unlimited);

    var diag: lex.Diag = .{};
    const module = parse.parseText(arena, src, &diag) catch |err| return failure(io, input, diag, err);
    try stages.mark("parse");
    const main_fn = check.resolve(arena, module, &diag) catch |err| return failure(io, input, diag, err);
    const checked = check.typeCheck(arena, main_fn, &diag) catch |err| return failure(io, input, diag, err);
    try stages.mark("check");
    const program = try lower.lower(arena, checked);
    try stages.mark("lower");
    const obj_bytes = try elf.writeObject(arena, try codegen.generate(arena, program));
    try stages.mark("codegen");
    const exe = try link.link(arena, obj_bytes);
    try stages.mark("link");

    try Io.Dir.cwd().createDirPath(io, out_dir);
    const obj_path = try std.fmt.allocPrint(arena, "{s}/program.o", .{out_dir});
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = obj_path, .data = obj_bytes });
    const exe_path = try std.fmt.allocPrint(arena, "{s}/program", .{out_dir});
    try Io.Dir.cwd().writeFile(io, .{
        .sub_path = exe_path,
        .data = exe,
        .flags = .{ .permissions = Io.File.Permissions.fromMode(0o755) },
    });
    try stages.mark("write");
    return 0;
}

test "the hello program compiles and links to a static executable" {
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
    const module = try parse.parseText(a, src, &diag);
    const main_fn = try check.resolve(a, module, &diag);
    const checked = try check.typeCheck(a, main_fn, &diag);
    const program = try lower.lower(a, checked);
    const obj = try elf.writeObject(a, try codegen.generate(a, program));
    const exe = try link.link(a, obj);
    try std.testing.expectEqualSlices(u8, "\x7fELF", exe[0..4]);
    try std.testing.expectEqual(@as(u16, 2), std.mem.readInt(u16, exe[16..18], .little));
    try std.testing.expect(std.mem.indexOf(u8, exe, "hello, bloody\n") != null);
}

test {
    _ = check;
    _ = codegen;
    _ = elf;
    _ = lex;
    _ = link;
    _ = lower;
    _ = parse;
    _ = x86;
}
