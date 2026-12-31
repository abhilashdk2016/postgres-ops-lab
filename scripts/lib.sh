# Shared helpers; source this file from the other scripts.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# sql <service> [psql args...]
sql() {
    local service=$1
    shift
    docker compose exec -T "$service" psql -U postgres -d shop -v ON_ERROR_STOP=1 "$@"
}

backrest() {
    docker compose exec -T -u postgres primary pgbackrest --stanza=lab "$@"
}

step() {
    printf '\n=== %s ===\n' "$*"
}
