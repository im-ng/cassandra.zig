# Architecture

A Cassandra CQL v4 driver for Zig 0.17. This page maps the source
files, the wire flow and who owns each piece of state.

## What / Why

The port from zero removed every zero-internal dependency. What remains is a
small set of files that can be imported by any Zig 0.17 application.

## Core

```mermaid
flowchart LR
    app[Application / example] -->|import| root[src/root.zig<br/>public API]
    root --> facade[src/cassandra.zig<br/>get / put / delete / query]
    root --> wire[src/cassandra_client.zig<br/>CQL v4 frames]
    wire --> tls[src/tls/openssl.zig<br/>optional TLS]
    wire --> stream[std.Io.net.Stream]
    facade --> wire
    stream --> cass[(Cassandra)]
```

| Layer | Lives in | Owns |
| ----- | -------- | ---- |
| Public API | `src/root.zig` | Re-exports and test discovery. |
| Facade | `src/cassandra.zig` | Allocator-based get/put/delete/query. |
| Wire client | `src/cassandra_client.zig` | Frame codec, handshake, retries, result parsing and JSON. |
| TLS | `src/tls/openssl.zig`, `src/tls/openssl.h` | OpenSSL context and `std.Io` reader/writer adapters. |
| Build | `build.zig`, `build/common.zig`, `build.zig.zon` | Module graph, OpenSSL translation, `test` and `run` steps. |
| Demo | `src/main.zig` | Constructs a client without connecting. |

The test module is separate from the demo module so `zig build test` compiles
the library on its own. The example is a standalone package that imports the
library source directly.

> [!IMPORTANT]
> `Connection.init` copies every string from `Options`. `Connection.deinit`
> frees them. A `QueryResult` owns its own cell data and must be deinitialized
> separately.

## Example first

```bash [shell]
zig build test
zig build test -Doptimize=ReleaseSafe
cd examples/cassandra-basic && zig build
```

Wire flow for the first query:

```mermaid
sequenceDiagram
    participant App
    participant Conn as Connection
    participant DB as Cassandra
    App->>Conn: query(CQL)
    Conn->>DB: TCP connect (contact points in order)
    Conn->>DB: STARTUP CQL_VERSION=3.0.0
    DB-->>Conn: READY or AUTHENTICATE
    Conn->>DB: SASL PLAIN (if asked)
    Conn->>DB: USE keyspace (if configured)
    Conn->>DB: QUERY frame (consistency ONE)
    DB-->>Conn: ROWS frame
    Conn-->>App: QueryResult
```

## Trade-offs and limits

The client is synchronous per connection. A mutex serialises queries so one
`Connection` is safe to share, but there is no connection pool or node
discovery. TLS is layered on the same socket by swapping the reader and writer
interfaces after the TCP connect.

Prepared statements, paging and compression need more frame types and are not
implemented. The CQL text is sent verbatim.

## See also

- [API reference](./api.md)
- [Guide](./guide.md)
- [Documentation hub](./README.md)
