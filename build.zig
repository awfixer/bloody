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
    _ = b;
}
