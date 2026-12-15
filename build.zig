const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Export `clades` as a reusable Zig module so other projects
    // (such as evolving-societies) can import it directly via build.zig.zon.
    const clades_mod = b.addModule("clades", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const exe = b.addExecutable(.{
        .name = "clades",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "clades", .module = clades_mod },
            },
        }),
    });
    b.installArtifact(exe);

    const run_step = b.step("run", "Run the cellular bioelectrics CLI demo");
    const run_cmd = b.addRunArtifact(exe);
    run_step.dependOn(&run_cmd.step);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();

    const tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/tests.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "clades", .module = clades_mod },
            },
        }),
    });
    const test_step = b.step("test", "Run biophysical verification tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
}
