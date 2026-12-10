# API

A Cassandra CQL v4 driver for Zig 0.17. This page lists the public
symbols, signatures and errors of `cassandra`.

## What / Why

The surface has two layers: `Connection` for decoded rows, and `Cassandra` for
allocator-based convenience. Both are explicit about lifetime and errors.

## Core

```zig [src/main.zig]
const std = @import("std");
const cassandra = @import("cassandra");

pub fn main(init: std.process.Init) !void {
    var conn = try cassandra.Connection.init(init.gpa, .{
        .io = init.io,
        .contact_points = "127.0.0.1:9042",
    });
    defer conn.deinit();

    var rows = try conn.query("SELECT release_version FROM system.local");
    defer rows.deinit();
    const json = try rows.toJson(init.gpa);
    defer init.gpa.free(json);
    std.debug.print("{s}\n", .{json});
}
```

### Symbols

| Symbol | Signature | Purpose |
| ------ | --------- | ------- |
| `Options` | `struct { io, contact_points, user, pass, keyspace, connect_retries, connect_backoff_ms, tls_* }` | Construction settings. |
| `Connection.init` | `init(allocator, Options) !Connection` | Allocate buffers and copy config strings. No network. |
| `Connection.deinit` | `deinit(*Connection) void` | Close TLS/socket, free owned memory. |
| `Connection.query` | `query(*Connection, cql) !QueryResult` | Run a CQL statement; connects on first use. |
| `QueryResult.deinit` | `deinit(*QueryResult) void` | Free columns, rows and cell data. |
| `QueryResult.toJson` | `toJson(*const QueryResult, alloc) ![]u8` | Render rows as a JSON array. Caller frees. |
| `Cassandra.create` | `create(allocator, Options) !*Cassandra` | Construct the facade. |
| `Cassandra.deinit` | `deinit(*Cassandra) void` | Release the client and its memory. |
| `Cassandra.get` | `get(*Cassandra, allocator, cql) !?[]const u8` | First column of the first row, or `null`. |
| `Cassandra.put` | `put(*Cassandra, cql) !void` | Run a statement and discard the result. |
| `Cassandra.delete` | `delete(*Cassandra, cql) !void` | Same as `put`, for DELETE. |
| `Cassandra.query` | `query(*Cassandra, allocator, cql) ![]u8` | Rows as JSON. Caller frees. |
| `Cell`, `Column`, `Row` | `struct` | Decoded result types. |
| `Consistency` | `enum(u16)` | CQL consistency levels; QUERY currently uses `one`. |
| `default_connect_retries` / `default_connect_backoff_ms` | constants | 20 attempts, 1000 ms apart. |

### Error set

| Error | Meaning |
| ----- | ------- |
| `CassandraConnectionFailed` | All contact points failed within the retry budget. |
| `CassandraAuthFailed` | The server rejected the SASL PLAIN credentials. |
| `CassandraStartupError` | STARTUP returned an ERROR frame. |
| `CassandraProtocolError` | Unexpected opcode, truncated frame or invalid length. |
| `CassandraQueryError` | QUERY returned an ERROR frame (bad CQL, unknown keyspace, and so on). |
| `CassandraInvalidResult` | A result body was malformed or exceeded the configured caps. |
| `CassandraFrameTooLarge` | The frame body exceeded the 16 MiB cap. |

Errors from OpenSSL and the allocator propagate unchanged.

> [!NOTE]
> Add a named error here in the same pass that introduces it in code.

## Trade-offs and limits

Frames and rows are capped (16 MiB frame, 4096 columns, 100000 rows) so a
malformed server cannot exhaust the client. `Connection` serialises queries with
a `std.Io.Mutex`; the facade does not add another lock.

All strings in `Options` are copied by `Connection.init`, so a caller may free
its config immediately. Returned slices are owned by the caller.

## See also

- [Guide](./guide.md)
- [Examples](./examples.md)
- [Architecture](./architecture.md)
