# Examples

A Cassandra CQL v4 driver for Zig 0.17. This page lists complete
programs you can build and copy.

## What / Why

An example compiles the public API the way a reader will use it. CI builds the
example, so snippets here cannot quietly drift from the library.

## Core

Every example lives under `examples/<name>-basic/` with its own `build.zig`,
`build.zig.zon`, `configs/.env`, `src/main.zig` and `readme.md`.

| Example | Shows | Status |
| ------- | ----- | ------ |
| `cassandra-basic` | Client construction, optional query, JSON output | ✅ |

## Example first

```bash [shell]
cd examples/cassandra-basic
zig build
./zig-out/bin/cassandra-basic
```

With a database available:

```bash [shell]
CASSANDRA_RUN_QUERY=1 CASSANDRA_QUERY="SELECT release_version FROM system.local" \
  ./zig-out/bin/cassandra-basic
```

The example builds a `Cassandra` client with options read from the environment.
It connects only when `CASSANDRA_RUN_QUERY` is set.

```zig [src/main.zig]
const std = @import("std");
const cassandra = @import("cassandra");

pub fn main(init: std.process.Init) !void {
    var client = try cassandra.Cassandra.create(init.gpa, .{
        .io = init.io,
        .contact_points = "127.0.0.1:9042",
        .keyspace = "demo",
    });
    defer client.deinit();

    const rows = try client.query(init.gpa, "SELECT id, name FROM users");
    defer init.gpa.free(rows);
    std.debug.print("{s}\n", .{rows});
}
```

## Trade-offs and limits

Examples are deliberately small. They do not cover error recovery, pooling or
production configuration; see [operations](./operations.md) for the test gates
and TLS fixture.

> [!NOTE]
> `CASSANDRA_TLS_ENABLED` and `CASSANDRA_TLS_VERIFY` turn on native TLS. Point the
> example at `127.0.0.1:9043` to use the optional stunnel bridge. Native TLS
> needs no bridge and is the tested default.

## See also

- [Guide](./guide.md)
- [API reference](./api.md)
- [Documentation hub](./README.md)
