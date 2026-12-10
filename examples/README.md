# Examples

Standalone Zig 0.17 mini-apps that exercise the cassandra.zig API. Each one is its
own package with its own `build.zig`, `build.zig.zon`, `configs/.env` and
`src/main.zig`.

| Example | What it shows | Build |
| --- | --- | --- |
| `cassandra-basic` | Client construction, optional query, JSON output | `cd examples/cassandra-basic && zig build` |

After building, run it with:

```bash
./examples/cassandra-basic/zig-out/bin/cassandra-basic
```

`cd examples/cassandra-basic && zig build run` builds and runs in one step.
See [`cassandra-basic/readme.md`](./cassandra-basic/readme.md) for the connection and
TLS options.
