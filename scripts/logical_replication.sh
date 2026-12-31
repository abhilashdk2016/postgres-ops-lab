#!/bin/bash
# Logical replication of one table from the primary to a writable subscriber.
source "$(dirname "$0")/lib.sh"

cleanup() {
    step "Clean up"
    # Dropping the subscription also drops its slot on the primary. A leftover
    # slot would make the primary keep WAL.
    sql subscriber -c "DROP SUBSCRIPTION IF EXISTS shop_sub;" || true
    sql primary -q <<'SQL' || true
SELECT pg_drop_replication_slot(slot_name) FROM pg_replication_slots
WHERE slot_name = 'shop_sub' AND NOT active;
DROP PUBLICATION IF EXISTS shop_pub;
DELETE FROM customers WHERE name LIKE 'Logical Demo%';
ALTER TABLE customers DROP COLUMN IF EXISTS phone;
SQL
    docker compose --profile logical rm -sfv subscriber
}

# wait_for <query on subscriber> <expected output>
wait_for() {
    local attempt
    for attempt in $(seq 1 60); do
        [ "$(sql subscriber -Atc "$1")" = "$2" ] && return 0
        sleep 1
    done
    echo "Timed out waiting for: $1" >&2
    return 1
}

if [ "$(sql primary -Atc 'SHOW wal_level;')" != "logical" ]; then
    echo "wal_level is not logical. Run: docker compose up -d --wait primary" >&2
    exit 1
fi

trap cleanup EXIT

step "Start an empty subscriber"
docker compose --profile logical rm -sfv subscriber >/dev/null 2>&1
docker compose up -d --wait subscriber

step "Copy the table definition (logical replication does not copy schema)"
docker compose exec -T primary pg_dump -U postgres --schema-only --no-privileges -t public.customers shop |
    sql subscriber -q >/dev/null

step "Publish one table on the primary"
sql primary <<'SQL'
GRANT SELECT ON customers TO replicator;
CREATE PUBLICATION shop_pub FOR TABLE customers;
SQL

step "Subscribe, which also copies the existing rows"
sql subscriber -c "CREATE SUBSCRIPTION shop_sub
    CONNECTION 'host=primary dbname=shop user=replicator password=lab_repl_password'
    PUBLICATION shop_pub;"
wait_for "SELECT count(*) FROM pg_subscription_rel WHERE srsubstate <> 'r';" 0
sql subscriber -c "SELECT count(*) AS copied_rows FROM customers;"

step "Insert, update and delete are replicated"
sql primary -c "INSERT INTO customers (name, city)
    VALUES ('Logical Demo A', 'Mysuru'), ('Logical Demo B', 'Mysuru');"
sql primary -c "UPDATE customers SET city = 'Hubli' WHERE name = 'Logical Demo A';"
sql primary -c "DELETE FROM customers WHERE name = 'Logical Demo B';"
wait_for "SELECT string_agg(name || ':' || city, ',') FROM customers
    WHERE name LIKE 'Logical Demo%';" "Logical Demo A:Hubli"
sql subscriber -c "SELECT name, city FROM customers WHERE name LIKE 'Logical Demo%';"

step "The subscriber accepts its own writes"
sql subscriber -c "INSERT INTO customers (id, name, city) OVERRIDING SYSTEM VALUE
    VALUES (1000000, 'Logical Demo local', 'Mangalore');"

step "DDL is not replicated: add a column on the primary only"
sql primary -c "ALTER TABLE customers ADD COLUMN phone text;"
sql primary -c "INSERT INTO customers (name, city, phone)
    VALUES ('Logical Demo C', 'Mysuru', '000');"
sleep 3
docker compose logs subscriber 2>&1 | grep 'missing replicated column' | tail -n 1
sql primary -c "SELECT slot_name, active,
    pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), confirmed_flush_lsn)) AS behind
    FROM pg_replication_slots WHERE slot_name = 'shop_sub';"

step "Fix: add the column on the subscriber, and replication resumes"
sql subscriber -c "ALTER TABLE customers ADD COLUMN phone text;"
wait_for "SELECT count(*) FROM customers WHERE name = 'Logical Demo C';" 1
sql subscriber -c "SELECT name, city, phone FROM customers
    WHERE name LIKE 'Logical Demo%' ORDER BY name;"
