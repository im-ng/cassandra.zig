# Operations

A Cassandra CQL v4 driver for Zig 0.17. This page covers building,
testing, TLS fixtures and troubleshooting.

## What / Why

Local checks mirror CI: the same format check, Debug and ReleaseSafe tests,
example build and docs build. Live database tests are opt-in because they need
a running Cassandra.

## Core

```mermaid
flowchart LR
    fmt[zig fmt --check] --> test[zig build test]
    test --> safe[zig build test -Doptimize=ReleaseSafe]
    safe --> ex[examples: build]
    ex --> docs[bun run docs:build]
```

| Task | Command |
| ---- | ------- |
| Format check | `zig fmt --check build.zig build.zig.zon src examples` |
| Tests (Debug) | `zig build test` |
| Tests (ReleaseSafe) | `zig build test -Doptimize=ReleaseSafe` |
| Demo | `zig build run` |
| Example | `cd examples/cassandra-basic && zig build` |
| Docs | `bun install --frozen-lockfile && bun run docs:build` |
| Deploy | GitHub Pages, gated to push. Plain PRs never deploy. |

Configuration for the example lives in `configs/.env` with `CASSANDRA_`-prefixed
keys. The library itself only reads `Options`.

## TLS test container

`testing/cassandra-tls/` reuses the verified config from
`zero-extended/cassandra-tls`. Its `run.sh` generates the server cert with
`mkcert` and the Java stores with `openssl`, then the Dockerfile bakes the
config, stores and root CA into the Cassandra 4.1 image and chowns
`/etc/cassandra` so the entrypoint can rewrite the yaml. No certs are committed;
delete `certs/` to force regeneration.

```bash [shell]
cd testing/cassandra-tls
./run.sh              # native TLS on 127.0.0.1:9042 — no stunnel needed
./run.sh --stunnel    # optional: also expose plaintext bridge on 127.0.0.1:9043
```

> [!TIP]
> The default pod has no stunnel container. `CASSANDRA_TLS_TEST=1` connects
> straight to 9042 and verifies the CA and server name. Stunnel is only needed
> when the caller speaks plaintext and wants TLS terminated outside the app.

Then, from the project root:

```bash [shell]
CASSANDRA_TLS_TEST=1 zig build test
CASSANDRA_STUNNEL_TEST=1 zig build test   # only with --stunnel
```

Environment overrides: `CASSANDRA_TLS_CA_PATH`, `CASSANDRA_TLS_SERVER_NAME`,
`CASSANDRA_TLS_CONTACT_POINTS`, `CASSANDRA_STUNNEL_CONTACT_POINTS`. A plaintext
live round-trip is gated by `CASSANDRA_TEST` with `CASSANDRA_HOST` and
`CASSANDRA_PORT`.

## Example first

```bash [shell]
zig fmt --check build.zig build.zig.zon src examples
zig build test
zig build test -Doptimize=ReleaseSafe
cd examples/cassandra-basic && zig build
cd ../.. && bun install --frozen-lockfile && bun run docs:build
```

## Trade-offs and limits

There is no coverage, benchmark or cross-target job by default. The TLS and
live tests are opt-in; CI does not start a Cassandra service.

> [!WARNING]
> Two gotchas: the stock 4.1 yaml has a second `client_encryption_options`
> block that silently disables TLS, and the official entrypoint edits the yaml
> in place. The fixture has one client block and bakes it into the image.

> [!NOTE]
> Native TLS uses OpenSSL, not `std.crypto.tls`. Cassandra's JVM drops the
> post-handshake CQL records from Zig's native TLS client. The stunnel bridge is
> optional and is not part of the verified default path.

## See also

- [Architecture](./architecture.md)
- [API reference](./api.md)
- [Documentation hub](./README.md)
