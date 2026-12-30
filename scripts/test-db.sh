#!/usr/bin/env bash
# =============================================================================
# test-db.sh - the same database test CI runs (.github/workflows/database.yml),
# on a Postgres you already have running. Use it before opening a PR.
#
#   1. drops and recreates a throwaway database (default: lotdaze_test)
#   2. supabase/tests/ci_bootstrap.sql   (Supabase stand-ins: roles, auth.uid, storage, pg_net, vault)
#   3. every supabase/migrations/*.sql, in order
#   4. supabase/tests/scenario_test.sql  (ends with ALL SCENARIO CHECKS PASSED)
#
# Connection comes from the usual libpq variables (PGHOST, PGPORT, PGUSER, PGPASSWORD).
# Needs psql, createdb and dropdb. CI uses Postgres 17 (Supabase's version); 16 also works.
#
# Usage:  scripts/test-db.sh [database]        Exit 0 = everything passed.
#
# Afterwards the database is left in place, with every migration applied, so you can
# point other tools at it:
#   PGDATABASE=lotdaze_test python3 scripts/schema-docs/build.py
#   apps/web/scripts/gen-types.sh "postgresql://$PGUSER@$PGHOST:$PGPORT/lotdaze_test"
#
# No Postgres yet (Linux)? A private one for this shell, nothing installed system-wide:
#   initdb -D /tmp/pg -U postgres --auth=trust && pg_ctl -D /tmp/pg -o "-p 5499 -k /tmp" -l /tmp/pg.log start
#   export PGHOST=127.0.0.1 PGPORT=5499 PGUSER=postgres
# (initdb and pg_ctl live in /usr/lib/postgresql/<version>/bin on Debian/Ubuntu.)
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

DB="${1:-lotdaze_test}"
export PGHOST="${PGHOST:-localhost}" PGPORT="${PGPORT:-5432}" PGUSER="${PGUSER:-postgres}"
PSQL=(psql -X -q -v ON_ERROR_STOP=1 -d "$DB")

dropdb --if-exists "$DB" >/dev/null 2>&1 || true
createdb "$DB"

echo "==> Supabase stand-ins"
"${PSQL[@]}" -f supabase/tests/ci_bootstrap.sql > /dev/null

for m in $(ls supabase/migrations/*.sql | sort); do
  echo "==> apply $(basename "$m")"
  "${PSQL[@]}" -f "$m" > /dev/null
done

echo "==> scenario test"
# Each passing check prints a "NOTICE:  pass: ..." line; they're counted, not shown (VERBOSE=1 shows them).
# A failing check stops the run with an ERROR, which always shows.
out="$(mktemp)"
trap 'rm -f "$out"' EXIT
"${PSQL[@]}" -f supabase/tests/scenario_test.sql > "$out" 2>&1 || { cat "$out"; exit 1; }
if [ "${VERBOSE:-0}" = 1 ]; then cat "$out"; else grep -v 'NOTICE:  pass:' "$out" | grep -v '^(1 row)$' | grep -v '^$' || true; fi
echo "$(grep -c 'NOTICE:  pass:' "$out") checks passed"
