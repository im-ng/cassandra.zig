const std = @import("std");
const cassandra = @import("cassandra");

/// Smallest runnable client. It constructs a `Cassandra` and only connects when
/// CASSANDRA_RUN_QUERY is set, so it works without a database for a quick check.
pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    var client = try cassandra.Cassandra.create(allocator, .{
        .io = init.io,
        .contact_points = init.environ_map.get("CASSANDRA_CONTACT_POINTS") orelse "127.0.0.1:9042",
        .user = init.environ_map.get("CASSANDRA_USER") orelse "cassandra",
        .pass = init.environ_map.get("CASSANDRA_PASSWORD") orelse "cassandra",
        .keyspace = init.environ_map.get("CASSANDRA_KEYSPACE"),
        .tls_enabled = init.environ_map.get("CASSANDRA_TLS_ENABLED") != null,
        .tls_verify = init.environ_map.get("CASSANDRA_TLS_VERIFY") != null,
        .tls_ca_path = init.environ_map.get("CASSANDRA_TLS_CA_PATH"),
        .tls_server_name = init.environ_map.get("CASSANDRA_TLS_SERVER_NAME"),
    });
    defer client.deinit();

    if (init.environ_map.get("CASSANDRA_RUN_QUERY") == null) {
        try std.Io.File.stdout().writeStreamingAll(
            init.io,
            "Client ready. Set CASSANDRA_RUN_QUERY=1 to query Cassandra.\n",
        );
        return;
    }

    const statement = init.environ_map.get("CASSANDRA_QUERY") orelse
        "SELECT release_version FROM system.local";
    const rows_json = try client.query(allocator, statement);
    defer allocator.free(rows_json);
    try std.Io.File.stdout().writeStreamingAll(init.io, rows_json);
    try std.Io.File.stdout().writeStreamingAll(init.io, "\n");
}
