# cassandra-basic

The smallest runnable app in cassandra.zig. It constructs a real `Cassandra`
client from the library source and connects only when asked to.

## Run

From the repository root:

```bash
cd examples/cassandra-basic
zig build
./zig-out/bin/cassandra-basic
```

`zig build run` builds and runs in one step. Without a database the output is:

```
Client ready. Set CASSANDRA_RUN_QUERY=1 to query Cassandra.
```

## Query a server

```bash
CASSANDRA_RUN_QUERY=1 \
CASSANDRA_QUERY="SELECT release_version FROM system.local" \
./zig-out/bin/cassandra-basic
```

The JSON array of rows goes to standard output. Use `CASSANDRA_CONTACT_POINTS`,
`CASSANDRA_USER`, `CASSANDRA_PASSWORD` and `CASSANDRA_KEYSPACE` to match your server.

## TLS

Use the mkcert CA in place and set:

```bash
CASSANDRA_TLS_ENABLED=1 CASSANDRA_TLS_VERIFY=1 \
CASSANDRA_TLS_CA_PATH=/absolute/path/to/rootCA.pem \
CASSANDRA_TLS_SERVER_NAME=localhost CASSANDRA_RUN_QUERY=1 \
./zig-out/bin/cassandra-basic
```

That is the tested path and needs no bridge. To use the optional stunnel
bridge instead, leave TLS off and point `CASSANDRA_CONTACT_POINTS` at
`127.0.0.1:9043`.

## Build layout

This is its own Zig package with `build.zig`, `build.zig.zon`, `configs/.env`
and `src/main.zig`. Its zon pins `translate_c`; `build.zig` imports the library
source and the OpenSSL header directly, so no sibling path dependency is needed.
