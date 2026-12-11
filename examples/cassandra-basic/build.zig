const std = @import("std");
const builtin = @import("builtin");
const Translator = @import("translate_c").Translator;

fn wire(module: *std.Build.Module, openssl: *std.Build.Module) void {
    module.addImport("openssl", openssl);
    module.linkSystemLibrary("ssl", .{});
    module.linkSystemLibrary("crypto", .{});
    module.addLibraryPath(.{ .cwd_relative = "/opt/homebrew/lib" });
    module.addLibraryPath(.{ .cwd_relative = "/usr/local/lib" });
    module.addRPath(.{ .cwd_relative = "/opt/homebrew/lib" });
    module.addRPath(.{ .cwd_relative = "/usr/local/lib" });
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // The example is its own package. It imports the library source directly
    // and translates the same OpenSSL header, so the TLS code paths are real
    // without a sibling path dependency in build.zig.zon.
    const dep = b.dependency("translate_c", .{});
    var translator = Translator.init(dep, .{
        .c_source_file = b.path("../../src/tls/openssl.h"),
        .target = target,
        .optimize = optimize,
        .link_system_libs = &.{.{
            .name = "ssl",
            .options = .{ .use_pkg_config = .yes },
        }},
    });
    if (builtin.os.tag == .macos) {
        translator.addIncludePath(.{ .cwd_relative = "/opt/homebrew/opt/openssl@4/include" });
    }
    const openssl = translator.mod;

    const lib = b.addModule("cassandra", .{
        .root_source_file = b.path("../../src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    wire(lib, openssl);

    const exe = b.addExecutable(.{
        .name = "cassandra-basic",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });
    wire(exe.root_module, openssl);
    exe.root_module.addImport("cassandra", lib);
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    // Resolve configs/.env from the example package, not the caller's cwd.
    run_cmd.setCwd(b.path("."));
    const run_step = b.step("run", "Run the cassandra-basic example");
    run_step.dependOn(&run_cmd.step);

    // The .env loader lives in the example package, so its tests are not
    // compiled by the library's own test step.
    const test_module = b.createModule(.{
        .root_source_file = b.path("src/env_file.zig"),
        .target = target,
        .optimize = optimize,
    });
    const tests = b.addTest(.{ .root_module = test_module });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run example unit tests");
    test_step.dependOn(&run_tests.step);
}
