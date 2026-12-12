#!/usr/bin/env bash
# Runs the database security tests.
#
#   DATABASE_URL=postgres://...  scripts/db/test.sh          # against Supabase (local or CI)
#   DATABASE_URL=postgres://...  scripts/db/test.sh --plain  # against plain Postgres (adds a Supabase stub)
#
# With --plain, a scratch database is created, the stub and all migrations are
# applied, then the tests run. Without it, migrations are assumed applied.
set -euo pipefail
cd "$(dirname "$0")/../.."

: "${DATABASE_URL:?Set DATABASE_URL}"
PSQL=(psql -X -v ON_ERROR_STOP=1 -q)

if [[ "${1:-}" == "--plain" ]]; then
  DB="silkboard_test_$$"
  "${PSQL[@]}" "$DATABASE_URL" -c "create database $DB"
  trap '"${PSQL[@]}" "$DATABASE_URL" -c "drop database if exists $DB" >/dev/null' EXIT
  BASE="${DATABASE_URL%%\?*}"
  QUERY="${DATABASE_URL#"$BASE"}"
  TARGET="${BASE%/*}/$DB$QUERY"
  "${PSQL[@]}" "$TARGET" -f scripts/db/local-supabase-stub.sql
  for f in supabase/migrations/*.sql; do
    "${PSQL[@]}" "$TARGET" -f "$f"
  done
else
  TARGET="$DATABASE_URL"
fi

for t in supabase/tests/*.test.sql; do
  echo "Running $t"
  "${PSQL[@]}" "$TARGET" -f "$t"
done
echo "All database tests passed."
