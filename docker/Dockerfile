FROM postgres:16-bookworm

RUN apt-get update \
    && apt-get install -y --no-install-recommends pgbackrest pgbouncer \
    && rm -rf /var/lib/apt/lists/*

COPY pgbackrest.conf /etc/pgbackrest.conf
COPY init-primary.sh /docker-entrypoint-initdb.d/10-init-primary.sh
COPY replica-entrypoint.sh pgbouncer-entrypoint.sh /usr/local/bin/

RUN chmod +x /usr/local/bin/replica-entrypoint.sh /usr/local/bin/pgbouncer-entrypoint.sh
