const std = @import("std");
const builtin = @import("builtin");

const Translator = @import("translate_c").Translator;

/// Generate the OpenSSL C bindings used by `src/tls/openssl.zig`. The
/// translation runs on the host; the resulting module targets the build target.
pub fn openSslModule(b: *std.Build, header_path: std.Build.LazyPath, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode) *std.Build.Module {
    const dep = b.dependency("translate_c", .{});
    var t = Translator.init(dep, .{
        .c_source_file = header_path,
        .target = target,
        .optimize = optimize,
        .link_system_libs = &.{.{
            .name = "ssl",
            .options = .{ .use_pkg_config = .yes },
        }},
    });

    // pkg-config normally supplies the include path. These fallbacks cover
    // hosts where it is not installed (Homebrew on Apple Silicon, the Intel
    // prefix, and Debian's multiarch include directory).
    if (builtin.os.tag == .macos) {
        t.addIncludePath(.{ .cwd_relative = "/opt/homebrew/opt/openssl@4/include" });
        t.addIncludePath(.{ .cwd_relative = "/usr/local/opt/openssl@3/include" });
    } else {
        t.addIncludePath(.{ .cwd_relative = "/usr/include" });
        if (multiarch_name(target)) |m| {
            t.addIncludePath(.{ .cwd_relative = b.fmt("/usr/include/{s}", .{m}) });
        }
    }
    return t.mod;
}

/// Wire the C library and its bindings into any module that imports the
/// library root or the TLS wrapper.
pub fn wire(module: *std.Build.Module, openssl: *std.Build.Module) void {
    module.addImport("openssl", openssl);
    module.linkSystemLibrary("ssl", .{});
    module.linkSystemLibrary("crypto", .{});
    module.addLibraryPath(.{ .cwd_relative = "/opt/homebrew/lib" });
    module.addLibraryPath(.{ .cwd_relative = "/usr/local/lib" });
    module.addRPath(.{ .cwd_relative = "/opt/homebrew/lib" });
    module.addRPath(.{ .cwd_relative = "/usr/local/lib" });
    if (builtin.os.tag != .macos) {
        if (multiarch_dir()) |p| {
            module.addLibraryPath(.{ .cwd_relative = p });
        }
    }
}

fn multiarch_name(target: std.Build.ResolvedTarget) ?[]const u8 {
    if (target.result.cpu.arch != .x86_64) {
        return null;
    }
    return switch (target.result.os.tag) {
        .linux => "x86_64-linux-gnu",
        else => null,
    };
}

fn multiarch_dir() ?[]const u8 {
    if (builtin.os.tag != .linux) {
        return null;
    }
    return "/usr/lib/x86_64-linux-gnu";
}
