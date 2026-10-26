#!/usr/bin/env bash
# Rebuild a scratch local database from the stub + every migration, then run the SQL tests.
# Needs a local Postgres 16 (`service postgresql start`). Usage: supabase/tests/run.sh [dbname]
set -euo pipefail
cd "$(dirname "$0")/../.."
DB="${1:-portal_test}"
PSQL=(psql -X -q -v ON_ERROR_STOP=1 -d "$DB")
export PGHOST="${PGHOST:-localhost}" PGUSER="${PGUSER:-postgres}" PGPASSWORD="${PGPASSWORD:-postgres}"

dropdb --if-exists "$DB"
createdb "$DB"
"${PSQL[@]}" -f supabase/tests/00_local_stub.sql
for f in supabase/migrations/*.sql; do "${PSQL[@]}" -f "$f"; done
for f in supabase/tests/*.sql; do
  case "$f" in */00_local_stub.sql) continue ;; esac
  echo "== $f"
  "${PSQL[@]}" -f "$f"
done
echo "All SQL tests passed. Types: npx supabase gen types typescript --db-url postgresql://$PGUSER:$PGPASSWORD@$PGHOST:5432/$DB --schema portal"
