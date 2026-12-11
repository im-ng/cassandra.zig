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

## Todo CRUD

Set `CASSANDRA_TODO=1` to run the full create/read/update/delete cycle. The
example creates the `demo` keyspace and `demo.todos` table, writes one row, reads
it back, flips `done`, deletes it and reads again:

```bash [shell]
CASSANDRA_TODO=1 ./zig-out/bin/cassandra-basic
```

```text
created:  [{"id":"todo-1","title":"Write the example","done":false}]
title:    Write the example
updated:  [{"id":"todo-1","title":"Write the example","done":true}]
deleted:  []
```

Todo mode connects without `CASSANDRA_KEYSPACE` and uses the fully qualified
`demo.todos` table. It works on a fresh server that has no keyspace yet.

## Configuration file

The example reads `configs/.env` at startup, so keys can live in a file instead
of the shell. Uncomment the ones you need and run:

```bash [shell]
cd examples/cassandra-basic && zig build run
```

Process environment values win over file values. Set `CASSANDRA_ENV_FILE` to
read another path; a missing explicit path is an error. The exact syntax and
quote handling are described in the example's own readme.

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
