//! cassandra.zig — a standalone Cassandra CQL v4 client for Zig 0.17.
//!
//! The low-level `Connection` exposes decoded rows. `Cassandra` is a small
//! allocator-based facade for get/put/delete/query. Bring your own `std.Io`.

pub const client = @import("cassandra_client.zig");
pub const Options = client.Options;
pub const Connection = client.Connection;
pub const QueryResult = client.QueryResult;
pub const Cell = client.Cell;
pub const Column = client.Column;
pub const Row = client.Row;
pub const Consistency = client.Consistency;
pub const Cassandra = @import("cassandra.zig").Cassandra;

// Importing the modules with `_ =` makes Zig compile their inline tests. A
// bare `pub const` re-export alone does not guarantee test discovery.
test {
    _ = @import("cassandra_client.zig");
    _ = @import("cassandra.zig");
}
