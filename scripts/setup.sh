#!/bin/bash
source "$(dirname "$0")/lib.sh"

step "Build and start primary, replica and PgBouncer"
docker compose build primary
docker compose up -d --wait primary replica pgbouncer

step "Load sample data"
sql primary -q < sql/01_schema_and_seed.sql

step "Create the pgBackRest stanza, verify archiving, take a full backup"
backrest stanza-create
backrest check
backrest --type=full backup

step "Ready"
docker compose ps
