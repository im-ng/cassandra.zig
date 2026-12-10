FROM docker.io/library/cassandra:4.1

# The server needs its keystore/truststore. The root CA is copied in as well so
# `cqlsh --ssl` inside the container can verify the server cert without a mount.
COPY cassandra.yaml /etc/cassandra/cassandra.yaml
COPY certs/ /etc/cassandra/certs/

# The entrypoint rewrites cassandra.yaml in place; the cassandra user must own it.
RUN chown -R cassandra:cassandra /etc/cassandra
