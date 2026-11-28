#!/usr/bin/env bash
# Regenerate src/lib/database.types.ts from the migrations, so the app's types always match the DB.
# Needs a throwaway Postgres you can reach over TCP (local install or Docker), e.g.:
#   createdb lotdaze_types && ./scripts/gen-types.sh postgresql://postgres@127.0.0.1:5432/lotdaze_types
# It applies ci_bootstrap.sql + every migration to that database, then runs the Supabase CLI.
set -euo pipefail
DB_URL="${1:?usage: gen-types.sh <postgres-url-of-an-EMPTY-database>}"
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
psql "$DB_URL" -v ON_ERROR_STOP=1 -q -f "$ROOT/supabase/tests/ci_bootstrap.sql"
for f in "$ROOT"/supabase/migrations/*.sql; do psql "$DB_URL" -v ON_ERROR_STOP=1 -q -f "$f"; done
npx --yes supabase@latest gen types typescript --remote="$DB_URL" --schema public > "$(dirname "$0")/../src/lib/database.types.ts"
echo "Wrote src/lib/database.types.ts"
