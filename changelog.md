# Changelog

> [!NOTE]
> This is the timeline: what shipped, and how it was verified. Current behavior
> lives in [`docs/`](docs/README.md) (published as cassandra). When this
> file and `docs/` disagree, trust `docs/`.

## 2026 — Initial scaffold

- Created the Zig 0.17.0 package: `build.zig`, `build.zig.zon`, `src/root.zig`, `src/main.zig`.
- Added the minimal Makefile targets, commented config template, and docs sync script.
- Added the CI pipeline: fmt check, Debug and ReleaseSafe tests, example builds, frozen-lockfile docs build, and gated Pages deploy.
- Verified with `zig fmt --check`, brace and catch audits, `zig build test` in Debug and ReleaseSafe, example builds, and `bun run docs:build`.

## 0.1.0 — Cassandra driver port

- Ported zero's Cassandra CQL v4 client into a standalone `cassandra` module.
  - `src/cassandra_client.zig`: STARTUP/AUTH, QUERY, frame codec, result parsing,
    JSON output, contact-point retries, bounded reads and caller-supplied `std.Io`.
  - `src/cassandra.zig`: allocator-based `get`/`put`/`delete`/`query` facade.
  - `src/tls/openssl.zig` and `openssl.h`: system OpenSSL TLS from zero's port.
  - `build/common.zig`: `translate_c` module and `ssl`/`crypto` linking.
- Replaced zero's `Context`, global reactor and constants with options: `Options`
  owns `io`, retry budget and backoff; `Connection.init` copies all config strings.
- Added offline codec/result/JSON tests and gated live, native-TLS and stunnel
  round-trip tests.
- Reused the verified `zero-extended/cassandra-tls` config in
  `testing/cassandra-tls/`. Certs are generated locally with `mkcert` and
  `openssl pkcs12` by `run.sh`, not committed; the Dockerfile bakes the config,
  stores and root CA into the Cassandra image. Stunnel stays optional.
- Rewrote README, docs and the example against the real API.
- Verified with `zig fmt --check`, `zig build test` in Debug and ReleaseSafe,
  the example build and run, and `bun run docs:build`.
- Native TLS was verified against a pod with no stunnel container; the bridge
  remains an opt-in path for plaintext callers.

## Unreleased

- Nothing recorded yet. Add an entry here when a change ships, and note how it was verified.
