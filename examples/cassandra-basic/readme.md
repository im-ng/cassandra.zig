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

## Configuration file

The example reads `configs/.env` on startup. `zig build run` sets the working
directory to this package, so the path resolves from anywhere. Uncomment keys in
the file instead of exporting them by hand:

```bash [shell]
cd examples/cassandra-basic
zig build run
```

Values already in the process environment win over the file. Point
`CASSANDRA_ENV_FILE` at another path to use a different file:

```bash [shell]
CASSANDRA_ENV_FILE=./configs/.todo.env CASSANDRA_TODO=1 zig build run
```

Blank lines, `#` comments and `export ` prefixes are ignored. Quoted values are
supported; double quotes decode `\n`, `\r`, `\t` and escapes. The file is capped
at 1 MiB.

## Query a server

```bash
CASSANDRA_RUN_QUERY=1 \
CASSANDRA_QUERY="SELECT release_version FROM system.local" \
./zig-out/bin/cassandra-basic
```

The JSON array of rows goes to standard output. Use `CASSANDRA_CONTACT_POINTS`,
`CASSANDRA_USER`, `CASSANDRA_PASSWORD` and `CASSANDRA_KEYSPACE` to match your server.

## Todo CRUD

Set `CASSANDRA_TODO=1` to run a full create/read/update/delete cycle. The app
creates the `demo` keyspace and `demo.todos` table, inserts one row, reads it
back, marks it done, deletes it and reads again. Each step prints a line:

```bash [shell]
CASSANDRA_TODO=1 ./zig-out/bin/cassandra-basic
```

```text
created:  [{"id":"todo-1","title":"Write the example","done":false}]
title:    Write the example
updated:  [{"id":"todo-1","title":"Write the example","done":true}]
deleted:  []
```

This mode ignores `CASSANDRA_KEYSPACE` and uses `demo.todos` by name, so a fresh
server with no keyspace works. TLS settings still apply.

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
