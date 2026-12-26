const std = @import("std");
const builtin = @import("builtin");

// Stage-0 is pinned to one Zig release (O9). Building with any other compiler is refused,
// so a toolchain change is always a reviewed change; bootstrap/UPGRADE.md lists the steps.
comptime {
    const pinned: std.SemanticVersion = .{ .major = 0, .minor = 17, .patch = 1 };
    if (builtin.zig_version.order(pinned) != .eq) {
        @compileError("this build requires Zig 0.17.1 (bootstrap/zig-toolchain.json)");
    }
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // W3 spike (bootstrap/spike): source to a running x86-64 Linux executable, with no LLVM,
    // no LLD, and no C compiler in the path (D19).
    const spike_root = b.createModule(.{
        .root_source_file = b.path("bootstrap/spike/src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    const spike = b.addExecutable(.{ .name = "bdc0-spike", .root_module = spike_root });
    const install_spike = b.addInstallArtifact(spike, .{});
    b.getInstallStep().dependOn(&install_spike.step);

    const spike_step = b.step("spike", "Build the W3 spike (bdc0-spike) into zig-out/bin");
    spike_step.dependOn(&install_spike.step);

    const spike_tests = b.addTest(.{ .root_module = spike_root });
    const test_spike_step = b.step("test-spike", "Run the W3 spike's Zig unit tests");
    test_spike_step.dependOn(&b.addRunArtifact(spike_tests).step);
}
