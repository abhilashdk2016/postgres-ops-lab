#!/bin/bash
# Drop a table "by accident", then recover it using a side instance.
source "$(dirname "$0")/lib.sh"

docker compose --profile restore rm -sf restore >/dev/null 2>&1
docker volume rm pglab_restore-data >/dev/null 2>&1 || true

step "Take an incremental backup"
backrest --type=incr backup

step "Create data after the backup, so recovery must replay WAL"
sql primary -q <<'SQL'
DROP TABLE IF EXISTS payments;
CREATE TABLE payments (id int PRIMARY KEY, amount numeric NOT NULL);
INSERT INTO payments SELECT g, g * 10 FROM generate_series(1, 1000) g;
SQL

sleep 2
TARGET=$(sql primary -Atc "SELECT clock_timestamp();")
echo "Recovery target: $TARGET"
sleep 2

step "The accident"
sql primary -c "DROP TABLE payments;"
# Close the current WAL segment so that it is archived.
sql primary -Atc "SELECT pg_switch_wal();"
backrest check

step "Restore to the point just before the accident"
docker compose run --rm --no-deps -T -u postgres restore \
    pgbackrest --stanza=lab --type=time "--target=$TARGET" --target-action=promote restore
docker compose up -d --wait restore

step "Verify"
# The server accepts read-only connections before it finishes promoting.
until [ "$(sql restore -Atc 'SELECT pg_is_in_recovery();')" = "f" ]; do sleep 1; done
sql restore -c "SELECT count(*) AS recovered_rows, sum(amount) AS total FROM payments;"
sql primary -c "SELECT to_regclass('public.payments') AS table_on_primary;"

step "Copy the recovered table back to the primary"
docker compose exec -T restore pg_dump -U postgres -t public.payments shop | sql primary -q
sql primary -c "SELECT count(*) AS rows_back_on_primary FROM payments;"

docker compose --profile restore rm -sf restore
