# SQL style — Lucas's Postgres style guide

**All SQL follows this**: migrations, tests, snippets for the SQL Editor, examples in docs.
It started as Lucas's [T-SQL Style Guide](https://narlaq.github.io/projects/tsql-style-guide.html)
(written for SQL Server at Northpointe Bank) and was revised for Postgres on 2026-11-29: Postgres folds
unquoted names to lowercase, so lowercase snake_case names are written **without quotes**, the way
Postgres code normally reads. Migrations 001–020 were restyled to this (formatting only, proven
identical; see "Restyling deployed migrations" below).

## Rules

| Rule | How |
|---|---|
| Names | lowercase snake_case, **unquoted everywhere**: schemas, tables, columns, functions, CTEs, table aliases. `public.rider`, `rider.handle`, `WITH grantor AS`. Role aliases and CTEs too: `host_org`, `member_a`, `me` |
| Keywords | UPPERCASE, including types and built-in functions: `TEXT`, `UUID`, `TIMESTAMPTZ`, `COUNT(*)`, `LOWER(...)`, `NOW()` |
| Layout | Clause keywords at column 0, 4-space indent (also `RETURNING`, `ON CONFLICT … DO UPDATE` / `SET`) |
| Commas | Leading (also in `INSERT` column lists and function parameters) |
| Column aliases | **Always `AS`**: `COUNT(*) AS trips`. Quoted headers (`AS "Average Minutes"`) only for final report output a person reads, never in views or functions the app reads |
| Table aliases | No `AS`. Full table names, or a role when the same table appears twice (`rider host`, `org parent`). Never single letters |
| WHERE | Leading `AND` / `OR`; grouped conditions in parentheses on their own lines |
| CASE | One `WHEN` per line; the alias goes on `END` (`END AS relation`) |
| CTEs | `WITH name AS`, body between parentheses at column 0, leading comma before each extra CTE |
| Casts | `CAST ( x AS DATE )` with inner spaces, **never `::`**. Same spacing for `COALESCE ( a, b )` and `NULLIF ( a, b )` |
| Semicolons | On every statement |
| Transactions | A Postgres function is all-or-nothing already. Hand-run scripts in the SQL Editor go in `BEGIN; … COMMIT;`. **Never put `BEGIN`/`COMMIT` in a migration file**: the deploy already wraps each migration in one transaction, and an extra `COMMIT` breaks that |
| PL/pgSQL names | Parameters `p_…`, locals `v_…` (older functions also use short names like `me`, `e`, `c`). Fields are plain columns: `NEW.updated_at`, `e.status`. Parameter names are part of the API (the app passes them by name), so they never change |
| Naming | `fn_` functions (`fn_tr_` trigger functions), `vw_` views, `p_` policies, `tr_` triggers. Schemas: `public` (API), `private` (helpers), `pbs` (Proper BoltStack) |

## Types and patterns (new code)

Existing columns keep their types; these apply to new code.

| Use | Not | Why |
|---|---|---|
| `TEXT` + `CHECK (LENGTH(x) <= 120)` | `VARCHAR(n)`, `CHAR(n)` | Same storage; a CHECK is easy to change later and says what the rule is |
| `TIMESTAMPTZ` | `TIMESTAMP` | Stores the moment, shows it in any time zone |
| `GENERATED ALWAYS AS IDENTITY` or `UUID DEFAULT GEN_RANDOM_UUID()` | `SERIAL` | Identity is the standard; SERIAL is legacy |
| `NOT EXISTS (SELECT 1 …)` | `NOT IN (SELECT …)` | One NULL in the subquery makes `NOT IN` return no rows |
| `starts_at >= p_from AND starts_at < p_to` | `BETWEEN` on timestamps | Half-open ranges don't double-count the boundary or miss the last second |

Postgres has no `TOP` (use `LIMIT`), joins strings with `||`, and uses `ILIKE` for case-insensitive
matching. Joins are always written out (`INNER JOIN … ON …`), never `USING`.

```sql
-- A report for a person to read: quoted headers are fine here.
SELECT
    rider.handle AS "Handle"
    , COUNT(*) AS "Events Hosted"
FROM
    public.event
    INNER JOIN public.rider ON event.host_rider_id = rider.rider_id
WHERE
    event.status = 'completed'
    AND
    (
        event.visibility = 'public'
        OR event.visibility = 'friends'
    )
GROUP BY
    rider.handle
ORDER BY
    "Events Hosted" DESC;

-- Inside a view or function the app reads: plain snake_case names.
SELECT
    event.event_id
    , host.handle AS host_handle
    , host_org.name AS host_org_name
FROM
    public.event
    LEFT JOIN public.rider host ON host.rider_id = event.host_rider_id
    LEFT JOIN public.org host_org ON host_org.org_id = event.host_org_id;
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

It compares:
- the full schema dump (tables, columns, constraints, indexes, grants, triggers, comments, function headers);
- every view, policy and function body as a Postgres parse tree, so quoting, keyword case, `AS`,
  `::` vs `CAST`, comments and layout don't count, but any change in logic does;
- the output columns of every view and function (name, type and order: what the app reads);
- all seeded data.

Table aliases and CTE names are matched by what they stand for, so `FROM rider r` → `FROM rider` and
`"HostOrg"` → `host_org` pass, while pointing a column at the wrong table is caught. Then the scenario
test must still pass.

A deployed migration never runs again, so restyling its file doesn't change the function text stored
in the live database. A follow-up migration fixes that by re-creating every function
(`CREATE OR REPLACE`, same headers) with its restyled body: 020 did it for the quoted style, 021 for
this one. `supabase/tests/sql_unquote.py` is the formatter used for the 2026-11-29 revision (it works
from Postgres's own tokenizer, so strings, comments and function bodies are handled safely).

Two things a restyle must leave alone inside function bodies, because they change the parse tree:
adding or removing a qualifier (`handle` stays unqualified if it was; `rider.handle` stays
qualified) and adding a schema to a name. New code should qualify columns whenever more than one
table is in play.
