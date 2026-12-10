# cassandra.zig Documentation

> These Markdown files are the source of the VitePress site. `bun run docs:dev`
> serves them locally; `bun run docs:build` publishes them. This page is the
> canonical hub; `docs/index.md` is the site home and `docs/start.md` is the
> published copy of this hub.

**Start here. This page is the map.** Read the mental model once, then follow
the path that matches what you're doing: using the module ([guide](./guide.md)),
looking up a symbol ([api](./api.md)), copying a working program
([examples](./examples.md)), understanding the wire code
([architecture](./architecture.md)), or running tests against a real server
([operations](./operations.md)).

---

## Mental model

cassandra.zig is a Cassandra CQL v4 client for Zig 0.17.0. It connects lazily:
constructing a client allocates buffers, and the first `query` opens the socket,
performs the STARTUP/AUTH handshake and runs `USE <keyspace>`.

> [!IMPORTANT]
> **The caller owns the reactor, the allocator and every returned slice.**

```mermaid
flowchart LR
    app[Application] -->|io + options| conn[Connection]
    conn -->|CQL frames| cass[(Cassandra)]
    cass -->|ROWS frame| conn
    conn -->|QueryResult or JSON| app
```

There is no global Io and no hidden background worker. Pass a `std.Io` when you
construct the client, and call `deinit` when the client is no longer needed.

---

## Glossary

| Term | Meaning |
| ---- | ------- |
| **Connection** | Low-level client (`src/cassandra_client.zig`). `query` returns a `QueryResult`. |
| **Cassandra** | Allocator-based facade (`src/cassandra.zig`) with `get`/`put`/`delete`/`query`. |
| **Options** | Construction-time settings: Io, contact points, credentials, keyspace, TLS. |
| **QueryResult** | Decoded columns and rows; `deinit` frees the owned cells. |
| **Contact point** | A `host:port` string. Multiple points are comma-separated and tried in order. |
| **TLS** | Optional OpenSSL layer; `tls_verify` checks the chain and the server name. |

> [!NOTE]
> Other docs link back here instead of repeating these definitions.

---

## End-to-end path

```mermaid
sequenceDiagram
    participant App as Application
    participant Facade as Cassandra
    participant Conn as Connection
    participant DB as Cassandra

    App->>Facade: create(allocator, options)
    App->>Facade: query(allocator, CQL)
    Facade->>Conn: query(CQL)
    Conn->>DB: STARTUP / AUTH / USE
    Conn->>DB: QUERY frame
    DB-->>Conn: ROWS frame
    Conn-->>Facade: QueryResult
    Facade-->>App: JSON (caller frees)
    App->>Facade: deinit()
```

1. **Construct.** Pass an allocator and `Options` with your `std.Io`.
2. **Call.** `query` connects on first use and returns caller-owned JSON, or
   use `Connection.query` for decoded rows.
3. **Handle errors.** Connection, auth, protocol and query failures are
   explicit Zig errors.
4. **Tear down.** `deinit` closes TLS and the socket, then frees owned strings.

> [!WARNING]
> Contact points need a colon and a port. `127.0.0.1:9042` works;
> `127.0.0.1` is skipped silently.

---

## Doc map

| Read this to… | Doc |
| ------------- | --- |
| Use the module in a first program | [guide](./guide.md) |
| Look up every public symbol and error | [api](./api.md) |
| Copy a complete, buildable mini-app | [examples](./examples.md) |
| Understand the module layout and data flow | [architecture](./architecture.md) |
| Build, test, configure and run TLS tests | [operations](./operations.md) |
| Change history | [changelog](./changelog.md) |
| What is planned next | [roadmap](./roadmap.md) |
