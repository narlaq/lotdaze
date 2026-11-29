#!/usr/bin/env python3
"""Restyle SQL files from quoted identifiers to the unquoted snake_case style (docs/sql-style.md).

Formatting only, done with Postgres's own tokenizer (pglast) so strings, comments and dollar-quoted
bodies are never mistaken for code:
  * "rider"."handle"  ->  rider.handle        (every quoted name; function bodies included)
  * "HostOrg", "Me"   ->  host_org, me         (role aliases and CTE names: CamelCase -> snake_case)
  * column aliases get AS:  COUNT(*) "n"  ->  COUNT(*) AS n
  * table aliases stay without AS
  * columns lined up with spaces stay lined up (padding is added back where quotes were removed)
It refuses any name that would be a reserved word unquoted. Prove the result with sql_equivalence.py.

usage: sql_unquote.py FILE [FILE ...]      (rewrites the files in place)
"""
import re
import sys

from pglast import keywords
from pglast.parser import scan

RESERVED = keywords.RESERVED_KEYWORDS | keywords.TYPE_FUNC_NAME_KEYWORDS
EXPR_END = {"IDENT", "SCONST", "ICONST", "FCONST", "ASCII_41", "ASCII_93",   # ident, literals, ) ]
            "END_P", "TRUE_P", "FALSE_P", "NULL_P"}
TO_SELECT = {"SELECT"}
TO_FROM = {"FROM", "JOIN"}
TO_OTHER = {"WHERE", "GROUP_P", "ORDER", "HAVING", "ON", "USING", "SET", "VALUES", "RETURNING",
            "LIMIT", "WINDOW", "INTO", "UNION", "EXCEPT", "INTERSECT", "OFFSET"}


def snake(name):
    if re.fullmatch(r"[a-z_][a-z0-9_$]*", name):
        out = name
    elif re.fullmatch(r"[A-Z][A-Za-z0-9]*", name):           # role alias / CTE: HostOrg -> host_org
        out = re.sub(r"(?<!^)(?=[A-Z])", "_", name).lower()
    else:
        raise SystemExit(f"don't know how to unquote {name!r}")
    if out in RESERVED:
        raise SystemExit(f"{name!r} would be a reserved word unquoted")
    return out


def transform(text):
    tokens = [t for t in scan(text)]
    out, pos = [], 0
    deficit = 0          # characters removed (+) or added (-) since the last alignment gap on this line
    stack = [None]       # clause context per parenthesis depth: 'select' / 'from' / 'other' / None

    def emit_gap(gap):
        nonlocal deficit
        # Re-pad alignment gaps (2+ spaces inside a line) so lined-up columns and comments stay lined up.
        pieces = re.split(r"(\n)", gap)
        for piece in pieces:
            if piece == "\n":
                deficit = 0
                out.append(piece)
            elif re.fullmatch(r" {2,}", piece) and deficit:
                out.append(" " * max(1, len(piece) + deficit))
                deficit = 0
            else:
                out.append(piece)

    significant = [t for t in tokens if t.name not in ("SQL_COMMENT", "C_COMMENT")]
    prev_of = {}
    next_of = {}
    for i, t in enumerate(significant):
        prev_of[t.start] = significant[i - 1] if i else None
        next_of[t.start] = significant[i + 1] if i + 1 < len(significant) else None

    for t in tokens:
        emit_gap(text[pos:t.start])
        raw = text[t.start:t.end + 1]
        pos = t.end + 1
        name = t.name

        # clause context
        if name == "ASCII_40":
            stack.append(None)
        elif name == "ASCII_41":
            if len(stack) > 1:
                stack.pop()
        elif name == "ASCII_59":
            stack[-1] = None
        elif name in TO_SELECT:
            stack[-1] = "select"
        elif name in TO_FROM:
            stack[-1] = "from"
        elif name in TO_OTHER:
            stack[-1] = "other"

        if name == "SCONST" and raw.startswith("$"):
            tag = re.match(r"\$[^$]*\$", raw).group(0)
            body = raw[len(tag):len(raw) - len(tag)]
            out.append(tag + transform(body) + tag)
            continue
        if name == "IDENT" and raw.startswith('"'):
            new = snake(raw[1:-1].replace('""', '"'))
            prev, nxt = prev_of.get(t.start), next_of.get(t.start)
            is_column_alias = (
                stack[-1] == "select"
                and prev is not None and prev.name in EXPR_END
                and not (nxt is not None and nxt.name in ("ASCII_46", "ASCII_40"))      # not "x".  or "f"(
            )
            if is_column_alias:
                new = "AS " + new
            deficit += len(raw) - len(new)
            out.append(new)
            continue
        out.append(raw)
    emit_gap(text[pos:])
    return "".join(out)


if __name__ == "__main__":
    for path in sys.argv[1:]:
        src = open(path, encoding="utf-8").read()
        open(path, "w", encoding="utf-8").write(transform(src))
        print("restyled", path)
