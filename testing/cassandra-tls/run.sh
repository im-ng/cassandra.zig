#!/usr/bin/env bash
# Bring up Cassandra 4.1 with native client TLS (port 9042).
# With --stunnel, also start a TLS-terminating bridge on port 9043.
#
# Certs are generated outside the repository, in $WORK/certs. The mkcert CA is
# read from `mkcert -CAROOT` and copied only into the transient build context
# and the image, so nothing crypto-related is stored in this project.
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="${TMPDIR:-/tmp}/cassandra-tls"
CTX="$WORK/context"
IMAGE="cassandra-tls:4.1"
POD="cassandra-tls"
PW="changeit"
WITH_STUNNEL=0
if [ "${1:-}" = "--stunnel" ]; then
  WITH_STUNNEL=1
fi

for tool in podman mkcert openssl; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "run.sh: $tool is required" >&2
    exit 1
  fi
done

if [ ! -f "$(mkcert -CAROOT)/rootCA.pem" ]; then
  mkcert -install
fi

# ---- Generate certs in a transient context, never in the repository -------
rm -rf "$CTX"
mkdir -p "$CTX/certs"
cp "$DIR/Dockerfile" "$DIR/cassandra.yaml" "$CTX/"
cp "$(mkcert -CAROOT)/rootCA.pem" "$CTX/certs/rootCA.pem"

echo "Generating Cassandra server cert with mkcert in $CTX/certs..."
mkcert -ecdsa \
  -cert-file "$CTX/certs/cassandra.pem" \
  -key-file "$CTX/certs/cassandra-key.pem" \
  localhost 127.0.0.1 ::1 cassandra

# Cassandra 4.x reads PKCS12 natively (store_type: PKCS12).
openssl pkcs12 -export \
  -in "$CTX/certs/cassandra.pem" -inkey "$CTX/certs/cassandra-key.pem" \
  -certfile "$CTX/certs/rootCA.pem" -name cassandra \
  -out "$CTX/certs/cassandra.keystore.p12" -passout pass:"$PW"
openssl pkcs12 -export -nokeys -in "$CTX/certs/rootCA.pem" -name cacert \
  -out "$CTX/certs/cassandra.truststore.p12" -passout pass:"$PW"

# Old script versions used different pod/container names; clear those too.
podman pod rm -f "$POD" nosql-cassandra-tls 2>/dev/null || true
podman rm -f cassandra cassandra-tls-bridge 2>/dev/null || true
if [ "$WITH_STUNNEL" -eq 1 ]; then
  podman pod create --name "$POD" -p 9042:9042 -p 9043:9043
else
  podman pod create --name "$POD" -p 9042:9042
fi

echo "Building $IMAGE from the transient context..."
podman build -t "$IMAGE" "$CTX"

echo "Starting Cassandra..."
podman run -d --pod "$POD" --name cassandra \
  -e MAX_HEAP_SIZE=700M -e HEAP_NEWSIZE=200M \
  -e CASSANDRA_CLUSTER_NAME=cassandratest -e CASSANDRA_DC=dc1 -e CASSANDRA_RACK=rack1 \
  "$IMAGE"

if [ "$WITH_STUNNEL" -eq 1 ]; then
  echo "Starting stunnel bridge (plaintext 9043 -> TLS 9042)..."
  podman run -d --pod "$POD" --name cassandra-tls-bridge \
    -v "$CTX/certs:/certs:ro,Z" \
    -v "$DIR/stunnel.conf:/etc/stunnel/stunnel.conf:ro,Z" \
    docker.io/library/alpine:3.20 \
    sh -c 'apk add --no-cache stunnel >/dev/null 2>&1 && exec stunnel /etc/stunnel/stunnel.conf'
fi

echo "Waiting for the encrypted CQL listener..."
ready=0
for _ in $(seq 1 120); do
  if podman logs cassandra 2>&1 | grep -q "Starting listening for CQL clients"; then
    ready=1
    break
  fi
  if ! podman ps --filter name=cassandra --filter status=running -q | grep -q .; then
    echo "Cassandra exited:" >&2
    podman logs cassandra 2>&1 | tail -25 >&2
    exit 1
  fi
  sleep 10
done
if [ "$ready" -ne 1 ]; then
  echo "Cassandra did not become ready in time" >&2
  podman logs cassandra 2>&1 | tail -25 >&2
  exit 1
fi
podman logs cassandra 2>&1 | grep -i "listening for CQL"

echo
echo "== TLS client with CA validation (must succeed) =="
podman exec -e SSL_CERTFILE=/etc/cassandra/certs/rootCA.pem cassandra \
  cqlsh localhost 9042 --ssl -e "SELECT release_version FROM system.local;"

if [ "$WITH_STUNNEL" -eq 1 ]; then
  echo
  echo "== Bridge: plaintext -> TLS (must succeed) =="
  podman exec cassandra cqlsh localhost 9043 -e "SELECT release_version FROM system.local;"
fi

echo
echo "Pod is up. From the project root run (mkcert CA used in place):"
echo "  CASSANDRA_TLS_CA_PATH=\"\$(mkcert -CAROOT)/rootCA.pem\" CASSANDRA_TLS_TEST=1 zig build test"
if [ "$WITH_STUNNEL" -eq 1 ]; then
  echo "  CASSANDRA_STUNNEL_TEST=1 zig build test"
fi
echo
echo "Stop with: podman pod rm -f $POD"
