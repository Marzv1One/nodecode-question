pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const dep = b.dependency("nanoui", .{ .target = target, .optimize = optimize });
    const exe = b.addExecutable(.{
        .name = "nodecode-question",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "nanoui", .module = dep.module("nanoui") }},
        }),
    });
    exe.subsystem = .windows; // GUI subsystem: no console window when spawned piped
    b.installArtifact(exe);
}

const std = @import("std");
