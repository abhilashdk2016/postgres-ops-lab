# Troubleshooting

Open a SQL shell first:

```bash
docker compose exec primary psql -U postgres -d shop
```

## Replica is lagging

Run on the primary:

```sql
SELECT application_name, state,
       pg_wal_lsn_diff(pg_current_wal_lsn(), sent_lsn)   AS not_sent,
       pg_wal_lsn_diff(sent_lsn, replay_lsn)             AS not_replayed,
       replay_lag
FROM pg_stat_replication;
```

- No row: the replica is disconnected. Check `docker compose logs replica`.
- Large `not_sent`: look at the network or the primary's load.
- Large `not_replayed`: look at replica I/O, long queries on the replica, or
  paused replay (`SELECT pg_is_wal_replay_paused();` on the replica).

## Logical replication has stopped

```bash
docker compose logs subscriber | grep ERROR
```

On the subscriber, `SELECT * FROM pg_stat_subscription;` shows whether a worker
is running. Common causes are a schema difference, a duplicate key from a local
write, or missing permissions. While it is stopped, its slot makes the primary
keep WAL. The drill removes its subscriber on exit, so to investigate, comment
out `trap cleanup EXIT` in `scripts/logical_replication.sh`.

## WAL is filling the primary's disk

```sql
SELECT slot_name, active, wal_status,
       pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn)) AS retained
FROM pg_replication_slots;

SELECT last_archived_wal, last_failed_wal, last_failed_time, failed_count
FROM pg_stat_archiver;
```

A fresh lab shows a non-zero `failed_count`: archiving fails until `setup.sh`
creates the pgBackRest stanza. It is a current problem only if the count keeps
rising or `last_failed_time` is recent.

An inactive slot or a failing `archive_command` makes PostgreSQL keep WAL.
Fix the consumer or the archive. Drop a slot with
`SELECT pg_drop_replication_slot('name');` only if its replica is gone for good.
This lab caps slot retention at 1 GB; a replica that falls further behind can
lose its slot and need rebuilding. Never delete files from `pg_wal` by hand.

## Too many connections, or clients are waiting

```sql
SELECT state, wait_event_type, count(*)
FROM pg_stat_activity WHERE backend_type = 'client backend'
GROUP BY 1, 2 ORDER BY 3 DESC;
```

Check the pool:

```bash
docker compose exec -e PGPASSWORD=lab_password primary \
  psql -h pgbouncer -p 6432 -U postgres -d pgbouncer -c 'SHOW POOLS;'
```

`cl_waiting` above zero with a rising `maxwait` means the pool is saturated.
Look for slow queries and `idle in transaction` sessions before raising
`default_pool_size`.

## Backup or archiving fails

```bash
docker compose exec -u postgres primary pgbackrest --stanza=lab --log-level-console=info check
docker compose exec -u postgres primary pgbackrest --stanza=lab info
docker compose logs primary | grep -i -E 'archive|error'
```

Common causes: the stanza was not created, repository permissions, a full disk,
or `archive_command` using a different stanza name.

## Point-in-time recovery stops or gives the wrong data

- The target must be after the end of the backup being restored.
- Include the time zone in the target time.
- The WAL covering the target must be archived. `pg_switch_wal()` closes the
  current segment.
- Restore into a separate directory and keep archiving off there.
- Verify the data before copying anything back.

## A query is slow

```sql
EXPLAIN (ANALYZE, BUFFERS) SELECT ...;
```

`ANALYZE` really runs the statement, so wrap writes in `BEGIN; ... ROLLBACK;`.
Check for large sequential scans, estimates far from actual row counts (run
`ANALYZE table_name`), sorts spilling to disk, and lock waits:

```sql
SELECT pid, pg_blocking_pids(pid) AS blocked_by, left(query, 80) AS query
FROM pg_stat_activity WHERE cardinality(pg_blocking_pids(pid)) > 0;
```

## Setup fails

- `registry-1.docker.io` lookup error: a network or DNS problem. Retry
  `docker pull postgres:16-bookworm`.
- Port already in use: the lab uses 55432, 55433, 55434, 55435 and 56432.
- Leftover state from an earlier run or a failover: run `./scripts/reset.sh`,
  then `./scripts/setup.sh`.
