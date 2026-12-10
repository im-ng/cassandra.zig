const std = @import("std");
const cassandra = @import("cassandra");

/// Small demo: build a client without connecting. A query triggers the lazy
/// connect, so this runs even when no Cassandra server is available.
pub fn main(init: std.process.Init) !void {
    var conn = try cassandra.Connection.init(init.gpa, .{
        .io = init.io,
        .contact_points = "127.0.0.1:9042",
    });
    defer conn.deinit();
    try std.Io.File.stdout().writeStreamingAll(init.io, "cassandra.zig: Cassandra client ready for 127.0.0.1:9042\n");
}
