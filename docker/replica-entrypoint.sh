#!/bin/bash
# Clone the primary on first start, then run as a streaming (hot) standby.
set -euo pipefail

if [ ! -s "$PGDATA/PG_VERSION" ]; then
    # -R writes standby.signal and primary_conninfo; -S uses the replication slot.
    PGPASSWORD="$REPLICATION_PASSWORD" pg_basebackup \
        -h primary -U replicator -D "$PGDATA" -R -X stream -S replica1 -P
    chmod 700 "$PGDATA"
fi

exec postgres "$@"
