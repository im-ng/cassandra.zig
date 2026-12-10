const std = @import("std");
const client = @import("cassandra_client.zig");

/// Thin, allocator-based facade over `Connection`. It mirrors the four calls
/// zero's datasource exposes, without depending on zero's request `Context`.
pub const Cassandra = struct {
    conn: client.Connection,

    pub fn create(allocator: std.mem.Allocator, opts: client.Options) !*Cassandra {
        const self = try allocator.create(Cassandra);
        errdefer allocator.destroy(self);
        self.* = .{ .conn = try client.Connection.init(allocator, opts) };
        return self;
    }

    pub fn deinit(self: *Cassandra) void {
        const allocator = self.conn.allocator;
        self.conn.deinit();
        allocator.destroy(self);
    }

    /// Run a SELECT-style statement and return the first column of the first
    /// row, owned by `allocator`, or `null` when no row matches.
    pub fn get(self: *Cassandra, allocator: std.mem.Allocator, statement: []const u8) !?[]const u8 {
        var res = try self.conn.query(statement);
        defer res.deinit();
        if (res.rows.len == 0) {
            return null;
        }
        if (res.rows[0].cells.len == 0) {
            return null;
        }
        const cell = res.rows[0].cells[0];
        if (cell.data == null) {
            return null;
        }
        return try allocator.dupe(u8, cell.data.?);
    }

    /// Run an INSERT/UPDATE-style statement. The result set is discarded.
    pub fn put(self: *Cassandra, statement: []const u8) !void {
        var res = try self.conn.query(statement);
        res.deinit();
    }

    /// Run a DELETE-style statement. The result set is discarded.
    pub fn delete(self: *Cassandra, statement: []const u8) !void {
        var res = try self.conn.query(statement);
        res.deinit();
    }

    /// Run an arbitrary statement and return the rows as a JSON array owned by
    /// `allocator`. Caller frees the result.
    pub fn query(self: *Cassandra, allocator: std.mem.Allocator, statement: []const u8) ![]u8 {
        var res = try self.conn.query(statement);
        defer res.deinit();
        return try res.toJson(allocator);
    }
};
