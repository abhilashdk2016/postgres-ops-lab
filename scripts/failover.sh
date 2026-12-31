#!/bin/bash
# Manual failover drill. Run scripts/reset.sh and scripts/setup.sh afterwards.
source "$(dirname "$0")/lib.sh"

step "Confirm the replica has caught up"
sql primary -c "SELECT application_name,
       pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn) AS lag_bytes
FROM pg_stat_replication;"

step "Stop the primary (it must stay down to avoid split-brain)"
docker compose stop primary

step "Promote the replica"
sql replica -c "SELECT pg_promote();"

step "Point PgBouncer at the new primary"
DB_HOST=replica docker compose up -d --no-deps --force-recreate --wait pgbouncer

step "Write through PgBouncer"
docker compose exec -T -e PGPASSWORD=lab_password replica \
    psql -h pgbouncer -p 6432 -U postgres -d shop -v ON_ERROR_STOP=1 \
    -c "INSERT INTO customers (name, city) VALUES ('After Failover', 'Mysuru')
        RETURNING id, name;" \
    -c "SELECT pg_is_in_recovery() AS still_replica;"
