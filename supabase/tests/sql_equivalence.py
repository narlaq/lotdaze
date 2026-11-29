#!/usr/bin/env python3
"""Prove two sets of migrations build the same database.

Used for formatting-only changes (the SQL style restyles, docs/sql-style.md). Builds a fresh database from each
migration folder, then checks:

  1. Schema: pg_dump of public, private, pbs and storage, with function bodies masked, must match
     line for line. Covers tables, columns, defaults, constraints, indexes, views, policies,
     grants, triggers, comments, ownership and function headers.
  2. Function bodies: every function is parsed with Postgres's own parser (pglast / libpg_query)
     and the parse trees must match. Formatting, quoting, keyword case, `::` vs CAST and comments
     don't change a parse tree; anything that changes behavior does. PL/pgSQL bodies are parsed
     statement by statement, with each embedded SQL query parsed too.
  3. Data: every table's rows (from seeds and inserts in migrations) must match, with UUIDs and
     timestamps masked since those are generated fresh each build.

Usage:
  python3 supabase/tests/sql_equivalence.py OLD_DIR NEW_DIR [--upto N] [--keep]

Needs: a local Postgres you can createdb on (PG* env vars), pg_dump, and `pip install "pglast>=6,<7"`.
--upto N applies only the first N migration files from each folder (handy while restyling).
"""
import argparse
import difflib
import json
import os
import re
import subprocess
import sys

from pglast import parse_plpgsql
from pglast.parser import parse_sql_json

HERE = os.path.dirname(os.path.abspath(__file__))
BOOTSTRAP = os.path.join(HERE, "ci_bootstrap.sql")
SCHEMAS = ["public", "private", "pbs", "storage"]
DROP_KEYS = {"location", "lineno", "stmt_location", "stmt_len"}


def run(cmd, **kw):
    return subprocess.run(cmd, check=True, capture_output=True, text=True, **kw).stdout


def psql(db, *args):
    return run(["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", db, *args])


def build(db, folder, upto):
    subprocess.run(["dropdb", "--if-exists", db], check=True)
    run(["createdb", db])
    psql(db, "-f", BOOTSTRAP)
    files = sorted(f for f in os.listdir(folder) if f.endswith(".sql"))[:upto]
    for name in files:
        try:
            psql(db, "--single-transaction", "-f", os.path.join(folder, name))
        except subprocess.CalledProcessError as err:
            sys.exit(f"{db}: {name} failed\n{err.stderr}")
    return files


# ---- 1. schema ---------------------------------------------------------------------------------
def keep(text):
    """Drop comments, blank lines and pg_dump's per-run \\restrict keys."""
    return [ln for ln in text.splitlines() if ln.strip() and not ln.startswith(("--", "\\"))]


BODY = re.compile(r"AS (\$[^$\s]*\$)(.*?)\1", re.S)
VIEW = re.compile(r"^(CREATE (?:OR REPLACE )?VIEW .*? AS)\n.*?;$", re.S | re.M)
POLICY = re.compile(r"^(CREATE POLICY \S+ ON \S+)\b.*?;$", re.S | re.M)


def schema_dump(db):
    args = ["pg_dump", "--schema-only", "--no-owner", "-d", db]
    for s in SCHEMAS:
        args += ["-n", s]
    text = run(args)
    text = BODY.sub("AS $BODY$", text)
    text = VIEW.sub(r"\1 <compared as parse trees>;", text)
    text = POLICY.sub(r"\1 <compared as parse trees>;", text)
    return keep(text)


# ---- 2. function bodies ------------------------------------------------------------------------
FUNCS = """
SELECT
    CAST ( pg_proc.oid AS REGPROCEDURE ) AS signature
    , pg_language.lanname AS language
    , pg_proc.prokind AS kind
    , pg_proc.prosrc AS body
    , pg_get_functiondef(pg_proc.oid) AS definition
FROM
    pg_catalog.pg_proc
    INNER JOIN pg_catalog.pg_namespace ON pg_proc.pronamespace = pg_namespace.oid
    INNER JOIN pg_catalog.pg_language ON pg_proc.prolang = pg_language.oid
WHERE
    pg_namespace.nspname IN ('public', 'private', 'pbs', 'storage')
    AND NOT EXISTS
    (
        SELECT 1
        FROM pg_catalog.pg_depend
        WHERE
            pg_depend.objid = pg_proc.oid
            AND pg_depend.deptype = 'e'
    )
"""


def functions(db):
    sql = f"SELECT json_agg(f) FROM ({FUNCS}) f"
    rows = json.loads(psql(db, "-At", "-c", sql) or "null") or []
    return {r["signature"]: r for r in rows}


def strip(node):
    if isinstance(node, dict):
        return {k: strip(v) for k, v in node.items() if k not in DROP_KEYS}
    if isinstance(node, list):
        return [strip(v) for v in node]
    return node


RANGES = ("RangeVar", "RangeSubselect", "RangeFunction", "JoinExpr", "CommonTableExpr",
          "relation")   # the target table of INSERT / UPDATE / DELETE


def unwrap(alias):
    alias = alias or {}
    return alias.get("Alias", alias)


def range_names(node, ranges, ctes):
    """Names FROM items are known by (alias, else table/CTE name), and CTE names, in tree order."""
    if isinstance(node, dict):
        for k, v in node.items():
            if k in RANGES and isinstance(v, dict):
                if k == "CommonTableExpr":
                    if v.get("ctename") not in ctes:
                        ctes.append(v.get("ctename"))
                else:
                    name = unwrap(v.get("alias")).get("aliasname") or v.get("relname")
                    if name and name not in ranges:
                        ranges.append(name)
            range_names(v, ranges, ctes)
    elif isinstance(node, list):
        for v in node:
            range_names(v, ranges, ctes)


def rename(node, names, ctes):
    if isinstance(node, dict):
        out = {}
        for k, v in node.items():
            if k == "CommonTableExpr" and isinstance(v, dict):
                out[k] = rename({**v, "ctename": ctes.get(v.get("ctename"), v.get("ctename"))}, names, ctes)
            elif k in RANGES and isinstance(v, dict):
                v = dict(v)
                alias = unwrap(v.pop("alias", None))
                name = alias.get("aliasname") or v.get("relname")
                if name in names:
                    v["range_name"] = names[name]
                if alias.get("colnames"):
                    v["alias_columns"] = rename(alias["colnames"], names, ctes)
                if v.get("relname") in ctes and v.get("schemaname") is None and v["relname"] not in TABLES:
                    v["relname"] = ctes[v["relname"]]   # a reference to a CTE
                out[k] = rename(v, names, ctes)
            elif k == "ColumnRef":
                fields = v.get("fields", [])
                first = fields[0].get("String", {}).get("sval") if fields else None
                if first in names:   # `alias.col`, or a whole-row `alias` (as in TO_JSONB(alias))
                    fields = [{"String": {"sval": names[first]}}] + fields[1:]
                out[k] = {**v, "fields": rename(fields, names, ctes)}
            else:
                out[k] = rename(v, names, ctes)
        return out
    if isinstance(node, list):
        return [rename(v, names, ctes) for v in node]
    return node


TABLES = set()   # real table/view names; filled in main() so a CTE rename can't mask a table


def canonical(tree):
    """Make table aliases irrelevant: `FROM rider r ... r.handle` and `FROM "rider" ... "rider"."handle"`
    give the same tree. Every FROM item gets a positional name (t1, t2, ...), every CTE one too
    (c1, c2, ...), and column references are rewritten to match. A reference that points at a
    different table still differs."""
    ranges, ctes = [], []
    range_names(tree, ranges, ctes)
    return rename(tree, {n: f"t{i}" for i, n in enumerate(ranges, 1)},
                  {n: f"c{i}" for i, n in enumerate(ctes, 1)})


def sql_tree(text):
    return canonical(strip(json.loads(parse_sql_json(text))))


def expr_tree(query):
    """An embedded PL/pgSQL expression or statement, as a parse tree."""
    for attempt in (query, "SELECT " + query):
        try:
            return sql_tree(attempt)
        except Exception:
            pass
    # Assignment target (`x := ...` / `x.y[1] = ...`): compare the right-hand side as SQL.
    m = re.match(r"^\s*(.+?)\s*(?::=|=)\s*(.*)$", query, re.S)
    if m:
        try:
            target = re.sub(r'\s+|"', "", m.group(1)).lower()
            return {"assign": target, "value": sql_tree("SELECT " + m.group(2))}
        except Exception:
            pass
    return {"unparsed": " ".join(query.split())}


def norm_type(name):
    return re.sub(r'\s+|"', "", name).lower()


def plpgsql_norm(node):
    if isinstance(node, dict):
        out = {}
        for k, v in node.items():
            if k in DROP_KEYS:
                continue
            if k == "PLpgSQL_expr":
                out[k] = {"tree": expr_tree(v["query"]), **{a: b for a, b in v.items() if a != "query"}}
            elif k == "typname" and isinstance(v, str):
                out[k] = norm_type(v)
            else:
                out[k] = plpgsql_norm(v)
        return out
    if isinstance(node, list):
        return [plpgsql_norm(v) for v in node]
    return node


def parse_plpgsql_def(definition):
    """libpg_query has no catalog, so a variable of a table's row type (`e "event";`) can't take
    field assignments (`e.title := ...`). Re-declare such variables as RECORD and keep their
    declared type alongside the tree so it's still compared."""
    retyped = {}
    while True:
        try:
            tree = plpgsql_norm(parse_plpgsql(definition))
            return {"retyped": retyped, "tree": tree} if retyped else tree
        except Exception as err:
            m = re.search(r'"([A-Za-z_][\w$]*)\.[\w$]+" is not a known variable', str(err))
            if not m or m.group(1) in retyped:
                raise
            var = m.group(1)
            decl = re.compile(r'(^|[\s;])("?%s"?)\s+([^;:=]+?)\s*;' % re.escape(var), re.M)
            found = decl.search(definition)
            if not found:
                raise
            retyped[var] = norm_type(found.group(3))
            definition = definition[:found.start(2)] + var + " RECORD;" + definition[found.end():]


def body_tree(fn):
    if fn["language"] == "sql":
        return sql_tree(fn["body"])
    if fn["language"] == "plpgsql":
        return parse_plpgsql_def(fn["definition"])
    return {"text": " ".join(fn["body"].split())}


def compare_functions(old, new):
    problems = []
    for sig in sorted(set(old) | set(new)):
        if sig not in old or sig not in new:
            problems.append(f"{sig}: only in {'old' if sig in old else 'new'} build")
            continue
        a, b = body_tree(old[sig]), body_tree(new[sig])
        if a != b:
            problems.append(f"{sig}: function body parses differently")
            diff = difflib.unified_diff(
                json.dumps(a, indent=1, sort_keys=True).splitlines(),
                json.dumps(b, indent=1, sort_keys=True).splitlines(),
                "old", "new", n=4, lineterm="")
            problems.extend("    " + ln for ln in list(diff)[:60])
    return problems


# ---- 2b. views and policies (stored as parse trees; compared with aliases made irrelevant) ------
OBJECTS = """
SELECT json_build_object(
    'views', (
        SELECT json_object_agg(pg_namespace.nspname || '.' || pg_class.relname
            , pg_get_viewdef(pg_class.oid))
        FROM
            pg_catalog.pg_class
            INNER JOIN pg_catalog.pg_namespace ON pg_class.relnamespace = pg_namespace.oid
        WHERE
            pg_class.relkind IN ('v', 'm')
            AND pg_namespace.nspname IN ('public', 'private', 'pbs', 'storage')
    )
    , 'policies', (
        SELECT json_object_agg(pg_policies.schemaname || '.' || pg_policies.tablename
            || ' ' || pg_policies.policyname
            , json_build_array(pg_policies.permissive, pg_policies.roles, pg_policies.cmd
                , pg_policies.qual, pg_policies.with_check))
        FROM pg_catalog.pg_policies
        WHERE pg_policies.schemaname IN ('public', 'private', 'pbs', 'storage')
    )
    , 'tables', (
        SELECT json_agg(DISTINCT pg_class.relname)
        FROM pg_catalog.pg_class
        WHERE pg_class.relkind IN ('r', 'v', 'm', 'p', 'f')
    )
)
"""


def objects(db):
    return json.loads(psql(db, "-At", "-c", OBJECTS))


def expr(text):
    return None if text is None else sql_tree("SELECT " + text)


def compare_objects(old, new):
    problems = []
    for kind in ("views", "policies"):
        a, b = old[kind] or {}, new[kind] or {}
        for name in sorted(set(a) | set(b)):
            if name not in a or name not in b:
                problems.append(f"{kind[:-1]} {name}: only in {'old' if name in a else 'new'} build")
            elif kind == "views" and sql_tree(a[name]) != sql_tree(b[name]):
                problems.append(f"view {name}: query differs")
            elif kind == "policies" and (a[name][:3] != b[name][:3]
                                         or [expr(x) for x in a[name][3:]] != [expr(x) for x in b[name][3:]]):
                problems.append(f"policy {name}: differs")
    return problems


# ---- 2c. output columns: what the app reads must keep its names, types and order ---------------
COLUMNS = """
SELECT json_build_object(
    'view_columns', (
        SELECT json_object_agg(view_name, view_columns)
        FROM (
            SELECT
                namespace.nspname || '.' || class.relname AS view_name
                , json_agg(attribute.attname || ' ' || format_type(attribute.atttypid, attribute.atttypmod)
                    ORDER BY attribute.attnum) AS view_columns
            FROM
                pg_class class
                INNER JOIN pg_namespace namespace ON namespace.oid = class.relnamespace
                INNER JOIN pg_attribute attribute ON attribute.attrelid = class.oid
            WHERE
                class.relkind IN ('v', 'm')
                AND namespace.nspname IN ('public', 'private', 'pbs')
                AND attribute.attnum > 0
                AND NOT attribute.attisdropped
            GROUP BY
                namespace.nspname
                , class.relname
        ) views
    )
    , 'function_results', (
        SELECT json_object_agg(CAST ( proc.oid AS REGPROCEDURE ),
            json_build_array(pg_get_function_result(proc.oid), pg_get_function_arguments(proc.oid)))
        FROM
            pg_proc proc
            INNER JOIN pg_namespace namespace ON namespace.oid = proc.pronamespace
        WHERE namespace.nspname IN ('public', 'private', 'pbs')
    )
)
"""


def output_columns(db):
    return json.loads(psql(db, "-At", "-c", COLUMNS))


def compare_columns(old, new):
    problems = []
    for kind in ("view_columns", "function_results"):
        a, b = old[kind] or {}, new[kind] or {}
        for name in sorted(set(a) | set(b)):
            if a.get(name) != b.get(name):
                problems.append(f"{kind[:-1].replace('_', ' ')} {name}: {a.get(name)} -> {b.get(name)}")
    return problems


# ---- 3. data -----------------------------------------------------------------------------------
UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
STAMP = re.compile(r"\d{4}-\d\d-\d\d \d\d:\d\d:\d\d(\.\d+)?([+-]\d\d(:\d\d)?)?")


def data_dump(db):
    args = ["pg_dump", "--data-only", "--no-owner", "-d", db]
    for s in SCHEMAS:
        args += ["-n", s]
    text = STAMP.sub("<ts>", UUID.sub("<uuid>", run(args)))
    return keep(text)


# ---- main --------------------------------------------------------------------------------------
def report(title, lines_a, lines_b):
    diff = list(difflib.unified_diff(lines_a, lines_b, "old", "new", n=2, lineterm=""))
    print(f"{title}: {'identical' if not diff else 'DIFFERENT'}")
    for ln in diff[:120]:
        print("    " + ln)
    return not diff


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("old")
    ap.add_argument("new")
    ap.add_argument("--upto", type=int, default=None)
    ap.add_argument("--keep", action="store_true", help="keep the two databases afterwards")
    opts = ap.parse_args()

    files_a = build("equiv_old", opts.old, opts.upto)
    files_b = build("equiv_new", opts.new, opts.upto)
    if files_a != files_b:
        sys.exit(f"Different migration file names:\n  old: {files_a}\n  new: {files_b}")
    print(f"Built both databases from {len(files_a)} migration files.")

    ok = report("Schema (function bodies masked)", schema_dump("equiv_old"), schema_dump("equiv_new"))

    oa, ob = objects("equiv_old"), objects("equiv_new")
    TABLES.update(oa["tables"] or [])
    problems = compare_objects(oa, ob)
    print(f"Views ({len(oa['views'] or {})}) and policies ({len(oa['policies'] or {})}): "
          f"{'identical parse trees' if not problems else 'DIFFERENT'}")
    for p in problems:
        print("    " + p)
    ok = ok and not problems

    ca, cb = output_columns("equiv_old"), output_columns("equiv_new")
    problems = compare_columns(ca, cb)
    print(f"Output columns ({len(ca['view_columns'] or {})} views, {len(ca['function_results'] or {})} functions): "
          f"{'identical names, types and order' if not problems else 'DIFFERENT'}")
    for p in problems:
        print("    " + p)
    ok = ok and not problems

    fa, fb = functions("equiv_old"), functions("equiv_new")
    problems = compare_functions(fa, fb)
    print(f"Function bodies ({len(fa)} functions): {'identical parse trees' if not problems else 'DIFFERENT'}")
    for p in problems:
        print("    " + p)
    ok = ok and not problems

    ok = report("Data (UUIDs and timestamps masked)", data_dump("equiv_old"), data_dump("equiv_new")) and ok

    if not opts.keep:
        for db in ("equiv_old", "equiv_new"):
            subprocess.run(["dropdb", "--if-exists", db])
    print("EQUIVALENT" if ok else "NOT EQUIVALENT")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
