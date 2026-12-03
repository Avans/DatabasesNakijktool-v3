#!/usr/bin/env bash
#
# Load a full mysqldump (all eight databases, submissions included) into the
# TiDB cluster from .env, through tidb-compat.sed.
#
#   ./scripts/import-dump.sh backup.sql
#
# Use this to restore a backup or to move from another MySQL server. Make one
# from any MySQL-compatible server with:
#
#   mysqldump --single-transaction --set-gtid-purged=OFF --no-tablespaces \
#     --databases databaas fun4all muziekscholen outerspace \
#                 studentactiviteiten muziekstukken ruimtereis employees > backup.sql
#
# The dump drops and recreates every table it contains, so whatever is in those
# tables now is replaced. To start from the v2 dumps instead, use
# load-database.sh.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
V3_DIR="$(dirname "$SCRIPT_DIR")"

if [ $# -ne 1 ] || [ ! -f "$1" ]; then
  echo "Usage: $0 <dump.sql>" >&2
  exit 1
fi
DUMP="$1"

if [ -f "$V3_DIR/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  source "$V3_DIR/.env"
  set +a
else
  echo "ERROR: $V3_DIR/.env not found." >&2
  exit 1
fi

for var in DB_HOST DB_PORT DB_USER DB_PASSWORD; do
  if [ -z "${!var:-}" ]; then
    echo "ERROR: $var is not set in .env" >&2
    exit 1
  fi
done

# shellcheck source=scripts/ssl-args.sh
source "$SCRIPT_DIR/ssl-args.sh"

echo "Loading $(basename "$DUMP") into $DB_HOST:$DB_PORT ..."
sed -E -f "$SCRIPT_DIR/tidb-compat.sed" "$DUMP" | MYSQL_PWD="$DB_PASSWORD" mysql \
  --host="$DB_HOST" \
  --port="$DB_PORT" \
  --user="$DB_USER" \
  "${SSL_ARGS[@]}" \
  --default-character-set=utf8mb4

echo "Done. Check the reference queries with: npm run verify-assignments"
