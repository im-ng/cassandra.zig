# cassandra.zig

[![CI](https://github.com/im-ng/cassandra.zig/actions/workflows/ci.yml/badge.svg)](https://github.com/im-ng/cassandra.zig/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A Cassandra CQL v4 driver for Zig 0.17. This is a standalone Zig
0.17.0 module: it speaks the CQL binary protocol v4 directly over TCP, with
optional TLS through the system OpenSSL library. It does not depend on zero.

## Quickstart

Requires Zig 0.17.0. OpenSSL development headers are needed for TLS; Bun is
needed only for the documentation site.

```bash
git clone https://github.com/im-ng/cassandra.zig.git
cd cassandra.zig
zig build test
zig build test -Doptimize=ReleaseSafe
```

Add it as a dependency:

```bash
zig fetch --save https://github.com/im-ng/cassandra.zig/archive/refs/heads/main.tar.gz
```

Then import the module and construct a client. The caller supplies the `std.Io`
reactor and the allocator; there is no global state.

```zig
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

`client.query` returns a JSON array of row objects. `client.get` returns the
first column of the first row, and `client.put` / `client.delete` discard the
result. All returned slices are owned by the caller.

For decoded rows instead of JSON, use `cassandra.Connection.query`, which returns a
`QueryResult` with `columns`, `rows` and `cells`.

## TLS

```zig
var client = try cassandra.Cassandra.create(allocator, .{
    .io = io,
    .contact_points = "127.0.0.1:9042",
    .tls_enabled = true,
    .tls_verify = true,
    .tls_ca_path = ca_path, // e.g. "$(mkcert -CAROOT)/rootCA.pem"
    .tls_server_name = "localhost",
});
```

The TLS layer uses the system OpenSSL library through a `translate-c` binding.
**No stunnel is required** — this is the tested default path. Zig's own
`std.crypto.tls` is not used: Cassandra's JVM TLS stack silently drops
post-handshake CQL records from that client. A stunnel bridge is available only
for callers that prefer to terminate TLS outside the process; see
[`testing/cassandra-tls/`](testing/cassandra-tls/README.md).

## Documentation

The canonical documentation hub is [`docs/README.md`](docs/README.md). Start
with the [guide](docs/guide.md) for a first program and the [API](docs/api.md)
for exact signatures.

## Examples

[`examples/README.md`](examples/README.md) indexes the runnable mini-app. It
builds against the library source and runs without a database until
`CASSANDRA_RUN_QUERY=1` is set.

## Configuration

`configs/.env` lists the connection and TLS keys used by the example. The
module itself only reads the `Options` struct; it never reads environment
variables.

## Verify

```bash
zig fmt --check build.zig build.zig.zon src examples
zig build test
zig build test -Doptimize=ReleaseSafe
cd examples/cassandra-basic && zig build
bun install --frozen-lockfile && bun run docs:build
```

Live and TLS round-trip tests are gated by `CASSANDRA_TEST` and
`CASSANDRA_TLS_TEST`; both work without stunnel. `CASSANDRA_STUNNEL_TEST` is
only for the optional bridge. See [`docs/operations.md`](docs/operations.md).

## Limits

CQL v4 QUERY with consistency ONE and no bound values. No prepared statements,
batches, paging, compression negotiation, retries per statement, or driver-side
load balancing. 

Contact points must be `host:port`

Retries and backoff are configurable.

## License

MIT. See [LICENSE](LICENSE).
