#!/bin/bash
# Deletes all lab containers and data, including backups.
source "$(dirname "$0")/lib.sh"

docker compose --profile restore --profile logical down -v
