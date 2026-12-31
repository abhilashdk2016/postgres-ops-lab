#!/bin/bash
# Compare a new connection per transaction (-C): direct versus PgBouncer.
source "$(dirname "$0")/lib.sh"

bench() {
    docker compose exec -T -e PGPASSWORD=lab_password primary sh -c \
        "echo 'SELECT name FROM customers WHERE id = 1;' > /tmp/q.sql &&
         pgbench -n -C -c 50 -j 4 -T 10 -f /tmp/q.sql -h $1 -p $2 -U postgres shop"
}

admin() {
    docker compose exec -T -e PGPASSWORD=lab_password primary \
        psql -h pgbouncer -p 6432 -U postgres -d pgbouncer -c "$1"
}

step "Direct to PostgreSQL"
bench primary 5432

step "Through PgBouncer"
bench pgbouncer 6432

burst() {
    docker compose exec -T -e PGPASSWORD=lab_password primary \
        pgbench -n -c 150 -j 4 -T 5 -f /tmp/q.sql -h "$1" -p "$2" -U postgres shop
}

step "150 clients, direct (max_connections is 100, so this should fail)"
burst primary 5432 2>&1 | tail -n 5 || echo "(expected: PostgreSQL ran out of connection slots)"

step "150 clients through PgBouncer"
burst pgbouncer 6432

step "Pool state"
admin "SHOW POOLS;"
admin "SHOW STATS;"
