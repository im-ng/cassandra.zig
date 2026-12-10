const std = @import("std");
const common = @import("build/common.zig");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const openssl = common.openSslModule(b, b.path("src/tls/openssl.h"), target, optimize);

    // Downstream packages import `cassandra`; the test module imports the same
    // source so inline tests exercise exactly the public code path.
    const module = b.addModule("cassandra", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    common.wire(module, openssl);

    const test_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    common.wire(test_module, openssl);
    test_module.addImport("cassandra", module);

    const unit_tests = b.addTest(.{ .root_module = test_module });
    const run_exe_tests = b.addRunArtifact(unit_tests);

    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&run_exe_tests.step);

    const exe = b.addExecutable(.{
        .name = "cassandra",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });
    common.wire(exe.root_module, openssl);
    exe.root_module.addImport("cassandra", module);
    const run_step = b.step("run", "Run the standalone client demo");
    run_step.dependOn(&b.addRunArtifact(exe).step);
}
