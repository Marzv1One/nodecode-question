pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const dep = b.dependency("nanoui", .{ .target = target, .optimize = optimize });
    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "nanoui", .module = dep.module("nanoui") }},
    });
    const exe = b.addExecutable(.{
        .name = "nodecode-question",
        .root_module = mod,
    });
    exe.subsystem = .windows; // GUI subsystem: no console window when spawned piped
    b.installArtifact(exe);

    const tests = b.addTest(.{ .root_module = mod });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run the dialog layout tests");
    test_step.dependOn(&run_tests.step);
}

const std = @import("std");
