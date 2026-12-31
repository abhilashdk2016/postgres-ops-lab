#!/bin/bash
source "$(dirname "$0")/lib.sh"

step "Primary: connected standbys and replay lag"
sql primary -c "SELECT application_name, state, sync_state,
       pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn) AS lag_bytes
FROM pg_stat_replication;"

step "Primary: replication slot"
sql primary -c "SELECT slot_name, active, wal_status,
       pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn)) AS retained_wal
FROM pg_replication_slots;"

step "Write on the primary, read on the replica"
sql primary -c "INSERT INTO customers (name, city) VALUES ('Replication Test', 'Bangalore');"
sleep 1
sql replica -c "SELECT pg_is_in_recovery() AS is_replica,
       (SELECT count(*) FROM customers WHERE name = 'Replication Test') AS rows_seen;"

step "Writes on the replica must fail"
sql replica -c "DELETE FROM customers;" || echo "(expected: the replica is read-only)"

step "Create lag by pausing replay, then resume"
sql replica -c "SELECT pg_wal_replay_pause();"
sql primary -c "UPDATE orders SET status = status WHERE id <= 20000;"
sleep 2
sql primary -c "SELECT pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn))
       AS lag_while_paused FROM pg_stat_replication;"
sql replica -c "SELECT pg_wal_replay_resume();"
sleep 3
sql primary -c "SELECT pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn))
       AS lag_after_resume FROM pg_stat_replication;"
