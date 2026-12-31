#!/bin/bash
set -euo pipefail

# Plain-text passwords are acceptable only because this is a local lab.
cat > /tmp/userlist.txt <<EOF
"postgres" "${POSTGRES_PASSWORD}"
EOF

cat > /tmp/pgbouncer.ini <<EOF
[databases]
shop = host=${DB_HOST} port=5432 dbname=shop

[pgbouncer]
listen_addr = 0.0.0.0
listen_port = 6432
auth_type = scram-sha-256
auth_file = /tmp/userlist.txt
admin_users = postgres
pool_mode = transaction
default_pool_size = 10
max_client_conn = 200
query_wait_timeout = 30
EOF

exec pgbouncer /tmp/pgbouncer.ini
