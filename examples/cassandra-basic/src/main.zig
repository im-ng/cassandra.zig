const std = @import("std");
const cassandra = @import("cassandra");
const env_file = @import("env_file.zig");

const todo_select = "SELECT id, title, done FROM demo.todos WHERE id = 'todo-1'";

fn writeLine(init: std.process.Init, prefix: []const u8, text: []const u8) !void {
    try std.Io.File.stdout().writeStreamingAll(init.io, prefix);
    try std.Io.File.stdout().writeStreamingAll(init.io, text);
    try std.Io.File.stdout().writeStreamingAll(init.io, "\n");
}

/// Run a full create/read/update/delete cycle on one todo row.
/// The keyspace is created here, so this mode must connect without `USE`.
fn runTodo(
    init: std.process.Init,
    allocator: std.mem.Allocator,
    client: *cassandra.Cassandra,
) !void {
    try client.put("CREATE KEYSPACE IF NOT EXISTS demo WITH replication = " ++
        "{'class':'SimpleStrategy','replication_factor':1}");
    try client.put("CREATE TABLE IF NOT EXISTS demo.todos " ++
        "(id text PRIMARY KEY, title text, done boolean)");
    try client.put("INSERT INTO demo.todos (id, title, done) " ++
        "VALUES ('todo-1', 'Write the example', false)");

    const created = try client.query(allocator, todo_select);
    defer allocator.free(created);
    try writeLine(init, "created:  ", created);

    const title = try client.get(allocator, "SELECT title FROM demo.todos WHERE id = 'todo-1'");
    defer {
        if (title) |t| {
            allocator.free(t);
        }
    }
    try writeLine(init, "title:    ", title orelse "missing");

    try client.put("UPDATE demo.todos SET done = true WHERE id = 'todo-1'");
    const updated = try client.query(allocator, todo_select);
    defer allocator.free(updated);
    try writeLine(init, "updated:  ", updated);

    try client.delete("DELETE FROM demo.todos WHERE id = 'todo-1'");
    const deleted = try client.query(allocator, todo_select);
    defer allocator.free(deleted);
    try writeLine(init, "deleted:  ", deleted);
}

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    try env_file.load(allocator, init.io, init.environ_map);
    const todo_mode = init.environ_map.get("CASSANDRA_TODO") != null;
    var client = try cassandra.Cassandra.create(allocator, .{
        .io = init.io,
        .contact_points = init.environ_map.get("CASSANDRA_CONTACT_POINTS") orelse "127.0.0.1:9042",
        .user = init.environ_map.get("CASSANDRA_USER") orelse "cassandra",
        .pass = init.environ_map.get("CASSANDRA_PASSWORD") orelse "cassandra",
        // Todo mode creates the keyspace, so `USE` would fail on a fresh server.
        .keyspace = if (todo_mode) null else init.environ_map.get("CASSANDRA_KEYSPACE"),
        .tls_enabled = init.environ_map.get("CASSANDRA_TLS_ENABLED") != null,
        .tls_verify = init.environ_map.get("CASSANDRA_TLS_VERIFY") != null,
        .tls_ca_path = init.environ_map.get("CASSANDRA_TLS_CA_PATH"),
        .tls_server_name = init.environ_map.get("CASSANDRA_TLS_SERVER_NAME"),
    });
    defer client.deinit();

    if (todo_mode) {
        try runTodo(init, allocator, client);
        return;
    }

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
