# SQL style — Lucas's NPB T-SQL style guide, adapted for Postgres

**All new SQL follows this** — migrations, tests, snippets for the SQL Editor, examples in docs.
Source: [T-SQL Style Guide](https://narlaq.github.io/projects/tsql-style-guide.html) (written for SQL
Server at Northpointe Bank). Migrations 001–019 were written before this rule and restyled to it on
2026-11-29 (formatting only, proven identical; see "Restyling deployed migrations" below).

| Rule | T-SQL original | In Postgres |
|---|---|---|
| Keywords | UPPERCASE | Same. Types too: `TEXT`, `UUID`, `BOOLEAN`, `TIMESTAMPTZ` |
| Names | Every identifier in `[brackets]` | Every schema, table, column and alias in `"double quotes"`. Our names are lower_snake, so `"rider"."handle"` is exact. Built-in functions stay bare: `COUNT(*)`, `LOWER(...)`, `NOW()` |
| Layout | Clause keywords at column 0, 4 spaces | Same, including `RETURNING`, `ON CONFLICT … DO UPDATE` / `SET` |
| Commas | Leading | Same (also in `INSERT` column lists and function parameters) |
| Aliases | No `AS`; tables use full names or roles | Same. Postgres allows it; quote the alias: `COUNT(*) "Trips"` |
| WHERE | Leading AND/OR; grouped conditions in parentheses on their own lines | Same |
| CASE | One WHEN per line; alias on END | Same |
| CTEs | Bracketed name, body between parentheses at column 0, leading comma for more | Same with quotes: `WITH "Grantor" AS` |
| Casts | `CAST ( x AS DATE )` with inner spaces (also CONVERT, ISNULL, COALESCE, NULLIF, TRY_CAST) | Same — **no `::` shorthand**. `COALESCE ( a, b )`, `NULLIF ( a, b )` |
| Semicolons | Every statement | Same |
| Procedures | `SET NOCOUNT ON; SET XACT_ABORT ON;` first | Not needed: a Postgres function is all-or-nothing already. Hand-run scripts in the SQL Editor go in `BEGIN; … COMMIT;`. **Never put `BEGIN`/`COMMIT` in a migration file**: the deploy already wraps each migration in one transaction, and an extra `COMMIT` breaks that. |
| Variables | `@variables` are never bracketed | PL/pgSQL variables and parameters stay bare, like `@variables`: `p_event`, `v_count`, `me`, `NEW`, `OLD`, `TG_OP`. Their fields are columns, so those are quoted: `NEW."updated_at"`, `e."status"`. Parameter names are part of the API (the app passes them by name), so they never change |
| Naming | `usp`/`fn` prefixes, Dim/Fact, schemas by layer | `fn_` for functions (`fn_tr_` triggers), `vw_` views, `p_` policies, `tr_` triggers. Schemas: `public` (API), `private` (helpers), `pbs` (Proper BoltStack) |

Postgres has no `TOP` (use `LIMIT`), joins strings with `||`, and uses `ILIKE` for case-insensitive
matching. Joins are always written out (`INNER JOIN … ON …`), never `USING`.

```sql
SELECT
    "rider"."handle" "Handle"
    , COUNT(*) "Events Hosted"
FROM
    "public"."event"
    INNER JOIN "public"."rider" ON "event"."host_rider_id" = "rider"."rider_id"
WHERE
    "event"."status" = 'completed'
    AND
    (
        "event"."visibility" = 'public'
        OR "event"."visibility" = 'friends'
    )
GROUP BY
    "rider"."handle"
ORDER BY
    "Events Hosted" DESC;
```

## Restyling deployed migrations

Deployed migrations are never changed in meaning. Changing only their *formatting* is safe because
Supabase records which migration versions (the timestamp in the file name) have run, and never re-runs
them: production runs nothing. Fresh databases (CI, a new project) build from the restyled files, so
those files must build exactly the same database. That is proven, not eyeballed:

```bash
# Build a database from each folder and compare everything (needs local Postgres + pip install "pglast>=6,<7")
python3 supabase/tests/sql_equivalence.py <folder with the old files> supabase/migrations
```

It compares the full schema dump (tables, columns, constraints, indexes, grants, triggers, comments,
function headers), every view, policy and function body as a Postgres parse tree (so quoting, keyword
case, `::` vs `CAST`, comments and layout don't count, but any change in logic does), and all seeded
data. Table aliases are matched by the table they stand for, so `FROM rider r` → `FROM "rider"` is
fine while pointing a column at the wrong table is caught. Then the scenario test must still pass.

A deployed migration never runs again, so restyling its file doesn't change the function text stored
in the live database. Migration 020 does that once: it re-creates every function (`CREATE OR REPLACE`,
same headers) with its restyled body, so the dashboard shows the same code as the repo.

Two things a restyle must leave alone inside function bodies, because they change the parse tree:
adding or removing a qualifier (`"handle"` stays unqualified if it was; `"rider"."handle"` stays
qualified) and adding a schema to a name. New code should qualify columns whenever more than one
table is in play.

