# PostgreSQL Operations Lab

A local Docker lab for physical and logical replication, PgBouncer connection pooling,
pgBackRest backup and point-in-time recovery, failover, and SQL tuning.

> **Lab only.** Passwords are hard-coded, the backup repository is a local
> volume, and replication is unencrypted. Do not reuse this setup in production.

## Architecture

```
client ──> PgBouncer :56432 ──> primary :55432 ── WAL stream ──> replica :55433
                                   │
                                   └─ WAL archive + backups ──> pgBackRest repo
                                                                     │
                                          restore :55434  <──────────┘
                                          (only during the PITR drill)
```

PostgreSQL 16. Database `shop`, user `postgres`, password `lab_password`.
All ports listen on `127.0.0.1` only.

## Quick start

Requires Docker with Compose v2.

```bash
./scripts/setup.sh            # build, start, load data, take a full backup
PGPASSWORD=lab_password psql -h 127.0.0.1 -p 56432 -U postgres shop   # optional, needs psql
```

Run the drills in this order. Failover goes last because it changes the topology.

| Command | What it shows |
|---|---|
| `./scripts/replication.sh` | Standby status, replication slot, read-only replica, replay lag |
| `./scripts/logical_replication.sh` | Publish one table to a writable subscriber; a schema change breaks it |
| `./scripts/pool_test.sh` | Direct connections compared with PgBouncer |
| `./scripts/pitr_demo.sh` | Recover a dropped table |
| `./scripts/failover.sh` | Promote the replica and repoint PgBouncer |
| `./scripts/reset.sh` | Delete all lab containers and data, **including backups** |

SQL exercises:

```bash
docker compose exec -T primary psql -U postgres -d shop < sql/02_queries.sql
docker compose exec -T primary psql -U postgres -d shop < sql/03_tuning.sql
```

## Example results

These are from one run on a laptop. Your timings will differ.

### Replication

Pausing replay on the replica and updating 20,000 rows on the primary:

```
 lag_while_paused    7846 kB
 lag_after_resume    0 bytes
```

A write on the replica fails:

```
ERROR:  cannot execute DELETE in a read-only transaction
```

### Logical replication

The drill starts a separate subscriber on port 55435, publishes only
`customers`, and removes the subscriber, subscription and publication when it
finishes.

| | Physical (`replication.sh`) | Logical (`logical_replication.sh`) |
|---|---|---|
| Sends | WAL changes to data blocks | Row changes decoded from WAL |
| Scope | Whole cluster | Selected tables |
| Target writable | No | Yes |
| Schema changes | Replicated | Not replicated |
| Major versions | Must match | Can differ |

10,000 existing rows are copied first, then inserts, updates and deletes follow.
Adding a `phone` column on the primary alone stops replication:

```
ERROR:  logical replication target relation "public.customers" is missing replicated column: "phone"
```

Adding the column on the subscriber lets it catch up. Sequence values are not
replicated either, so plan for them before moving writes to a subscriber.
Logical slots are not carried to the physical replica on failover in
PostgreSQL 16.

### Connection pooling

150 clients against a server with `max_connections = 100`:

```
direct:     FATAL:  sorry, too many clients already
PgBouncer:  4047 transactions, 0 failed, about 1,700 TPS
```

With a new connection per transaction (`pgbench -C`, 50 clients), the gain was
much smaller: about 81 TPS direct and 100 TPS through PgBouncer. Clients still
have to authenticate to PgBouncer on every connection. The two tests use
different settings, so do not compare their TPS figures with each other.

PgBouncer runs in **transaction mode**, so a client can get a different server
connection for each transaction. Session-level state such as `SET`, `LISTEN`
and session advisory locks is not reliable in this mode.

### Point-in-time recovery

The drill takes an incremental backup, inserts 1,000 rows, notes the time and
drops the table. It then restores a **side instance** to that time and copies
only the lost table back, so the primary keeps running.

```
 recovered_rows |  total
           1000 | 5005000
 rows_back_on_primary    1000
```

This copy works for a standalone table. A table with foreign keys, views or
ongoing writes needs more planning.

### Query tuning

Latest 10 orders for one customer, from 200,000 orders:

| | Plan | Buffers | Execution time |
|---|---|---|---|
| Before | Parallel Seq Scan + Sort | 1550 | 87 ms |
| After index on `(customer_id, created_at)` | Index Scan | 16 | 0.14 ms |

## Failover: what it leaves behind

After `failover.sh`:

- the replica is now the primary and PgBouncer points to it;
- the old primary is stopped. **Do not start it again**: it would accept writes
  on a separate timeline (split-brain);
- running `docker compose up` without `DB_HOST=replica` can point PgBouncer back
  and start the old primary;
- the other drills assume the original topology.

Run `./scripts/reset.sh && ./scripts/setup.sh` to start again. A real system
would rebuild the old primary as a standby (`pg_rewind` or a new base backup)
and use fencing and a tool such as Patroni. This lab covers neither.

See [TROUBLESHOOTING.md](TROUBLESHOOTING.md) for diagnosis steps.
