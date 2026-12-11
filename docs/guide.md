# Guide

A Cassandra CQL v4 driver for Zig 0.17. This page takes you from a
fresh checkout to a working query.

## What / Why

The driver is a Zig module, not a service. You pass it an allocator and a
`std.Io`, and it opens a TCP connection on the first query. There is no global
reactor to install and no config file to load.

> [!IMPORTANT]
> Connection is lazy. `create` only allocates buffers; the first `query` does
> STARTUP, AUTH and `USE <keyspace>`.

## Core

1. Add `cassandra` to your build graph and import it.
2. Construct `Cassandra.create(allocator, options)` with your Io and contact
   point.
3. Call `get`, `put`, `delete` or `query` with a full CQL statement.
4. Free returned slices and call `deinit`.

## Example first

```zig [src/main.zig]
const std = @import("std");
const cassandra = @import("cassandra");

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    var client = try cassandra.Cassandra.create(allocator, .{
        .io = init.io,
        .contact_points = "127.0.0.1:9042",
        .keyspace = "demo",
    });
    defer client.deinit();

    try client.put("INSERT INTO users (id, name) VALUES ('a', 'Ada')");

    const name = try client.get(allocator, "SELECT name FROM users WHERE id = 'a'");
    defer if (name) |n| allocator.free(n);
    std.debug.print("name: {s}\n", .{name orelse "none"});

    const rows = try client.query(allocator, "SELECT id, name FROM users");
    defer allocator.free(rows);
    std.debug.print("{s}\n", .{rows});
}
```

Run it with:

```bash [shell]
zig build test
cd examples/cassandra-basic && zig build run
```

The example does not connect until you set `CASSANDRA_RUN_QUERY=1`. For a full
create/read/update/delete cycle, see [Todo CRUD](./examples.md#todo-crud).

## TLS

Set `tls_enabled` and `tls_verify`, and give the client the CA certificate and
the DNS name on the server certificate:

```zig [src/main.zig]
var client = try cassandra.Cassandra.create(allocator, .{
    .io = io,
    .contact_points = "127.0.0.1:9042",
    .tls_enabled = true,
    .tls_verify = true,
    .tls_ca_path = ca_path, // e.g. "$(mkcert -CAROOT)/rootCA.pem"
    .tls_server_name = "localhost",
});
```

OpenSSL is required at build time. The `translate_c` dependency generates the
bindings from `src/tls/openssl.h` and links `ssl` and `crypto`. No stunnel or
other TLS proxy is needed for this path; the bridge in `testing/cassandra-tls/`
is optional.

## Trade-offs and limits

| Area | Status |
| ---- | ------ |
| CQL v4 STARTUP / AUTH / QUERY | ✅ |
| Rows decoding and JSON output | ✅ |
| Native TLS through OpenSSL | ✅ |
| Prepared statements and bound values | 🚧 |
| Paging, batches, compression, per-node failover | ⏳ |

> [!WARNING]
> Statements are sent verbatim. There is no value binding, so escape untrusted
> input before putting it into a CQL string.

## See also

- [API reference](./api.md)
- [Examples](./examples.md)
- [Documentation hub](./README.md)
