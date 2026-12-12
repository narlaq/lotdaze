#!/usr/bin/env python3
"""Build docs/schema/ — the map of the database: every table and view, every column, how they connect,
and which functions, policies, triggers, views and app screens touch each one.

    python3 scripts/schema-docs/build.py            # write docs/schema/*.md
    python3 scripts/schema-docs/build.py --check    # exit 1 if docs/schema/ is out of date

Needs `psql` pointed (PGHOST, PGUSER, PGDATABASE…) at a database with every migration applied — CI's
throwaway Postgres has one. Standard library only.

Where each fact comes from:
  * tables, columns, keys, foreign keys, checks, triggers, RLS policies, grants: the system catalog
    (scripts/schema-docs/catalog.sql). Exact.
  * which tables and columns a view reads: the catalog too (Postgres records it). Exact.
  * which tables and columns a function reads or writes, and which functions it calls: found by reading
    the function's text. Close, not perfect: dynamic SQL (EXECUTE …) can't be followed, and a word that
    happens to look like `FROM some_table` counts as a read.
  * where the app uses a table, view or function: `.from('…')` and `.rpc('…')` in apps/web.
  * which migration created / last changed something: searching supabase/migrations.
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'docs' / 'schema'
CATALOG_SQL = Path(__file__).with_name('catalog.sql')

# Areas: which page each table or view is drawn on. Anything new and unlisted lands in "Other" (and the
# script says so) — add it to the right area here.
AREAS: list[tuple[str, str, str, list[str]]] = [
    ('riders', 'Riders and connections',
     'Profiles, privacy circles, friends and QR codes, garage, riding styles, home towns (place).',
     ['rider', 'rider_privacy', 'rider_code', 'connection', 'bike', 'riding_style', 'rider_riding_style', 'place',
      'vw_me', 'vw_rider_profile', 'vw_my_connections']),
    ('crews', 'Crews', 'Crews, clubs, shops and their members.',
     ['org', 'org_member', 'vw_org_card', 'vw_org_roster', 'vw_my_orgs']),
    ('events', 'Events',
     'Events and everything hanging off one: kind of event and its fields, hidden spot, invites, RSVPs, updates, '
     'route, jobs, check-ins, officials coordination, after-event report.',
     ['event', 'event_type', 'event_type_detail', 'event_detail', 'event_location', 'event_invite', 'event_rsvp',
      'event_update', 'event_route', 'event_role', 'event_checkin', 'event_coordination', 'event_report',
      'vw_event_attendees', 'vw_event_card', 'vw_event_decorum', 'vw_event_turnout', 'vw_my_hosted_events',
      'vw_upcoming_events', 'vw_stats_events']),
    ('spots', 'Spots and lot permission', 'Saved lots, the owner\'s OK on file, and who a spot is shared with.',
     ['spot', 'spot_permission', 'spot_access', 'vw_my_spots', 'vw_spot_access']),
    ('messaging', 'Messaging and alerts', 'Event, crew and direct chats; messages; alerts on the Me page; push notifications (036).',
     ['conversation', 'conversation_member', 'message', 'notification', 'vw_my_conversations',
      'push_subscription', 'notification_setting', 'push_send']),
    ('staff', 'Moderation, staff and settings',
     'Reports, tester feedback, platform staff, the staff action log, the audit log, app settings.',
     ['report', 'feedback', 'platform_staff', 'staff_action', 'audit_log', 'app_setting']),
    ('pbs', 'Proper BoltStack (schema pbs)',
     'The source of truth for accomplishments. Not reachable from the API: everything goes through public.fn_pbs_*.',
     []),  # every pbs.* relation
]
OTHER = ('other', 'Other', 'Not placed in an area yet — add these to AREAS in scripts/schema-docs/build.py.', [])
FORMATTING_ONLY = {'020_restyle_function_text', '021_unquoted_function_text'}
FUNCTION_PAGES = {'public': 'functions-public.md', 'private': 'functions-private.md', 'pbs': 'functions-pbs.md'}

KEYWORDS = {'select', 'set', 'only', 'lateral', 'unnest', 'jsonb_each', 'jsonb_array_elements', 'generate_series',
            'json_each', 'jsonb_array_elements_text', 'jsonb_object_keys', 'jsonb_populate_record', 'values', 'new', 'old'}


# ----------------------------------------------------------------------------------------------------------
# Reading things in
# ----------------------------------------------------------------------------------------------------------
def load_catalog() -> dict:
    run = subprocess.run(['psql', '-X', '-At', '-v', 'ON_ERROR_STOP=1', '-f', str(CATALOG_SQL)],
                         capture_output=True, text=True)
    if run.returncode != 0:
        sys.exit(f'catalog.sql failed:\n{run.stderr}')
    return json.loads(run.stdout)


def app_usage() -> dict[str, set[str]]:
    """name -> files in apps/web that use it with .from('name') or .rpc('name')."""
    used: dict[str, set[str]] = defaultdict(set)
    web = ROOT / 'apps' / 'web'
    for folder in (web / 'src', web / 'worker'):
        for path in sorted(folder.rglob('*')):
            if path.suffix not in ('.ts', '.tsx') or path.name.endswith('.d.ts') or 'database.types' in path.name:
                continue
            text = path.read_text(encoding='utf-8')
            for match in re.finditer(r"\.(?:rpc|from)\(\s*['\"]([a-z_][a-z0-9_]*)['\"]", text):
                used[match.group(1)].add(str(path.relative_to(ROOT)).replace('\\', '/'))
    return used


def migration_history() -> list[tuple[str, str]]:
    """(short name, text without comments) for each migration, in order."""
    out = []
    for path in sorted((ROOT / 'supabase' / 'migrations').glob('*.sql')):
        short = re.sub(r'^\d{8}(\d{6})_', lambda m: m.group(1)[-3:] + '_', path.stem)
        out.append((short, strip_comments(path.read_text(encoding='utf-8'))))
    return out


def strip_comments(sql: str) -> str:
    sql = re.sub(r'/\*.*?\*/', ' ', sql, flags=re.S)
    return re.sub(r'--[^\n]*', ' ', sql)


# ----------------------------------------------------------------------------------------------------------
# Reading a function's text
# ----------------------------------------------------------------------------------------------------------
def split_top_level(text: str) -> list[str]:
    parts, depth, current = [], 0, []
    for ch in text:
        if ch == '(':
            depth += 1
        elif ch == ')':
            depth -= 1
        if ch == ',' and depth == 0:
            parts.append(''.join(current))
            current = []
        else:
            current.append(ch)
    parts.append(''.join(current))
    return parts


class Resolver:
    """Turns a name found in a function body into a relation key ('schema.name'), or None."""

    def __init__(self, relations: list[dict]):
        self.by_name: dict[str, list[str]] = defaultdict(list)
        self.keys = set()
        for rel in relations:
            key = f"{rel['schema']}.{rel['name']}"
            self.keys.add(key)
            self.by_name[rel['name']].append(key)

    def __call__(self, schema: str | None, name: str, home: str) -> str | None:
        name = name.lower()
        if schema:
            key = f'{schema.lower()}.{name}'
            return key if key in self.keys else None
        candidates = self.by_name.get(name, [])
        for preferred in (home, 'public', 'pbs', 'private'):
            if f'{preferred}.{name}' in candidates:
                return f'{preferred}.{name}'
        return None


def read_body(body: str, home: str, resolve: Resolver, routine_names: set[str]) -> dict:
    sql = strip_comments(body)
    found = {'reads': set(), 'inserts': set(), 'updates': set(), 'deletes': set(),
             'columns': defaultdict(set), 'calls': set()}
    name = r'(?:"?([a-z_][a-z0-9_]*)"?\.)?"?([a-z_][a-z0-9_]*)"?'

    for match in re.finditer(r'\bINSERT\s+INTO\s+' + name + r'(?:\s+AS\s+\w+)?\s*(\(([^()]*)\))?', sql, re.I):
        key = resolve(match.group(1), match.group(2), home)
        if key:
            found['inserts'].add(key)
            if match.group(4) and not re.search(r'\bSELECT\b', match.group(4), re.I):
                for column in match.group(4).split(','):
                    column = column.strip().strip('"').lower()
                    if re.fullmatch(r'[a-z_][a-z0-9_]*', column):
                        found['columns'][(key, column)].add('insert')

    for match in re.finditer(r'\bUPDATE\s+(?:ONLY\s+)?' + name + r'(?:\s+(?:AS\s+)?(?!SET\b)([a-z_][a-z0-9_]*))?\s+SET\s+',
                             sql, re.I):
        before = sql[max(0, match.start() - 12):match.start()]
        if re.search(r'\b(DO|FOR)\s*$', before, re.I):
            continue
        key = resolve(match.group(1), match.group(2), home)
        if not key:
            continue
        found['updates'].add(key)
        rest = sql[match.end():]
        stop = re.search(r'\b(WHERE|FROM|RETURNING)\b|;', rest, re.I)
        for item in split_top_level(rest[:stop.start() if stop else len(rest)]):
            column = re.match(r'\s*"?([a-z_][a-z0-9_]*)"?\s*=', item, re.I)
            if column:
                found['columns'][(key, column.group(1).lower())].add('update')

    for match in re.finditer(r'\bDELETE\s+FROM\s+(?:ONLY\s+)?' + name, sql, re.I):
        key = resolve(match.group(1), match.group(2), home)
        if key:
            found['deletes'].add(key)

    for match in re.finditer(r'\b(?:FROM|JOIN)\s+(?:ONLY\s+)?' + name, sql, re.I):
        before = sql[max(0, match.start() - 10):match.start()]
        if re.search(r'\bDELETE\s*$', before, re.I) or match.group(2).lower() in KEYWORDS:
            continue
        key = resolve(match.group(1), match.group(2), home)
        if key:
            found['reads'].add(key)

    for match in re.finditer(r'\b([a-z_][a-z0-9_]*)\s*\(', sql, re.I):
        word = match.group(1).lower()
        if word in routine_names:
            found['calls'].add(word)
    return found


# ----------------------------------------------------------------------------------------------------------
# Markdown helpers
# ----------------------------------------------------------------------------------------------------------
def slug(heading: str) -> str:
    """GitHub's heading anchor."""
    text = heading.strip().lower()
    text = re.sub(r'[^\w\- ]', '', text)
    return text.replace(' ', '-')


def cell(text) -> str:
    if text is None or text == '':
        return ''
    return str(text).replace('|', '\\|').replace('\n', ' ')


def code(text) -> str:
    return f'`{cell(text)}`' if text not in (None, '') else ''


def mermaid_name(key: str) -> str:
    schema, name = key.split('.')
    return name if schema == 'public' else f'{schema}_{name}'


def mermaid_type(sql_type: str) -> str:
    short = {'timestamp with time zone': 'timestamptz', 'timestamp without time zone': 'timestamp',
             'character varying': 'varchar', 'double precision': 'float8', 'time without time zone': 'time'}
    text = sql_type
    for long, brief in short.items():
        text = text.replace(long, brief)
    text = text.replace('[]', '_array')
    text = re.sub(r'\(.*?\)', '', text)
    return re.sub(r'\W+', '_', text).strip('_') or 'value'


# ----------------------------------------------------------------------------------------------------------
# Building
# ----------------------------------------------------------------------------------------------------------
def build() -> dict[str, str]:
    catalog = load_catalog()
    relations = catalog['relations']
    routines = catalog['routines']
    used_by_app = app_usage()
    migrations = migration_history()
    resolve = Resolver(relations)
    rel_by_key = {f"{rel['schema']}.{rel['name']}": rel for rel in relations}
    routine_names = {routine['name'] for routine in routines}

    # Area of every relation.
    area_of: dict[str, tuple] = {}
    for key, rel in rel_by_key.items():
        for area in AREAS:
            if (area[0] == 'pbs' and rel['schema'] == 'pbs') or (rel['schema'] == 'public' and rel['name'] in area[3]):
                area_of[key] = area
                break
        else:
            area_of[key] = OTHER
            print(f'note: {key} is in no area; it goes on "Other" (add it to AREAS in build.py)', file=sys.stderr)

    # Where each relation is documented: page#anchor.
    def rel_link(key: str, label: str | None = None) -> str:
        area = area_of.get(key)
        if not area:
            return code(label or key)
        return f'[{label or key}]({area[0]}.md#{slug(key)})'

    # Functions: one section per name per schema (overloads together).
    routine_groups: dict[tuple[str, str], list[dict]] = defaultdict(list)
    for routine in routines:
        routine_groups[(routine['schema'], routine['name'])].append(routine)
    routine_schema = defaultdict(set)
    for schema, routine_name in routine_groups:
        routine_schema[routine_name].add(schema)

    def fn_link(schema: str, routine_name: str) -> str:
        return f'[{schema}.{routine_name}]({FUNCTION_PAGES[schema]}#{slug(f"{schema}.{routine_name}")})'

    def fn_link_by_name(routine_name: str) -> str:
        schemas = sorted(routine_schema.get(routine_name, []))
        return ', '.join(fn_link(schema, routine_name) for schema in schemas) or code(routine_name)

    # What each function does, and the reverse index on tables and columns.
    analysis: dict[tuple[str, str], dict] = {}
    table_use: dict[str, dict[str, set]] = defaultdict(lambda: defaultdict(set))
    column_writers: dict[tuple[str, str], set] = defaultdict(set)
    called_by: dict[str, set] = defaultdict(set)
    for (schema, routine_name), group in routine_groups.items():
        merged = {'reads': set(), 'inserts': set(), 'updates': set(), 'deletes': set(),
                  'columns': defaultdict(set), 'calls': set()}
        for routine in group:
            found = read_body(routine['body'], schema, resolve, routine_names)
            for part in ('reads', 'inserts', 'updates', 'deletes', 'calls'):
                merged[part] |= found[part]
            for column_key, how in found['columns'].items():
                merged['columns'][column_key] |= how
        merged['calls'].discard(routine_name)
        analysis[(schema, routine_name)] = merged
        for part in ('reads', 'inserts', 'updates', 'deletes'):
            for key in merged[part]:
                table_use[key][part].add((schema, routine_name))
        for column_key in merged['columns']:
            column_writers[column_key].add((schema, routine_name))
        for callee in merged['calls']:
            called_by[callee].add((schema, routine_name))

    # Column writes the text reading can't see:
    #  * triggers that set NEW.<column> (e.g. updated_at) write that column of every table they're on;
    #  * the data editor (034) writes through dynamic SQL, but fn_admin_spec() says exactly what it may touch.
    routine_by_name = {(r['schema'], r['name']): r for r in routines}
    for key, rel in rel_by_key.items():
        columns_here = {column['name'] for column in rel['columns'] or []}
        for trigger in rel['triggers']:
            trigger_routine = routine_by_name.get((trigger['function_schema'], trigger['function']))
            if not trigger_routine:
                continue
            for column in re.findall(r'\bNEW\.([a-z_][a-z0-9_]*)\s*:=', strip_comments(trigger_routine['body']), re.I):
                if column.lower() in columns_here:
                    column_writers[(key, column.lower())].add((trigger['function_schema'], trigger['function']))
    spec_routine = routine_by_name.get(('public', 'fn_admin_spec'))
    spec_match = re.search(r'\$spec\$(.*?)\$spec\$', spec_routine['body'], re.S) if spec_routine else None
    if spec_match:
        for entity in json.loads(spec_match.group(1)):
            key = f"public.{entity['entity']}"
            if key not in rel_by_key:
                continue
            for routine_name, part in (('fn_admin_list', 'reads'), ('fn_admin_record', 'reads'), ('fn_admin_edit', 'updates')):
                table_use[key][part].add(('public', routine_name))
                analysis[('public', routine_name)][part].add(key)
            if entity.get('can_create'):
                table_use[key]['inserts'].add(('public', 'fn_admin_create'))
                analysis[('public', 'fn_admin_create')]['inserts'].add(key)
            if entity.get('can_delete'):
                table_use[key]['deletes'].add(('public', 'fn_admin_delete'))
                analysis[('public', 'fn_admin_delete')]['deletes'].add(key)
            for field in entity['fields']:
                if not field.get('create_only'):
                    column_writers[(key, field['name'])].add(('public', 'fn_admin_edit'))
                    analysis[('public', 'fn_admin_edit')]['columns'][(key, field['name'])].add('update')
                if entity.get('can_create'):
                    column_writers[(key, field['name'])].add(('public', 'fn_admin_create'))
                    analysis[('public', 'fn_admin_create')]['columns'][(key, field['name'])].add('insert')

    # Triggers and policies that use each function.
    used_in_triggers: dict[str, set] = defaultdict(set)
    used_in_policies: dict[str, set] = defaultdict(set)
    for key, rel in rel_by_key.items():
        for trigger in rel['triggers']:
            used_in_triggers[trigger['function']].add(key)
        for policy in rel['policies']:
            for expression in (policy['using'], policy['with_check']):
                for word in re.findall(r'\b([a-z_][a-z0-9_]*)\s*\(', expression or ''):
                    if word in routine_names:
                        used_in_policies[word].add(key)

    # Views that read each table, and each column.
    view_readers: dict[str, set] = defaultdict(set)
    column_view_readers: dict[tuple[str, str], set] = defaultdict(set)
    for key, rel in rel_by_key.items():
        for source in rel['sources']:
            source_key = f"{source['schema']}.{source['table']}"
            view_readers[source_key].add(key)
            if source['column']:
                column_view_readers[(source_key, source['column'])].add(key)

    # Foreign keys both ways.
    foreign_keys = []  # (child key, child columns, parent key, parent columns, on delete, child columns not null)
    for key, rel in rel_by_key.items():
        not_null = {column['name'] for column in rel['columns'] or [] if column['not_null']}
        for constraint in rel['constraints']:
            if constraint['kind'] == 'f':
                parent = f"{constraint['ref_schema']}.{constraint['ref_table']}"
                foreign_keys.append((key, constraint['columns'], parent, constraint['ref_columns'],
                                     constraint['on_delete'] or 'no action', all(c in not_null for c in constraint['columns'])))
    references_to: dict[str, list] = defaultdict(list)
    for fk in foreign_keys:
        references_to[fk[2]].append(fk)

    # Migrations: first that created it, last that changed it.
    def history(kind: str, schema: str, object_name: str) -> str:
        if kind == 'function':
            pattern = rf'\bCREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(?:{schema}\.)?"?{object_name}"?\s*\('
            change = pattern
        elif kind == 'view':
            pattern = rf'\bCREATE\s+(?:OR\s+REPLACE\s+)?VIEW\s+(?:{schema}\.)?"?{object_name}"?\b'
            change = pattern
        else:
            pattern = rf'\bCREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(?:{schema}\.)?"?{object_name}"?\s*\('
            change = rf'\bALTER\s+TABLE\s+(?:IF\s+EXISTS\s+)?(?:ONLY\s+)?(?:{schema}\.)?"?{object_name}"?\s+(?:ADD|DROP|ALTER|RENAME)'
        hits = [short for short, text in migrations if re.search(pattern, text, re.I)]
        changes = [short for short, text in migrations if re.search(change, text, re.I)]
        if not hits:
            return ''
        # 020 and 021 rewrote every function's text for the style guide (formatting only): not a real change.
        real = [short for short in sorted(set(hits + changes)) if short not in FORMATTING_ONLY or short == hits[0]]
        last = real[-1]
        return f'created in `{hits[0]}`' + (f', last changed in `{last}`' if last != hits[0] else '')

    def app_line(object_name: str) -> str:
        files = sorted(used_by_app.get(object_name, []))
        return ', '.join(f'`{path}`' for path in files)

    pages: dict[str, str] = {}

    # ---------------- area pages ----------------
    all_areas = AREAS + ([OTHER] if OTHER in area_of.values() else [])
    for area in all_areas:
        keys = sorted(key for key, value in area_of.items() if value == area)
        tables = [key for key in keys if rel_by_key[key]['kind'] == 'table']
        views = [key for key in keys if rel_by_key[key]['kind'] != 'table']
        lines = [f'# {area[1]}', '', f'_Generated by `scripts/schema-docs/build.py` — don\'t edit by hand. '
                 f'Back to the [schema map](README.md)._', '', area[2], '']

        # Diagram: this area's tables with keys, plus the tables they connect to elsewhere (by name only).
        edges = [fk for fk in foreign_keys if fk[0] in tables or (fk[2] in tables and fk[0] in tables)]
        outside = sorted({fk[2] for fk in edges if fk[2] not in tables} |
                         {fk[0] for fk in foreign_keys if fk[2] in tables and fk[0] not in tables and area[0] != 'riders'})
        lines += ['## Diagram', '',
                  'Each box is a table in this area with its key columns (PK = primary key, FK = points at another table). '
                  'Boxes with no columns live in another area. A line is a foreign key: `}o--||` means many rows here '
                  'point at exactly one row there; `}o--o|` means the pointer may be empty. The label is the column.', '']
        if area[0] == 'riders':
            lines += ['Almost every table points at `rider`; those lines are drawn on each table\'s own area page, not here.', '']
        lines += ['```mermaid', 'erDiagram']
        for key in tables:
            rel = rel_by_key[key]
            pk = next((c['columns'] for c in rel['constraints'] if c['kind'] == 'p'), [])
            fk_columns = {column for fk in foreign_keys if fk[0] == key for column in fk[1]}
            lines.append(f'    {mermaid_name(key)} {{')
            for column in rel['columns']:
                if column['name'] in pk or column['name'] in fk_columns:
                    marks = ','.join(mark for mark, on in (('PK', column['name'] in pk), ('FK', column['name'] in fk_columns)) if on)
                    lines.append(f"        {mermaid_type(column['type'])} {column['name']} {marks}")
            lines.append('    }')
        for key in outside:
            lines.append(f'    {mermaid_name(key)}')
        drawn = set()
        for child, child_columns, parent, _parent_columns, _on_delete, required in sorted(foreign_keys):
            if child not in tables and parent not in tables:
                continue
            if area[0] == 'riders' and child not in tables:
                continue
            if child not in tables and child not in outside:
                continue
            edge = (child, parent, tuple(child_columns))
            if edge in drawn:
                continue
            drawn.add(edge)
            arrow = '}o--||' if required else '}o--o|'
            lines.append(f'    {mermaid_name(child)} {arrow} {mermaid_name(parent)} : "{", ".join(child_columns)}"')
        lines += ['```', '']

        lines += ['## Contents', '']
        for key in tables + views:
            kind = 'view' if rel_by_key[key]['kind'] != 'table' else 'table'
            lines.append(f'- [{key}](#{slug(key)}) — {kind}')
        lines.append('')

        for key in tables + views:
            rel = rel_by_key[key]
            is_view = rel['kind'] != 'table'
            lines += [f'## {key}', '']
            if rel['comment']:
                lines += [rel['comment'], '']
            facts = []
            facts.append(('View' + (' (runs with the caller\'s rights)' if any('security_invoker' in o for o in rel['options'] or [])
                                    else ' (runs with the owner\'s rights)')) if is_view
                         else ('Table · RLS on' if rel['rls'] else 'Table · **RLS off**'))
            grants = rel['grants'] or {}
            access = '; '.join(f"{role}: {', '.join(privileges)}" for role, privileges in sorted(grants.items()) if privileges)
            facts.append(f'App roles can: {access}' if access else 'App roles: no direct access (functions only)')
            made = history('view' if is_view else 'table', rel['schema'], rel['name'])
            if made:
                facts.append(made)
            if app_line(rel['name']):
                facts.append(f'Used by the app directly in {app_line(rel["name"])}')
            lines += [' · '.join(facts), '']

            # Columns.
            pk = next((c['columns'] for c in rel['constraints'] if c['kind'] == 'p'), [])
            fk_by_column = {}
            for child, child_columns, parent, parent_columns, on_delete, _required in foreign_keys:
                if child == key:
                    for column, parent_column in zip(child_columns, parent_columns):
                        fk_by_column[column] = (parent, parent_column, on_delete)
            unique_columns = {c['columns'][0] for c in rel['constraints'] if c['kind'] == 'u' and len(c['columns']) == 1}
            if is_view:
                lines += ['| Column | Type |', '|---|---|']
                for column in rel['columns']:
                    lines.append(f"| {code(column['name'])} | {cell(column['type'])} |")
            else:
                lines += ['| Column | Type | Null? | Default | Key → points at | Written by (functions) | Read by (views) |',
                          '|---|---|---|---|---|---|---|']
                for column in rel['columns']:
                    key_text = []
                    if column['name'] in pk:
                        key_text.append('PK')
                    if column['name'] in unique_columns:
                        key_text.append('unique')
                    if column['name'] in fk_by_column:
                        parent, parent_column, on_delete = fk_by_column[column['name']]
                        key_text.append(f"→ {rel_link(parent)}.{parent_column}" + (f' (on delete {on_delete})' if on_delete != 'no action' else ''))
                    default = column['default'] or ('identity' if column['identity'] else '')
                    writers = sorted(column_writers.get((key, column['name']), set()))
                    readers = sorted(column_view_readers.get((key, column['name']), set()))
                    lines.append('| ' + ' | '.join([
                        code(column['name']) + (f"<br>{cell(column['comment'])}" if column['comment'] else ''),
                        cell(column['type']),
                        '' if column['not_null'] else 'null',
                        code(default),
                        ' '.join(key_text),
                        ', '.join(fn_link(schema, routine_name) for schema, routine_name in writers),
                        ', '.join(rel_link(view, rel_by_key[view]['name']) for view in readers),
                    ]) + ' |')
            lines.append('')

            if is_view:
                by_table = defaultdict(list)
                for source in rel['sources']:
                    by_table[f"{source['schema']}.{source['table']}"].append(source['column'])
                if by_table:
                    lines += ['**Reads:**', '']
                    for source_key in sorted(by_table):
                        columns = sorted(c for c in by_table[source_key] if c)
                        lines.append(f"- {rel_link(source_key)}" + (f": {', '.join(code(c) for c in columns)}" if columns else ''))
                    lines.append('')

            referenced = sorted(references_to.get(key, []))
            if referenced:
                lines += ['**Pointed at by:** ' + ', '.join(
                    f"{rel_link(child)}.{', '.join(child_columns)}" + (f' ({on_delete})' if on_delete != 'no action' else '')
                    for child, child_columns, _p, _pc, on_delete, _r in referenced), '']
            if view_readers.get(key):
                lines += ['**Read by views:** ' + ', '.join(rel_link(view) for view in sorted(view_readers[key])), '']
            use = table_use.get(key, {})
            for part, label in (('inserts', 'Inserted by'), ('updates', 'Updated by'), ('deletes', 'Deleted by'), ('reads', 'Read by functions')):
                if use.get(part):
                    lines += [f'**{label}:** ' + ', '.join(fn_link(schema, routine_name) for schema, routine_name in sorted(use[part])), '']
            if rel['triggers']:
                lines += ['**Triggers:**', '']
                for trigger in rel['triggers']:
                    timing = re.search(r'\b(BEFORE|AFTER|INSTEAD OF)\s+(.+?)\s+ON\b', trigger['definition'])
                    when = f"{timing.group(1).lower()} {timing.group(2).lower()}" if timing else ''
                    lines.append(f"- `{trigger['name']}` ({when}) → {fn_link(trigger['function_schema'], trigger['function'])}"
                                 if trigger['function_schema'] in FUNCTION_PAGES else
                                 f"- `{trigger['name']}` ({when}) → `{trigger['function_schema']}.{trigger['function']}`")
                lines.append('')
            if rel['policies']:
                lines += ['**Row-level security policies:**', '']
                for policy in rel['policies']:
                    rule = []
                    if policy['using']:
                        rule.append(f"rows where `{cell(policy['using'])}`")
                    if policy['with_check']:
                        rule.append(f"writes must pass `{cell(policy['with_check'])}`")
                    lines.append(f"- `{policy['name']}` — {policy['command']} for {', '.join(policy['roles'] or [])}: " + '; '.join(rule))
                lines.append('')
            checks = [c for c in rel['constraints'] if c['kind'] == 'c']
            if checks:
                lines += ['**Checks:** ' + '; '.join(code(c['definition']) for c in checks), '']
        pages[f'{area[0]}.md'] = '\n'.join(lines).rstrip() + '\n'

    # ---------------- function pages ----------------
    for schema, page in FUNCTION_PAGES.items():
        names = sorted(routine_name for routine_schema_name, routine_name in routine_groups if routine_schema_name == schema)
        intro = {
            'public': 'The API: what the app can call with `supabase.rpc(…)` (when the role column says so), plus trigger and job functions that live in `public`.',
            'private': 'Internal helpers: used by RLS policies, triggers, jobs and other functions. Not callable from the app.',
            'pbs': 'Proper BoltStack internals. Not callable from the app; `public.fn_pbs_*` wrap them.',
        }[schema]
        lines = [f'# Functions in `{schema}`', '', f'_Generated by `scripts/schema-docs/build.py` — don\'t edit by hand. '
                 f'Back to the [schema map](README.md)._', '', intro, '',
                 'Reads, writes and calls are found by reading each function\'s text: close, not perfect. Dynamic SQL '
                 '(`EXECUTE …`) can\'t be followed — except the data editor\'s, whose reach is read from `fn_admin_spec()`.', '',
                 '| Function | Who can call it | Writes | Used by the app |' if schema == 'public' else '| Function | Executable by | Writes | Used by the app |',
                 '|---|---|---|---|']
        for routine_name in names:
            group = routine_groups[(schema, routine_name)]
            callers = sorted({role for routine in group for role in ('anon', 'authenticated') if routine[role]})
            found = analysis[(schema, routine_name)]
            writes = sorted(found['inserts'] | found['updates'] | found['deletes'])
            lines.append(f"| [{routine_name}](#{slug(f'{schema}.{routine_name}')}) | {', '.join(callers) or '—'} | "
                         f"{', '.join(rel_by_key[w]['name'] for w in writes)} | {'yes' if used_by_app.get(routine_name) else ''} |")
        lines.append('')
        for routine_name in names:
            group = routine_groups[(schema, routine_name)]
            found = analysis[(schema, routine_name)]
            lines += [f'## {schema}.{routine_name}', '']
            for routine in group:
                comment = f" — {routine['comment']}" if routine['comment'] else ''
                lines.append(f"- `{routine_name}({routine['arguments']})` → `{routine['returns']}`{comment}")
            first = group[0]
            facts = [f"{first['language']}",
                     'security definer (runs with the owner\'s rights)' if first['security_definer'] else 'runs with the caller\'s rights',
                     {'i': 'immutable', 's': 'stable', 'v': 'volatile'}[first['volatility']]]
            callers = sorted({role for routine in group for role in ('anon', 'authenticated') if routine[role]})
            if schema == 'public':
                facts.append(f"callable by {', '.join(callers)}" if callers else 'not callable from the app')
            elif callers:
                facts.append(f"{', '.join(callers)} may execute it (for policies and views), but the API doesn't expose `{schema}`")
            made = history('function', schema, routine_name)
            if made:
                facts.append(made)
            lines += ['', ' · '.join(facts), '']
            if app_line(routine_name):
                lines += [f'**Used by the app:** {app_line(routine_name)}', '']
            for part, label in (('inserts', 'Inserts into'), ('updates', 'Updates'), ('deletes', 'Deletes from'), ('reads', 'Reads')):
                if found[part]:
                    entries = []
                    for key in sorted(found[part]):
                        columns = sorted(column for (table_key, column), how in found['columns'].items()
                                         if table_key == key and (('insert' in how) if part == 'inserts' else ('update' in how) if part == 'updates' else False))
                        entries.append(rel_link(key) + (f" ({', '.join(code(c) for c in columns)})" if columns else ''))
                    lines += [f'**{label}:** ' + ', '.join(entries), '']
            if found['calls']:
                lines += ['**Calls:** ' + ', '.join(fn_link_by_name(callee) for callee in sorted(found['calls'])), '']
            if called_by.get(routine_name):
                lines += ['**Called by:** ' + ', '.join(fn_link(s, n) for s, n in sorted(called_by[routine_name])), '']
            if used_in_triggers.get(routine_name):
                lines += ['**Trigger on:** ' + ', '.join(rel_link(key) for key in sorted(used_in_triggers[routine_name])), '']
            if used_in_policies.get(routine_name):
                lines += ['**Used in RLS policies on:** ' + ', '.join(rel_link(key) for key in sorted(used_in_policies[routine_name])), '']
        pages[page] = '\n'.join(lines).rstrip() + '\n'

    # ---------------- the map ----------------
    area_links = defaultdict(int)
    for child, _cc, parent, _pc, _od, _r in foreign_keys:
        a, b = area_of[child][0], area_of[parent][0]
        if a != b:
            area_links[(a, b)] += 1
    counts = defaultdict(lambda: [0, 0])
    for key, area in area_of.items():
        counts[area[0]][0 if rel_by_key[key]['kind'] == 'table' else 1] += 1
    lines = ['# Schema map', '',
             '_Generated by `scripts/schema-docs/build.py` from the database itself — don\'t edit by hand; see '
             '"Keeping it current" below._', '',
             f"{sum(1 for r in relations if r['kind'] == 'table')} tables, {sum(1 for r in relations if r['kind'] != 'table')} views, "
             f"{len(foreign_keys)} foreign keys and {len(routine_groups)} functions across the `public`, `private` and `pbs` schemas.", '',
             '## How the areas connect', '',
             'Each box is an area with its own page. An arrow means tables in one area point at tables in the other '
             '(the number is how many foreign keys).', '', '```mermaid', 'flowchart LR']
    for area in all_areas:
        tables_count, views_count = counts[area[0]]
        plural = lambda n, word: f"{n} {word}{'' if n == 1 else 's'}"
        lines.append(f'    {area[0]}["{area[1]}<br/>{plural(tables_count, "table")}, {plural(views_count, "view")}"]')
    for (a, b), n in sorted(area_links.items()):
        lines.append(f'    {a} -->|{n}| {b}')
    for area in all_areas:
        lines.append(f'    click {area[0]} "{area[0]}.md"')
    lines += ['```', '', '## Pages', '']
    for area in all_areas:
        keys = sorted(key for key, value in area_of.items() if value == area)
        lines.append(f'- **[{area[1]}]({area[0]}.md)** — {area[2]}  ')
        lines.append('  ' + ', '.join(f'[{rel_by_key[k]["name"]}]({area[0]}.md#{slug(k)})' for k in keys))
    lines += ['- **Functions:** ' + ', '.join(f'[{schema}]({page})' for schema, page in FUNCTION_PAGES.items()), '',
              '## Following one thing through (field lineage)', '',
              'Take any column and you can walk it end to end. Example, `event.title`:', '',
              '1. **Where it lives**: [Events → public.event](events.md#publicevent): the column row says its type, '
              'whether it can be empty, and which functions write it (`fn_create_event`, `fn_update_event`).',
              '2. **What reads it**: the same row lists the views that read it (`vw_event_card`, …). Each view\'s section '
              'lists exactly which columns of which tables it reads.',
              '3. **Who may see it**: the table\'s RLS policies (`p_event_read` → `private.fn_can_see_event`), and the view\'s '
              '"runs with the caller\'s rights" note.',
              '4. **Where the app uses it**: "Used by the app" names the files in `apps/web` that read the view or call the '
              'function — almost always `apps/web/src/lib/api.ts`, where each call sits next to the screen hook that uses it.',
              '5. **What it connects to**: "Key → points at" and "Pointed at by" are the foreign keys, both ways; the diagram '
              'at the top of each area page draws them.', '',
              'For a function, its section lists what it reads, inserts (with columns), updates (with columns), deletes, '
              'which functions it calls and which call it, and the triggers and policies that use it.', '',
              '## Where each fact comes from', '',
              '| Fact | Source | Exact? |', '|---|---|---|',
              '| Tables, columns, types, defaults, keys, foreign keys, checks | system catalog | yes |',
              '| Triggers, RLS policies, what `anon` / `authenticated` may do | system catalog | yes |',
              '| Which columns a view reads | system catalog (`pg_depend`) | yes |',
              '| Which tables and columns a function reads or writes; which functions it calls | reading the function\'s text | close — dynamic SQL isn\'t followed |',
              '| Where the app uses something | `.from(\'…\')` / `.rpc(\'…\')` in `apps/web` | yes, for direct calls |',
              '| Migration that created / last changed it | searching `supabase/migrations` | yes |', '',
              '## Keeping it current', '',
              'The pages are rebuilt from a real database, so they can\'t drift from the migrations:', '',
              '```bash',
              '# any Postgres 17 with every migration applied (the same steps as the scenario test)',
              'python3 scripts/schema-docs/build.py',
              '```', '',
              'CI runs `build.py --check` after applying the migrations and warns on the pull request when these '
              'pages are out of date. The warning doesn\'t block anything. Whoever adds the migration (usually a '
              'Claude session) rebuilds and commits the pages in the same PR.', '',
              'The catalog query is `scripts/schema-docs/catalog.sql`. It only reads the system catalog, so it\'s also '
              'safe to paste into the Supabase SQL Editor if you want the raw JSON from the live database.', '']
    pages['README.md'] = '\n'.join(lines)
    return pages


def main() -> None:
    check = '--check' in sys.argv
    pages = build()
    stale = []
    if not check:
        OUT.mkdir(parents=True, exist_ok=True)
        for old in OUT.glob('*.md'):
            if old.name not in pages:
                old.unlink()
    for name, text in sorted(pages.items()):
        path = OUT / name
        current = path.read_text(encoding='utf-8') if path.exists() else None
        if current != text:
            stale.append(name)
            if not check:
                path.write_text(text, encoding='utf-8')
    if check:
        extra = [p.name for p in OUT.glob('*.md') if p.name not in pages]
        if stale or extra:
            print('docs/schema is out of date: ' + ', '.join(stale + extra))
            print('Rebuild with: python3 scripts/schema-docs/build.py')
            sys.exit(1)
        print('docs/schema is up to date')
    else:
        print(f"wrote {len(pages)} pages to docs/schema ({len(stale)} changed)")


if __name__ == '__main__':
    main()
