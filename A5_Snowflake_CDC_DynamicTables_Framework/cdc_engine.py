#!/usr/bin/env python3
"""Generic Openflow CDC Dynamic Table Framework - deterministic engine.

One module, two primary actions: BUILD (validate, resolve dependencies, generate deployment-ready CREATE OR REPLACE DYNAMIC TABLE
SQL and artifacts) and DEPLOY (verify the BUILD, execute its SQL in dependency order, verify health).  Validation, hierarchy
generation, SQL compilation, change detection and the deployment gate are internal functions.  Regression testing is not part of the
engine: it is a set of static SQL scripts run manually (regression/).  No AI is used at run time and no business object name appears
in this file.

Entry points
  * ``run_cdc_engine(session, action, target, build_id)``  Snowflake stored-procedure handler (the only place DEPLOY can run).
  * ``execute(action, target, package, ...)``  the same engine for local / CI use (BUILD offline).
  * ``python cdc_engine.py BUILD|DEPLOY [TARGET]``  command line over ``execute``.
"""
from __future__ import annotations

import argparse
import csv
import datetime as _dt
import hashlib
import io
import json
import re
import sys
import uuid
from collections import OrderedDict, defaultdict
from pathlib import Path

FRAMEWORK_VERSION = "v5"
ACTIONS = ("BUILD", "DEPLOY")
STATUSES = ("PASS", "FAIL", "ERROR", "BLOCKED", "NOT_RUN", "DEFERRED")

DEFINITION_FIELDS = ["target_table", "target_database", "target_schema", "target_lag", "refresh_mode", "initialize", "parent_delete_policy",
                     "target_attributes", "source_table", "source_attribute", "source_object_role",
                     "source_primary_key", "join_condition", "source_filter", "filter_action", "target_mapping_type", "target_expression",
                     "target_data_type", "cte_file", "target_mapping_enabled"]
# per-target overrides of the global configuration key of the same name; blank = the global value
TARGET_SETTINGS = {"target_lag": "TARGET_LAG", "refresh_mode": "REFRESH_MODE", "initialize": "INITIALIZE", "parent_delete_policy": "PARENT_DELETE_POLICY"}
CONFIG_FIELDS = ["config_group", "config_key", "config_value", "optional_values", "data_type", "ordinal_position",
                 "description"]
META_COLUMNS = ["SOURCE_NAME", "FILE_NAME", "SNF_CDC_STATUS", "SNF_DELETED_FLAG", "SF_INSERT_TIMESTAMP",
                "SF_UPDATE_TIMESTAMP"]
ROLES = ("DRIVER", "LOOKUP", "CHILD", "BRIDGE")
MAPPING_TYPES = ("COLUMN", "ENRICH", "AGGREGATE", "DERIVED", "TRANSFORM", "CTE")
FORBIDDEN_ROLES = ("ACCOUNTADMIN", "SECURITYADMIN", "ORGADMIN")
LOC_SRC = "@@SRC@@"                                # location token of the raw source schema inside SQL templates (target locations are written in full)


# ------------------------------------------------------------------ errors and small helpers
class EngineError(Exception):
    """A condition that stops the current operation; carries a list of blocker dicts."""

    def __init__(self, message, blockers=None):
        super().__init__(message)
        self.blockers = blockers or [blocker("ENGINE", message)]


def blocker(code, message, target=None, severity="BLOCKER"):
    d = {"code": code, "message": message, "severity": severity}
    if target:
        d["target"] = target
    return d


def now_utc():
    return _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def sha256_text(text):
    return hashlib.sha256(text.replace("\r\n", "\n").encode("utf-8")).hexdigest()


def canonical_json(obj):
    return json.dumps(obj, sort_keys=True, indent=2, ensure_ascii=False) + "\n"


def mask_sql(sql):
    """Same-length copy of ``sql`` with comments and string-literal contents blanked, for lexical scanning."""
    out, i, n = [], 0, len(sql)
    while i < n:
        two = sql[i:i + 2]
        if two == "--":
            j = sql.find("\n", i)
            j = n if j < 0 else j
            out.append(" " * (j - i))
            i = j
        elif two == "/*":
            j = sql.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out.append(re.sub(r"[^\n]", " ", sql[i:j]))
            i = j
        elif sql[i] == "'":
            j = i + 1
            while j < n:
                if sql[j] == "'":
                    if sql[j + 1:j + 2] == "'":
                        j += 2
                        continue
                    break
                j += 1
            j = min(j + 1, n)
            out.append("'" + " " * max(j - i - 2, 0) + "'" if j - i >= 2 else sql[i:j])
            i = j
        else:
            out.append(sql[i])
            i += 1
    return "".join(out)


def split_top_level(text):
    """Split a SELECT list on commas outside parentheses and quotes."""
    items, depth, cur, q = [], 0, "", None
    for ch in text:
        if q:
            cur += ch
            if ch == q:
                q = None
            continue
        if ch in "'\"":
            q = ch
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        if ch == "," and depth == 0:
            items.append(cur.strip())
            cur = ""
        else:
            cur += ch
    if cur.strip():
        items.append(cur.strip())
    return items


def final_select_names(sql):
    """Upper-case output names of the last top-level SELECT of a statement."""
    m = mask_sql(sql)
    depth, last = 0, -1
    for i, c in enumerate(m):
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        elif depth == 0 and re.match(r"SELECT\b", m[i:i + 7], re.I) and (i == 0 or not re.match(r"\w", m[i - 1])):
            last = i
    if last < 0:
        return []
    depth, end = 0, len(m)
    for i in range(last + 6, len(m)):
        c = m[i]
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        elif depth == 0 and re.match(r"FROM\b", m[i:i + 5], re.I) and not re.match(r"\w", m[i - 1]):
            end = i
            break
    names = []
    for item in split_top_level(sql[last + 6:end]):
        mt = re.search(r"(?i)\bAS\s+(\"?[\w$]+\"?)\s*$", item)
        raw = mt.group(1) if mt else re.split(r"[\s.]+", item.strip())[-1]
        names.append(raw.strip('"').upper())
    return names


_OBJ_RE = re.compile(r"[A-Za-z0-9_$]+")
_COL_RE = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_$]*")      # a quoted column may start with a digit (e.g. "2d3d")
_TYPE_RE = re.compile(r"^[A-Za-z][A-Za-z0-9_]*(?:\(\s*\d+(?:\s*,\s*\d+)?\s*\))?$")


def valid_object_name(s):
    return bool(_OBJ_RE.fullmatch(s or ""))


def valid_column_name(s):
    return bool(_COL_RE.fullmatch(s or ""))


def valid_type(s):
    return bool(_TYPE_RE.match((s or "").strip()))


def norm_type(s):
    return re.sub(r"\s+", "", (s or "")).upper()


def ident(s):
    """Object identifier: plain names fold to upper case, names that start with a digit are double-quoted."""
    if not valid_object_name(s):
        raise EngineError(f"Invalid identifier: {s!r}")
    return '"' + s + '"' if not re.match(r"[A-Za-z_]", s) else s.upper()


def qcol(s):
    if not valid_column_name(s):
        raise EngineError(f"Invalid column name: {s!r}")
    return '"' + s + '"'


def literal(s):
    """Snowflake string literal: a backslash is an escape character inside '...', so it is doubled as well as the quote."""
    return "'" + s.replace("\\", "\\\\").replace("'", "''") + "'"


class Quoted(str):
    """An identifier that is already rendered (double-quoted as given); ``render`` and ``src_ident`` leave it alone."""


def src_ident(s, quote):
    """Identifier of a raw (Openflow) source object.  QUOTE_SOURCE_COLUMNS=TRUE: the name is quoted exactly as given, because Openflow creates
    case-sensitive lower / mixed-case tables and schemas.  FALSE: the usual upper-case folding."""
    if isinstance(s, Quoted):
        return str(s)
    if not quote:
        return ident(s)
    if not valid_object_name(s):
        raise EngineError(f"Invalid identifier: {s!r}")
    return '"' + s + '"'


def parse_lag_seconds(lag):
    m = re.fullmatch(r"\s*(\d+)\s+(second|minute|hour|day)s?\s*", lag or "", re.I)
    if not m:
        return None
    return int(m.group(1)) * {"second": 1, "minute": 60, "hour": 3600, "day": 86400}[m.group(2).lower()]


# ------------------------------------------------------------------ package I/O (local folder or internal stage)
class Package:
    """Read access to the framework package.  Text is newline-normalised so digests agree across platforms."""

    def __init__(self, root):
        self.root = Path(root)

    def read_text(self, rel):
        return (self.root / rel).read_text(encoding="utf-8-sig").replace("\r\n", "\n")

    def exists(self, rel):
        return (self.root / rel).is_file()

    def describe(self):
        return str(self.root)


class StagePackage(Package):
    """Read access through a Snowpark session to an internal-stage folder, e.g. ``@<database>.<schema>.<stage>/<folder>``."""

    def __init__(self, session, stage_path):
        self.session, self.stage = session, stage_path.rstrip("/")

    def read_text(self, rel):
        stream = self.session.file.get_stream(f"{self.stage}/{rel}")
        try:
            data = stream.read()
        finally:
            stream.close()
        return data.decode("utf-8-sig").replace("\r\n", "\n")

    def exists(self, rel):
        try:
            self.read_text(rel)
            return True
        except Exception:                                    # noqa: BLE001 - any failure means "not readable"
            return False

    def describe(self):
        return self.stage


# configuration tables in the framework schema: input name -> (table, column order, ordering column)
CONFIG_TABLES = {"config/cdc_config.csv": ("CDC_CONFIG", CONFIG_FIELDS, "ORDINAL"),
                 "config/cdc_definition.csv": ("CDC_DEFINITION", DEFINITION_FIELDS, "LINE_NO")}


class TablePackage(StagePackage):
    """Stage package whose configuration comes from the CDC_CONFIG / CDC_DEFINITION tables of the framework schema.  Each table is rendered as
    the CSV text the loaders already validate (row order = its ordering column), so validation, digests and change detection are unchanged."""

    def __init__(self, session, stage_path, schema):
        super().__init__(session, stage_path)
        self.schema = schema

    def read_text(self, rel):
        if rel not in CONFIG_TABLES:
            return super().read_text(rel)
        table, fields, order = CONFIG_TABLES[rel]
        cols = ", ".join(f"COALESCE(TO_VARCHAR({f.upper()}), '') AS {f.upper()}" for f in fields)
        rows = self.session.sql(f"SELECT {cols} FROM {self.schema}.{table} ORDER BY {order}").collect()
        out = io.StringIO()
        w = csv.writer(out, lineterminator="\n")
        w.writerow(fields)
        w.writerows([r[f.upper()] for f in fields] for r in rows)
        return out.getvalue()

    def describe(self):
        return f"{self.schema}.CDC_CONFIG, {self.schema}.CDC_DEFINITION; files from {self.stage}"


def read_csv_text(text, label):
    rows = list(csv.reader(io.StringIO(text)))
    if not rows:
        raise EngineError(f"{label}: empty file")
    return rows[0], [dict(zip(rows[0], r)) for r in rows[1:] if any(c.strip() for c in r)]


# ------------------------------------------------------------------ global configuration (cdc_config.csv)
# what a DRIVER row that does not pass its source_filter becomes: kept and flagged deleted, or removed from the target
FILTER_ACTIONS = ("FLAG_DELETED", "REMOVE")
# Filter rule: a filter is local (its own source's columns only), source-driven and incrementally decidable (the row alone decides, so it is
# rechecked only when that row changes).  Only these deterministic scalar functions are accepted; operators (AND/OR/NOT, comparisons, IN, LIKE,
# ILIKE, BETWEEN, IS [NOT] NULL) and fixed literals need no function.  Time values (CURRENT_DATE, ...) are refused: rows would age without a change.
FILTER_FUNCTIONS = ("TRIM", "NULLIF", "UPPER", "COALESCE", "TO_VARCHAR", "LENGTH", "CHR", "REGEXP_LIKE")
_TIME_VALUES = re.compile(r"\b(CURRENT_DATE|CURRENT_TIMESTAMP|CURRENT_TIME|LOCALTIMESTAMP|LOCALTIME|SYSDATE|GETDATE|SYSTIMESTAMP)\b", re.I)
_ENUMS = {
    "REFRESH_MODE": ("AUTO", "INCREMENTAL", "FULL", "CUSTOM_INCREMENTAL"),
    "INITIALIZE": ("ON_CREATE", "ON_SCHEDULE"),
    "QUOTE_SOURCE_COLUMNS": ("TRUE", "FALSE"),
}
# value -> reason when the value is valid for the CSV contract but the engine does not implement it (explicit blocker)
_UNSUPPORTED = {
    "DEFAULT_JOIN_TYPE": {"INNER": "INNER joins are not implemented; only LEFT is"},
}
_ALLOWED_VALUES = {
    "PARENT_DELETE_POLICY": ("KEEP_LIVE_BLANK_ENRICHMENT", "PROPAGATE_DELETE"),
    "FILTER_ACTION": FILTER_ACTIONS,
    "MISSING_PARENT_POLICY": ("KEEP_CHILD",),
    "DEFAULT_JOIN_TYPE": ("LEFT", "INNER"),
    "DEFAULT_DEDUPLICATION": ("LATEST_TIMESTAMP",),
    "RETAIN_DELETED_ROWS": ("TRUE",),
}
_NAME_KEYS = ("SOURCE_DATABASE", "SOURCE_SCHEMA", "WAREHOUSE")
_COLUMN_KEYS = ("INSERTED_AT", "DT_INSERTED_AT", "UPDATED_AT", "DT_UPDATED_AT", "DELETED_FLAG", "DT_DELETED_FLAG")
_OPTIONAL_DEFAULTS = {"ROLE": "SYSADMIN", "CONNECTION": "DEFAULT"}
REQUIRED_KEYS = (_NAME_KEYS + ("SOURCE_NAME", "FILE_NAME", "TARGET_LAG", "REFRESH_MODE",
                               "INITIALIZE", "QUOTE_SOURCE_COLUMNS") + _COLUMN_KEYS +
                 ("PARENT_DELETE_POLICY", "FILTER_ACTION", "MISSING_PARENT_POLICY", "DEFAULT_JOIN_TYPE", "DEFAULT_DEDUPLICATION",
                  "RETAIN_DELETED_ROWS"))


def load_config(text):
    """Return (config dict, blockers).  The CSV structure is preserved; every value is validated, none is defaulted
    silently except ROLE and CONNECTION, whose documented defaults are applied and reported."""
    blockers, cfg, types = [], OrderedDict(), {}
    header, rows = read_csv_text(text, "cdc_config.csv")
    if header != CONFIG_FIELDS:
        return cfg, [blocker("CFG_HEADER", f"cdc_config.csv header must be {','.join(CONFIG_FIELDS)}")]
    for r in rows:
        k = r["config_key"].strip()
        if k in cfg:
            blockers.append(blocker("CFG_DUPLICATE_KEY", f"cdc_config.csv: duplicate key {k}"))
        cfg[k] = r["config_value"].strip()
        types[k] = (r["data_type"] or "").strip()
    known = set(REQUIRED_KEYS) | set(_OPTIONAL_DEFAULTS)
    for k in cfg:
        if k in ("TARGET_DATABASE", "TARGET_SCHEMA"):
            blockers.append(blocker("CFG_UNKNOWN_KEY", f"cdc_config.csv: {k} moved to cdc_definition.csv (target_database / target_schema, per target table); remove it from the configuration"))
        elif k not in known:
            blockers.append(blocker("CFG_UNKNOWN_KEY", f"cdc_config.csv: unknown key {k}; the engine does not ignore configuration it does not understand"))
    for k in REQUIRED_KEYS:
        if k not in cfg:
            blockers.append(blocker("CFG_MISSING_KEY", f"cdc_config.csv: required key {k} is missing"))
    for k, v in _OPTIONAL_DEFAULTS.items():
        if k not in cfg or not cfg[k]:
            cfg[k] = v
    if blockers:
        return cfg, blockers

    def bad(code, msg):
        blockers.append(blocker(code, msg))

    for k in _NAME_KEYS:
        if not cfg[k] or not valid_object_name(cfg[k]):
            bad("CFG_VALUE", f"{k}: {cfg[k]!r} is not a valid Snowflake object name")
    for k in _COLUMN_KEYS:
        if not valid_column_name(cfg[k]):
            bad("CFG_VALUE", f"{k}: {cfg[k]!r} is not a valid column name")
    for k in ("QUOTE_SOURCE_COLUMNS",):
        if cfg[k].upper() not in _ENUMS[k]:
            bad("CFG_VALUE", f"{k}: {cfg[k]!r} must be one of {', '.join(_ENUMS[k])}")
    for k, allowed in _ALLOWED_VALUES.items():
        v = cfg[k].upper()
        if v not in allowed:
            bad("CFG_VALUE", f"{k}: {cfg[k]!r} must be one of {', '.join(allowed)}")
        elif v in _UNSUPPORTED.get(k, {}):
            bad("CFG_UNSUPPORTED", f"{k}={v}: {_UNSUPPORTED[k][v]}")
    if cfg["ROLE"].upper() in FORBIDDEN_ROLES:
        bad("CFG_ROLE", f"ROLE {cfg['ROLE']} is an account-administrator role and is refused")
    for p in refresh_problems({k: cfg[k] for k in TARGET_SETTINGS.values()}):
        bad("CFG_VALUE", p)
    for k, n in (("SOURCE_NAME", 50), ("FILE_NAME", 100)):
        if len(cfg[k]) > n or not cfg[k]:
            bad("CFG_VALUE", f"{k} must be 1-{n} characters")
        if not valid_type(types.get(k, "")):
            bad("CFG_VALUE", f"{k}: data_type {types.get(k)!r} is not a valid type with explicit length")
    cfg["_TYPES"] = {k: types[k] for k in ("SOURCE_NAME", "FILE_NAME")}     # column types of the constant metadata columns
    return cfg, blockers


def refresh_problems(s):
    """Problems of one set of refresh settings {TARGET_LAG, REFRESH_MODE, INITIALIZE, PARENT_DELETE_POLICY} (global or effective per target)."""
    out = []
    for k in ("REFRESH_MODE", "INITIALIZE"):
        if s[k].upper() not in _ENUMS[k]:
            out.append(f"{k}: {s[k]!r} must be one of {', '.join(_ENUMS[k])}")
    if s["PARENT_DELETE_POLICY"].upper() not in _ALLOWED_VALUES["PARENT_DELETE_POLICY"]:
        out.append(f"PARENT_DELETE_POLICY: {s['PARENT_DELETE_POLICY']!r} must be one of {', '.join(_ALLOWED_VALUES['PARENT_DELETE_POLICY'])}")
    if s["TARGET_LAG"].upper() != "DOWNSTREAM":
        secs = parse_lag_seconds(s["TARGET_LAG"])
        if secs is None:
            out.append(f"TARGET_LAG {s['TARGET_LAG']!r} must be DOWNSTREAM or look like '15 minutes'")
        elif secs < 60:
            out.append("TARGET_LAG must be at least 1 minute")
    if s["REFRESH_MODE"].upper() == "CUSTOM_INCREMENTAL" and s["INITIALIZE"].upper() != "ON_SCHEDULE":
        out.append("INITIALIZE must be ON_SCHEDULE when REFRESH_MODE is CUSTOM_INCREMENTAL (Snowflake supports no other value)")
    return out


# ------------------------------------------------------------------ business definition (cdc_definition.csv)
def target_location(rows):
    """(database, schema) a target is created in: the first non-blank value on its rows (load_definition rejects conflicts and gaps)."""
    db = next((r["target_database"] for r in rows if r.get("target_database")), "")
    sch = next((r["target_schema"] for r in rows if r.get("target_schema")), "")
    return db, sch


def loc_sql(loc):
    return ".".join(ident(x) for x in loc)


def loc_key(loc):
    return ".".join(loc).replace('"', "").upper()


def load_definition(text):
    """Return (OrderedDict target -> enabled rows in file order, global blockers, counts)."""
    header, rows = read_csv_text(text, "cdc_definition.csv")
    if header != DEFINITION_FIELDS:
        return OrderedDict(), [blocker("DEF_HEADER", f"cdc_definition.csv must have exactly these {len(DEFINITION_FIELDS)} attributes in order: " + ",".join(DEFINITION_FIELDS))], {}
    targets, blockers, disabled = OrderedDict(), [], 0
    for n, r in enumerate(rows, start=2):
        r = {k: (v or "").strip() for k, v in r.items()}
        r["_line"] = n
        flag = r["target_mapping_enabled"].upper()
        if flag not in ("TRUE", "FALSE"):
            blockers.append(blocker("DEF_ENABLED", f"line {n}: target_mapping_enabled must be TRUE or FALSE, got {r['target_mapping_enabled']!r}", r["target_table"] or None))
            continue
        if not r["target_table"] or not valid_object_name(r["target_table"]):
            blockers.append(blocker("DEF_TARGET", f"line {n}: target_table {r['target_table']!r} is not a valid object name"))
            continue
        if flag == "FALSE":
            disabled += 1
            continue
        targets.setdefault(r["target_table"], []).append(r)
    for t, trs in targets.items():                            # target_database / target_schema: one value per target, written on at least one of its rows
        for col in ("target_database", "target_schema"):
            vals = {r[col] for r in trs if r[col]}
            if not vals:
                blockers.append(blocker("DEF_LOCATION", f"{col} is not given on any enabled row of {t}; every target declares where it is created", t))
            elif len(vals) > 1:
                blockers.append(blocker("DEF_LOCATION", f"{col} of {t} has conflicting values: {', '.join(sorted(vals))}", t))
            elif not valid_object_name(next(iter(vals))):
                blockers.append(blocker("DEF_LOCATION", f"{col} {next(iter(vals))!r} of {t} is not a valid Snowflake object name", t))
        for col in TARGET_SETTINGS:                           # optional per-target settings: at most one value per target
            vals = {r[col].upper() for r in trs if r[col]}
            if len(vals) > 1:
                blockers.append(blocker("DEF_SETTING", f"{col} of {t} has conflicting values: {', '.join(sorted(vals))}", t))
    return targets, blockers, {"rows": len(rows), "disabled_rows": disabled}


def target_settings(cfg, rows):
    """Effective refresh settings of one target: its cdc_definition.csv value, else the global cdc_config.csv value."""
    return {key: next((r[col] for r in rows if r.get(col)), cfg[key]) for col, key in TARGET_SETTINGS.items()}


class Obj:
    """One source instance of a target: identity is (alias, branch).  ``branch`` is the DRIVER/BRIDGE instance its join chain starts from."""

    def __init__(self, alias, base, role, keys, join, line):
        self.alias, self.base, self.role, self.keys, self.join, self.line = alias, base, role, keys, join, line
        self.pairs, self.parent, self.branch, self.iid, self.is_dt = [], None, None, alias, False
        self.filter, self.filter_action = "", ""                # source_filter ({column} condition) and, for a driver, its filter_action

    def __repr__(self):
        return f"Obj({self.iid}:{self.base}:{self.role})"


class TargetModel:
    def __init__(self, name, rows):
        self.name, self.rows = name, rows
        self.loc = target_location(rows)                      # (database, schema) the target is created in
        self.objects = OrderedDict()                          # iid -> Obj
        self.branches = []                                    # driver Objs, one per independent branch
        self.mappings = []                                    # rows that produce a target attribute
        self.blockers = []
        self.dt_sources = set()                               # base names that are registered targets

    @property
    def driver(self):
        return self.branches[0].iid if len(self.branches) == 1 else None

    def instances(self, alias):
        return [o for o in self.objects.values() if o.alias.upper() == alias.upper()]

    def block(self, code, msg):
        self.blockers.append(blocker(code, msg, self.name))


def parse_source(text):
    m = re.fullmatch(r"\s*([A-Za-z0-9_$]+)(?:\s+AS\s+([A-Za-z_][A-Za-z0-9_$]*))?\s*", text or "", re.I)
    if not m:
        return None, None
    return m.group(1), m.group(2) or m.group(1)


_JOIN_TERM = re.compile(r"\s*([A-Za-z_]\w*)\.([A-Za-z_]\w*)\s*=\s*([A-Za-z_]\w*)\.([A-Za-z_]\w*)\s*$")


def parse_join(obj, text, aliases):
    """Return ([(parent_alias, parent_col, own_col)], problems) for 'parent.col = alias.col [AND ...]'.  ``aliases`` maps UPPER alias -> alias."""
    pairs, problems = [], []
    for term in re.split(r"\s+AND\s+", text.strip(), flags=re.I):
        m = _JOIN_TERM.match(term)
        if not m:
            problems.append(f"join condition term {term.strip()!r} is not a qualified equality")
            continue
        a1, c1, a2, c2 = m.groups()
        own1, own2 = a1.upper() == obj.alias.upper(), a2.upper() == obj.alias.upper()
        if own1 == own2:
            problems.append(f"join term {term.strip()!r} must relate the declared source {obj.alias} to exactly one other source")
            continue
        parent, pcol, ocol = (a2, c2, c1) if own1 else (a1, c1, c2)
        if parent.upper() not in aliases:
            problems.append(f"join term {term.strip()!r} references undeclared source {parent}")
            continue
        pairs.append((aliases[parent.upper()], pcol, ocol))
    return pairs, problems


_SQL_WORDS = set("""
LOCALTIMESTAMP LOCALTIME
ALL AND ANY AS ASC BETWEEN BY CASE CAST CURRENT_DATE CURRENT_TIME CURRENT_TIMESTAMP DESC DISTINCT ELSE END ESCAPE EXISTS FALSE
FILTER FIRST FOLLOWING FROM IGNORE ILIKE IN INTERVAL IS LAST LIKE NOT NULL NULLS OR OVER PARTITION PRECEDING RANGE RESPECT RLIKE
ROWS SELECT THEN TRUE UNBOUNDED WHEN WHERE WITHIN GROUP ORDER
YEAR YEARS QUARTER MONTH MONTHS WEEK WEEKS DAY DAYS HOUR HOURS MINUTE MINUTES SECOND SECONDS MILLISECOND MICROSECOND NANOSECOND
DAYOFWEEK DAYOFYEAR EPOCH DOW DOY YY YYYY MM DD HH MI SS
NUMBER NUMERIC DECIMAL INT INTEGER BIGINT SMALLINT FLOAT DOUBLE REAL VARCHAR CHAR CHARACTER STRING TEXT BINARY BOOLEAN DATE
TIME TIMESTAMP TIMESTAMP_NTZ TIMESTAMP_LTZ TIMESTAMP_TZ VARIANT OBJECT ARRAY GEOGRAPHY
""".split())


def expression_refs(expr):
    """Bare identifiers an expression refers to (excluding literals, {placeholders}, functions, casts, keywords)."""
    masked = mask_sql(expr)
    masked = re.sub(r"\{[^}]*\}", " ", masked)
    masked = re.sub(r"::\s*[A-Za-z_]\w*(\s*\(\s*\d+\s*(,\s*\d+\s*)?\))?", " ", masked)
    refs = set()
    for m in re.finditer(r'"([^"]+)"', masked):
        refs.add(m.group(1))
    masked = re.sub(r'"[^"]*"', " ", masked)
    for m in re.finditer(r"(?<![\w$.])([A-Za-z_][\w$]*)(?![\w$])(?!\s*\()", masked):
        w = m.group(1)
        if w.upper() not in _SQL_WORDS:
            refs.add(w)
    return refs


def unsafe_expression(expr):
    masked = mask_sql(expr)
    if ";" in masked or "--" in expr.replace("'--'", "") or "/*" in expr:
        return "contains a statement separator or comment"
    return None


def _norm_join(j):
    return re.sub(r"\s+", "", j or "").upper()


def resolve_target(name, rows, cfg, registered):
    """Resolve the declared source instances, branches, relationships and mappings of one target.  Collects every problem it can find.

    Identity of a source is (alias, branch): the same alias may be declared under different independent DRIVER branches with different joins
    (branch-specific lookups); two declarations in the SAME branch with different definitions are a conflict.
    """
    m = TargetModel(name, rows)
    m.dt_sources = {b.upper() for b in registered}
    m.settings = target_settings(cfg, rows)
    for p in refresh_problems(m.settings):
        m.block("DEF_SETTING", p)
    if loc_key(m.loc) == f"{cfg['SOURCE_DATABASE']}.{cfg['SOURCE_SCHEMA']}".upper():
        m.block("DEF_LOCATION", f"target {m.loc[0]}.{m.loc[1]} is the raw source schema; source and target schema must differ")
    decl = OrderedDict()                                      # (ALIAS_UPPER, normalised join) -> Obj
    for r in rows:
        line = r["_line"]
        if not r["source_table"]:
            if r["source_object_role"] or r["source_primary_key"] or r["join_condition"] or r["source_filter"] or r["filter_action"]:
                m.block("DEF_SOURCE", f"line {line}: role, key, join or filter given without a source_table")
            continue
        base, alias = parse_source(r["source_table"])
        if base is None:
            m.block("DEF_SOURCE", f"line {line}: source_table {r['source_table']!r} must be 'table' or 'table AS alias'")
            continue
        role = r["source_object_role"].upper()
        if not role:
            if r["source_primary_key"] or r["join_condition"] or r["source_filter"] or r["filter_action"]:
                m.block("DEF_SOURCE", f"line {line}: key, join or filter given on {alias} without a source_object_role (declare it on the source's declaration row)")
            continue
        if role not in ROLES:
            m.block("DEF_ROLE", f"line {line}: source_object_role {r['source_object_role']!r} must be one of {', '.join(ROLES)}")
            continue
        keys = tuple(k.strip() for k in r["source_primary_key"].split(",") if k.strip())
        if not keys:
            m.block("DEF_KEY", f"line {line}: source {alias} needs source_primary_key; keys are never inferred")
            continue
        if not all(valid_column_name(k) for k in keys):
            m.block("DEF_KEY", f"line {line}: source_primary_key {r['source_primary_key']!r} has an invalid column name")
            continue
        join = r["join_condition"]
        k = (alias.upper(), _norm_join(join))
        prev = decl.get(k)
        if prev is not None:
            if (prev.base, prev.role, prev.keys) != (base, role, keys) or (r["source_filter"] and r["source_filter"] != prev.filter) \
                    or (r["filter_action"] and r["filter_action"].upper() != prev.filter_action):
                m.block("DEF_CONFLICT", f"line {line}: conflicting definitions of source {alias} with the same join (first declared on line {prev.line})")
            continue
        clash = [o for o in decl.values() if o.alias.upper() == alias.upper() and (o.role in ("DRIVER", "BRIDGE") or role in ("DRIVER", "BRIDGE"))]
        if clash:
            m.block("DEF_CONFLICT", f"line {line}: conflicting definitions of source {alias} (first declared on line {clash[0].line}); a driver alias is unique")
            continue
        decl[k] = o = Obj(alias, base, role, keys, join, line)
        o.filter, o.filter_action = r["source_filter"], r["filter_action"].upper()
        if o.filter:
            why = unsafe_expression(o.filter)
            refs = sorted(expression_refs(o.filter))
            if why:
                m.block("DEF_FILTER", f"line {line}: source_filter of {alias} {why}")
            elif refs:
                m.block("DEF_FILTER", f"line {line}: source_filter of {alias} has bare identifiers {refs}; reference its columns as {{column}}")
            elif not re.search(r"\{[^{}]+\}", o.filter):
                m.block("DEF_FILTER", f"line {line}: source_filter of {alias} reads no column of the source")
            masked = re.sub(r"\{[^{}]*\}", " ", mask_sql(o.filter))
            if re.search(r"\bSELECT\b", masked, re.I):
                m.block("DEF_FILTER", f"line {line}: source_filter of {alias} contains a subquery: filters are local to their source")
            funcs = sorted({f.upper() for f in re.findall(r"([A-Za-z_][\w$]*)\s*\(", masked)} - set(FILTER_FUNCTIONS) - _SQL_WORDS)
            if _TIME_VALUES.search(masked):
                m.block("DEF_FILTER", f"line {line}: source_filter of {alias} uses {_TIME_VALUES.search(masked).group(1).upper()}: a time-based filter is not "
                                      f"incrementally decidable; compare with a fixed literal instead")
            if funcs:
                m.block("DEF_FILTER", f"line {line}: source_filter of {alias} uses {', '.join(funcs)}; only {', '.join(FILTER_FUNCTIONS)} are allowed in a filter")
            if any("." in t for t in re.findall(r"\{([^{}]+)\}", o.filter)):
                m.block("DEF_FILTER", f"line {line}: source_filter of {alias} must read only its own columns as {{column}} (no {{alias.column}}): "
                                      f"filters are local to their source")
        if o.filter_action:
            if o.filter_action not in FILTER_ACTIONS:
                m.block("DEF_FILTER", f"line {line}: filter_action {r['filter_action']!r} must be one of {', '.join(FILTER_ACTIONS)}")
            elif not o.filter or role not in ("DRIVER", "BRIDGE"):
                m.block("DEF_FILTER", f"line {line}: filter_action applies only to a DRIVER or BRIDGE source that has a source_filter")
        if o.filter and role in ("DRIVER", "BRIDGE") and not o.filter_action:
            o.filter_action = cfg["FILTER_ACTION"].upper()
    by_alias = defaultdict(list)
    for o in decl.values():
        by_alias[o.alias.upper()].append(o)
    aliases = {a: lst[0].alias for a, lst in by_alias.items()}
    for o in decl.values():
        o.is_dt = o.base.upper() in m.dt_sources
    drivers = [o for o in decl.values() if o.role in ("DRIVER", "BRIDGE")]
    if not drivers:
        m.block("DEF_DRIVER", "no DRIVER (or BRIDGE) source is declared")
    for d in drivers:
        d.branch = d
        if d.join:
            m.block("DEF_JOIN", f"driver {d.alias} cannot have a join_condition")
    m.branches = drivers
    if len(drivers) > 1 and any(o.filter for o in decl.values()):
        m.block("DEF_FILTER", "source_filter is not allowed on a target with several drivers: it would add a multi-driver dependency")
    pending = []
    for o in decl.values():
        if o.role in ("DRIVER", "BRIDGE"):
            continue
        if not o.join:
            m.block("DEF_JOIN", f"source {o.alias} ({o.role}) has no join_condition")
            continue
        o.pairs, problems = parse_join(o, o.join, aliases)
        for p in problems:
            m.block("DEF_JOIN", f"source {o.alias}: {p}")
        parents = {p for p, _, _ in o.pairs}
        if len(parents) > 1:
            m.block("PATTERN_UNSUPPORTED", f"source {o.alias}: a join to several parents ({', '.join(sorted(parents))}) is not implemented")
        elif parents:
            if next(iter(parents)).upper() == o.alias.upper():
                m.block("DEF_JOIN", f"source {o.alias} joins to itself")
            else:
                pending.append(o)
    # branch resolution: a source belongs to the branch of the parent its join chain starts from
    stuck_codes = {b["code"] for b in m.blockers}
    while pending:
        progress = False
        for o in list(pending):
            pa = next(iter({p for p, _, _ in o.pairs}))
            cands = by_alias[pa.upper()]
            if len(cands) > 1:
                m.block("DEF_AMBIGUOUS_BRANCH", f"source {o.alias}: it joins to {pa}, which is declared in several branches; the branch cannot be determined from the join")
                pending.remove(o)
                progress = True
                continue
            if cands[0].branch is None:
                continue
            o.parent, o.branch = cands[0], cands[0].branch
            pending.remove(o)
            progress = True
        if not progress:
            break
    for o in pending:
        m.block("DEF_JOIN", f"source {o.alias} is disconnected from every driver or part of a join cycle")
    resolved = [o for o in decl.values() if o.branch is not None]
    seen_ab = {}
    for o in resolved:
        key = (o.alias.upper(), o.branch.alias.upper())
        if key in seen_ab:
            m.block("DEF_CONFLICT", f"line {o.line}: source {o.alias} is declared twice with different joins inside the same branch {o.branch.alias} "
                                    f"(first on line {seen_ab[key].line}); declare a repeated source under its own alias with 'table AS alias'")
        seen_ab[key] = o
    for o in resolved:
        multi_alias = len(by_alias[o.alias.upper()]) > 1
        o.iid = f"{o.alias}@{o.branch.alias}" if multi_alias else o.alias
    for o in resolved:
        o.pairs = [(by_alias[p.upper()][0].iid if len(by_alias[p.upper()]) == 1 else p, pc, oc) for p, pc, oc in o.pairs]
    m.objects = OrderedDict((o.iid, o) for o in resolved)
    for o in m.objects.values():
        if o.role == "LOOKUP" and o.pairs and set(c for _, _, c in o.pairs) != set(o.keys):
            m.block("DEF_KEY", f"lookup {o.alias}: the join must cover exactly its source_primary_key {','.join(o.keys)}")
        if o.role == "CHILD" and o.parent is not None and o.parent is not o.branch:
            m.block("PATTERN_UNSUPPORTED", f"child {o.alias}: aggregation of a child under {o.parent.alias} (not the driver) is not implemented")
    # rows -> source instance (and so branch)
    for r in rows:
        r["_obj"] = None
        if not r["source_table"]:
            continue
        base, alias = parse_source(r["source_table"])
        if base is None:
            continue
        cands = [o for o in m.objects.values() if o.alias.upper() == alias.upper()]
        if r["source_object_role"] and r["source_primary_key"]:
            hit = decl.get((alias.upper(), _norm_join(r["join_condition"])))
            r["_obj"] = hit if hit is not None and hit.iid in m.objects else None
        elif len(cands) == 1:
            r["_obj"] = cands[0]
        elif len(cands) > 1:
            m.block("DEF_AMBIGUOUS_BRANCH", f"line {r['_line']}: source {alias} is declared in several branches ({', '.join(c.branch.alias for c in cands)}); "
                                            f"repeat its role, source_primary_key and join_condition on this row to select the branch")
        elif not any(b["code"] in ("DEF_JOIN", "DEF_SOURCE") for b in m.blockers):
            m.block("DEF_UNDECLARED", f"line {r['_line']}: source {alias} is used but never declared with a role and source_primary_key")
    # mappings
    base_names, tmap = {}, {"COLUMN": ("DRIVER", "BRIDGE"), "ENRICH": ("LOOKUP",), "AGGREGATE": ("CHILD",)}
    deferred_names, name_types = set(), {}
    multi = len(m.branches) > 1
    for r in rows:
        line, typ, attr = r["_line"], r["target_mapping_type"].upper(), r["target_attributes"]
        if not typ:
            if attr or r["source_attribute"] or r["target_expression"] or r["cte_file"]:
                m.block("DEF_RELATIONSHIP_ROW", f"line {line}: a row without target_mapping_type is a relationship-only row and must have blank "
                                                f"target_attributes, source_attribute, target_expression and cte_file (found target attribute {attr or '-'}); "
                                                f"the row is not silently corrected")
            elif not (r["source_table"] and r["source_object_role"]):
                m.block("DEF_RELATIONSHIP_ROW", f"line {line}: relationship-only row must declare a source and a source_object_role")
            continue
        if typ not in MAPPING_TYPES:
            m.block("DEF_MAPPING_TYPE", f"line {line}: target_mapping_type {r['target_mapping_type']!r} must be one of {', '.join(MAPPING_TYPES)}")
            continue
        if not attr or not valid_column_name(attr):
            m.block("DEF_ATTRIBUTE", f"line {line}: target_attributes {attr!r} is not a valid column name")
            continue
        if attr.upper() in META_COLUMNS:
            m.block("DEF_ATTRIBUTE", f"line {line}: {attr} is reserved framework metadata and is appended automatically")
        m.mappings.append(r)
        if r["target_data_type"] and not valid_type(r["target_data_type"]):
            m.block("DEF_TYPE", f"line {line}: target_data_type {r['target_data_type']!r} is not a valid type with explicit length/precision")
        if r["target_expression"]:
            why = unsafe_expression(r["target_expression"])
            if why:
                m.block("DEF_EXPRESSION", f"line {line}: target_expression {why}")
        o = r["_obj"]
        if typ in tmap:
            if not r["source_table"]:
                if typ != "COLUMN":
                    m.block("DEF_SOURCE", f"line {line}: {typ} mapping {attr} needs a source_table")
                elif multi:
                    m.block("DEF_SOURCE", f"line {line}: COLUMN mapping {attr} must name its source in a target with several drivers (it belongs to one branch)")
                elif m.branches:
                    r["_obj"] = o = m.branches[0]
            if o is not None and o.role not in tmap[typ]:
                m.block("DEF_ROLE_MISMATCH", f"line {line}: {typ} mapping {attr} cannot read {o.alias}, whose role is {o.role} "
                                             f"(COLUMN: DRIVER/BRIDGE, ENRICH: LOOKUP, AGGREGATE: CHILD)")
            if not r["source_attribute"] and not r["target_expression"]:
                m.block("DEF_MAPPING", f"line {line}: {typ} mapping {attr} needs source_attribute or target_expression")
            if typ == "AGGREGATE" and not r["target_expression"]:
                m.block("DEF_MAPPING", f"line {line}: AGGREGATE mapping {attr} needs a target_expression such as SUM({{col}})")
            branch = o.branch.iid if o is not None and o.branch is not None else None
            r["_branch"] = branch
            slot = base_names.setdefault(attr.upper(), {})
            if branch in slot:
                m.block("DEF_ATTRIBUTE", f"line {line}: duplicate target attribute {attr}" + (f" within branch {o.branch.alias}" if multi else ""))
            slot[branch] = r
        else:
            r["_branch"] = None
            if attr.upper() in deferred_names:
                m.block("DEF_ATTRIBUTE", f"line {line}: duplicate target attribute {attr}")
            deferred_names.add(attr.upper())
            if typ in ("DERIVED", "TRANSFORM"):
                if r["source_table"] or r["source_attribute"] or r["cte_file"]:
                    m.block("DEF_MAPPING", f"line {line}: {typ} mapping {attr} must not name a source, source_attribute or cte_file")
                if not r["target_expression"] or not r["target_data_type"]:
                    m.block("DEF_MAPPING", f"line {line}: {typ} mapping {attr} needs target_expression and target_data_type")
                elif "{" in r["target_expression"]:
                    m.block("DEF_EXPRESSION", f"line {line}: {typ} expression must use resolved target attribute names, not {{placeholders}}")
            else:
                if not r["cte_file"] or Path(r["cte_file"]).name != r["cte_file"]:
                    m.block("DEF_CTE", f"line {line}: CTE mapping {attr} needs a plain cte_file name")
                if not r["source_attribute"] or not r["target_data_type"] or r["target_expression"] or r["source_table"]:
                    m.block("DEF_CTE", f"line {line}: CTE mapping {attr} needs source_attribute (the CTE output) and target_data_type, and no source_table/target_expression")
        if r["target_data_type"]:
            name_types.setdefault(attr.upper(), set()).add(norm_type(r["target_data_type"]))
    for n, slot in base_names.items():
        if n in deferred_names:
            m.block("DEF_ATTRIBUTE", f"duplicate target attribute {n}: mapped from a source and also derived")
    for n, ts in name_types.items():
        if len(ts) > 1:
            m.block("TYPE_INCOMPATIBLE", f"target attribute {n} is mapped with incompatible data types across branches: {', '.join(sorted(ts))}")
    if not m.mappings and not m.blockers:
        m.block("DEF_MAPPING", "the target has no enabled mapping")
    return m


# ------------------------------------------------------------------ dependency hierarchy
def build_hierarchy(models):
    """Dynamic-table dependency graph from resolved models: levels, topological order, lineage, cycles, impact helpers.

    ``models`` maps target name -> TargetModel.  Edges are only drawn to other registered targets; everything else is a raw source.
    """
    index = {n.upper(): n for n in models}
    deps = {n: sorted({index[o.base.upper()] for o in m.objects.values() if o.base.upper() in index}) for n, m in models.items()}
    raw = {n: sorted({o.base for o in m.objects.values() if o.base.upper() not in index}) for n, m in models.items()}
    levels, cycles, remaining = {}, [], set(models)
    while remaining:
        ready = sorted(n for n in remaining if all(d in levels for d in deps[n]))
        if not ready:
            break
        for n in ready:
            levels[n] = 1 + max((levels[d] for d in deps[n]), default=-1)
        remaining -= set(ready)
    if remaining:
        cycles = _find_cycles(deps, remaining)
    order = sorted(levels, key=lambda n: (levels[n], n))
    dependents = {n: sorted(k for k, d in deps.items() if n in d) for n in models}

    def up(n, seen=None):
        seen = set() if seen is None else seen
        for d in deps[n]:
            if d not in seen:
                seen.add(d)
                up(d, seen)
        return seen

    def down(n, seen=None):
        seen = set() if seen is None else seen
        for d in dependents[n]:
            if d not in seen:
                seen.add(d)
                down(d, seen)
        return seen

    lineage = {n: sorted({r for u in (up(n) | {n}) for r in raw[u]}) for n in order}
    return {
        "order": order, "levels": {n: levels[n] for n in order}, "dependencies": {n: deps[n] for n in sorted(deps)},
        "dependents": {n: dependents[n] for n in sorted(dependents)}, "raw_sources": {n: raw[n] for n in sorted(raw)},
        "raw_lineage": {n: lineage[n] for n in order},
        "upstream_closure": {n: sorted(up(n)) for n in order}, "downstream_impact": {n: sorted(down(n)) for n in order},
        "downstream_candidates": sorted(n for n in order if dependents[n]),
        "downstream_candidates_note": "Candidates only: intermediate tables with dependents may use TARGET_LAG = DOWNSTREAM after the "
                                      "absence of external consumers and independent freshness SLAs is confirmed. Never applied automatically.",
        "cycles": cycles,
    }


def _find_cycles(deps, nodes):
    cycles, seen = [], set()

    def walk(n, path):
        if n in path:
            cyc = path[path.index(n):] + [n]
            key = tuple(sorted(set(cyc)))
            if key not in seen:
                seen.add(key)
                cycles.append(cyc)
            return
        for d in deps.get(n, []):
            if d in nodes:
                walk(d, path + [n])

    for n in sorted(nodes):
        walk(n, [])
    return cycles


def closure_for(hier, target):
    """Targets BUILD/DEPLOY must handle for ``target`` ('ALL' = everything), in creation order."""
    if target == "ALL":
        return list(hier["order"])
    wanted = set(hier["upstream_closure"][target]) | {target}
    return [n for n in hier["order"] if n in wanted]


# ------------------------------------------------------------------ custom CTE files
_OUTPUT_RE = re.compile(r"^\s*--\s*OUTPUT:\s*([A-Za-z_][A-Za-z0-9_$]*)\s+(.+?)\s*$")
_RECALC_RE = re.compile(r"^\s*--\s*RECALCULATE_BY:\s*(.*?)\s*$")


def parse_cte_file(text, file):
    """Parse and validate a custom CTE file.  Returns dict(file, sql, outputs, recalc_by, errors)."""
    spec = {"file": file, "sql": "", "outputs": OrderedDict(), "recalc_by": [], "errors": []}
    for ln in text.splitlines():
        mo = _OUTPUT_RE.match(ln)
        if mo:
            spec["outputs"][mo.group(1).upper()] = mo.group(2).strip()
            continue
        mo = _RECALC_RE.match(ln)
        if mo:
            spec["recalc_by"] += [c.strip().upper() for c in mo.group(1).split(",") if c.strip()]
    body = text.strip()
    while body.endswith(";"):
        body = body[:-1].rstrip()
    spec["sql"] = body
    masked = mask_sql(body)
    if ";" in masked:
        spec["errors"].append(f"{file}: more than one statement; a CTE file is exactly one SELECT")
    if not re.match(r"\s*(WITH|SELECT)\b", masked, re.I):
        spec["errors"].append(f"{file}: must start with WITH or SELECT")
    if not re.search(r"\{\{\s*STATE\s*\}\}", body):
        spec["errors"].append(f"{file}: must read the resolved dataset through {{{{STATE}}}}")
    if not spec["outputs"]:
        spec["errors"].append(f"{file}: declare outputs with '-- OUTPUT: NAME TYPE'")
    for n, t in spec["outputs"].items():
        if not valid_type(t):
            spec["errors"].append(f"{file}: output {n} has an invalid type {t!r}")
    # isolation: the only objects it may read are {{STATE}} and CTE names it defines itself
    own = {m.group(1).upper() for m in re.finditer(r"(?:\bWITH|,)\s*([A-Za-z_]\w*)\s+AS\s*\(", masked, re.I)}
    flat = re.sub(r"\{\{\s*STATE\s*\}\}", "STATE__", masked)
    flat = re.sub(r"\b(?:EXTRACT|TRIM|SUBSTRING|OVERLAY|POSITION)\s*\([^()]*\)", " ", flat, flags=re.I)   # 'x FROM y' inside functions
    for m in re.finditer(r"\b(?:FROM|JOIN)\s+([\w$.\"{}@]+)", flat, re.I):
        ref = m.group(1)
        if ref.upper() != "STATE__" and ref.upper() not in own:
            spec["errors"].append(f"{file}: reads {ref}, which is not {{{{STATE}}}} or a CTE defined in the file (CTE files must stay isolated from physical objects)")
    return spec


# ------------------------------------------------------------------ composite key collision analysis
_INT_T = re.compile(r"^(NUMBER|NUMERIC|DECIMAL|DEC)\(\d+(,0)?\)$|^(INT|INTEGER|BIGINT|SMALLINT|TINYINT|BYTEINT)$")
_DEC_T = re.compile(r"^(NUMBER|NUMERIC|DECIMAL|DEC)\(\d+,[1-9]\d*\)$")


def type_class(t):
    t = norm_type(t)
    if _INT_T.match(t):
        return "int"
    if _DEC_T.match(t):
        return "dec"
    if t.startswith(("VARCHAR", "CHAR", "STRING", "TEXT")):
        return "str"
    if t == "DATE":
        return "date"
    if t.startswith("TIMESTAMP"):
        return "ts"
    if t == "BOOLEAN":
        return "bool"
    return "other"


def check_key_pattern(expr, types, closed):
    """Approved derived-key pattern only:  TO_VARCHAR(a) || '<delimiter>' || TO_VARCHAR(b) ...

    Components are integer / decimal / date attributes, or a branch discriminator (a string attribute whose every value is a known constant that
    contains no delimiter).  Delimiters are non-empty literals with a character other than a digit or '.'.  Anything else is not an approved
    pattern.  Actual uniqueness and NULL-key behaviour are asserted on Snowflake (TC01/TC20/TC21/TC36), not proven here."""
    masked, parts, cur, depth = mask_sql(expr), [], 0, 0
    for i, ch in enumerate(masked):
        depth += (ch == "(") - (ch == ")")
        if depth == 0 and masked[i:i + 2] == "||":
            parts.append(expr[cur:i].strip())
            cur = i + 2
    parts.append(expr[cur:].strip())
    types = {k.upper(): v for k, v in types.items()}
    closed = {k.upper(): v for k, v in closed.items()}
    problems, delimiters, discriminators = [], [], []
    if len(parts) % 2 == 0:
        problems.append("components must alternate with delimiter literals")
    for i, p in enumerate(parts):
        if i % 2:
            m = re.fullmatch(r"'((?:[^']|'')+)'", p)
            if not m or not re.search(r"[^0-9.]", m.group(1)):
                problems.append(f"{p!r} is not an approved delimiter (a literal with a character other than a digit or '.')")
            else:
                delimiters.append(m.group(1))
            continue
        m = re.fullmatch(r"(?:TO_VARCHAR\(\s*(\w+)\s*\)|CAST\(\s*(\w+)\s+AS\s+VARCHAR(?:\(\d+\))?\s*\)|(\w+))", p, re.I)
        if not m:
            problems.append(f"{p!r} is not an approved key component (TO_VARCHAR(attribute) or a discriminator)")
            continue
        name = (m.group(1) or m.group(2) or m.group(3)).upper()
        if m.group(3):
            if name in closed:
                discriminators.append(name)
            else:
                problems.append(f"{name} is used unconverted but is not a branch discriminator")
        elif type_class(types.get(name, "")) not in ("int", "dec", "date"):
            problems.append(f"{name} ({types.get(name)}) is not an integer, decimal or date attribute")
    for n in discriminators:
        if any(d in v for d in delimiters for v in closed[n]):
            problems.append(f"a value of discriminator {n} contains a delimiter")
    return problems


# ------------------------------------------------------------------ SQL generation (native Dynamic Tables)
class _Stop(Exception):
    pass


_LITERAL_CONST = re.compile(r"^\s*('((?:[^']|'')*)'|-?\d+(?:\.\d+)?)\s*$")


class Compiler:
    """Generates the native Dynamic Table SQL template of one resolved target.  Deterministic: the same inputs always give the same text.

    One resolution stage per independent DRIVER branch; several branches are combined with UNION ALL BY NAME."""

    def __init__(self, cfg, model, registry, read_cte, snapshot=None):
        self.cfg, self.m, self.registry, self.read_cte, self.snapshot = cfg, model, registry, read_cte, snapshot
        self.quote = cfg["QUOTE_SOURCE_COLUMNS"].upper() == "TRUE"
        self.settings = model.settings                       # effective TARGET_LAG / REFRESH_MODE / INITIALIZE / PARENT_DELETE_POLICY
        self.propagate = self.settings["PARENT_DELETE_POLICY"].upper() == "PROPAGATE_DELETE"
        self.ci = self.settings["REFRESH_MODE"].upper() == "CUSTOM_INCREMENTAL"

    # -- helpers
    def fail(self, code, msg):
        self.m.block(code, msg)

    def stop_if_blocked(self):
        if self.m.blockers:
            raise _Stop()

    def rcol(self, o, name):
        if o.is_dt or self.quote:
            return qcol(name)
        if not valid_column_name(name) or name[0].isdigit():
            raise EngineError(f"Invalid column name: {name!r} (a column starting with a digit needs QUOTE_SOURCE_COLUMNS=TRUE)")
        return name.upper()

    def tokens(self, expr, default):
        """[(token, source instance, column)] for the {column} / {alias.column} placeholders of ``expr`` (resolved inside default's branch)."""
        out = []
        for tok in re.findall(r"\{([^{}]+)\}", expr):
            if "." in tok:
                a, c = tok.split(".", 1)
                hit = [x for x in self.m.instances(a) if x.branch is default.branch]
                if not hit:
                    self.fail("DEF_EXPRESSION", f"expression {expr!r}: placeholder {{{tok}}} names a source that is not declared in the same branch")
                    continue
                o = hit[0]
            else:
                o, c = default, tok
            if not valid_column_name(c):
                self.fail("DEF_EXPRESSION", f"expression {expr!r}: invalid column in placeholder {{{tok}}}")
                continue
            out.append((tok, o, c))
        return out

    def fsql(self, o, prefix):
        """source_filter of ``o`` with its {column} placeholders resolved against ``prefix`` (a stage alias with a dot, or '' inside the stage)."""
        return re.sub(r"\{([^{}]+)\}", lambda mo: prefix + self.rcol(o, mo.group(1)), o.filter)

    def compile(self):
        try:
            return self._compile()
        except _Stop:
            return None
        except EngineError as e:
            self.fail("ENGINE", str(e))
            return None

    def _compile(self):
        c, m = self.cfg, self.m
        if not m.branches:
            self.fail("DEF_DRIVER", "no driver")
        self.stop_if_blocked()
        multi = len(m.branches) > 1
        sa = {iid: f"s{i}" for i, iid in enumerate(m.objects)}
        audit = {iid: [c["DT_" + x] if o.is_dt else c[x] for x in ("INSERTED_AT", "UPDATED_AT", "DELETED_FLAG")] for iid, o in m.objects.items()}
        needs = {iid: set(o.keys) | set(audit[iid]) for iid, o in m.objects.items()}
        for r in m.mappings:
            o = r["_obj"]
            if o is None:
                continue
            if r["source_attribute"] and r["target_mapping_type"].upper() != "CTE":
                needs[o.iid].add(r["source_attribute"])
            for _, so, col in self.tokens(r["target_expression"], o):
                needs[so.iid].add(col)
        for o in m.objects.values():
            for p, pc, oc in o.pairs:
                needs[p].add(pc)
                needs[o.iid].add(oc)
            for col in re.findall(r"\{([^{}.]+)\}", o.filter):     # a filter reads only its own source (resolve_target refuses {alias.column})
                if valid_column_name(col):
                    needs[o.iid].add(col)
                else:
                    self.fail("DEF_FILTER", f"source_filter of {o.alias}: invalid column in placeholder {{{col}}}")
        for iid, o in m.objects.items():
            if not o.is_dt:
                continue
            up = self.registry.get(o.base.upper())
            if up is None:
                self.fail("HIERARCHY", f"{o.base} is a registered target but has not been resolved (blocked upstream)")
                continue
            if o.keys != (up["key"],):
                self.fail("DEF_KEY", f"{o.alias}: source_primary_key {','.join(o.keys)} does not match the upstream key {up['key']} of {o.base}")
            missing = sorted(x for x in needs[iid] if x not in up["outputs"] and x.upper() not in META_COLUMNS)
            if missing:
                self.fail("UPSTREAM_COLUMN", f"{o.base} does not provide {', '.join(missing)}")
        self.stop_if_blocked()

        def q(iid, k):
            return f"{sa[iid]}.{self.rcol(m.objects[iid], k)}"

        stages, deleted, versions, raw_req, locs = [], {}, {}, {}, {}
        dt_req = {}
        for iid, o in m.objects.items():
            if o.is_dt:
                dt_req.setdefault(o.base.upper(), set()).update(x for x in needs[iid] if x.upper() not in META_COLUMNS)
        for iid, o in m.objects.items():
            ins_c, upd_c, flag_c = audit[iid]
            cols = ", ".join(self.rcol(o, x) for x in sorted(needs[iid]))
            if o.is_dt:
                up_loc = (self.registry.get(o.base.upper()) or {}).get("loc") or loc_sql(m.loc)
                loc = up_loc + "." + ident(o.base)
            else:
                loc = LOC_SRC + "." + src_ident(o.base, self.quote)
            locs[iid] = loc
            sql = f"SELECT {cols} FROM {loc}"
            if not o.is_dt:
                raw_req.setdefault(o.base, set()).update(needs[iid])
                part = ", ".join(self.rcol(o, k) for k in o.keys)
                sql += (f" QUALIFY ROW_NUMBER() OVER (PARTITION BY {part} ORDER BY {self.rcol(o, upd_c)} DESC NULLS LAST, "
                        f"{self.rcol(o, flag_c)} DESC NULLS LAST, HASH({cols})) = 1")
            if o.filter and o.role in ("LOOKUP", "CHILD"):    # after the latest version per key: a filtered-out lookup is a missing parent, a child is not aggregated
                sql = f"SELECT * FROM ({sql}) WHERE COALESCE({self.fsql(o, '')},FALSE)"
            stages.append(f"{sa[iid]} AS ({sql})")
            deleted[iid], versions[iid] = q(iid, flag_c), q(iid, upd_c)
        src_count = len(stages)                               # stages 0..src_count-1: one deduplicated current-state stage per source, in m.objects order

        agg_rows = defaultdict(list)
        for r in m.mappings:
            if r["target_mapping_type"].upper() == "AGGREGATE" and r["_obj"] is not None:
                agg_rows[r["_obj"].iid].append(r)
        attrs, joins = {}, {}
        for b in m.branches:
            joins[b.iid], joined = [], {b.iid}
            pending = [iid for iid, o in m.objects.items() if o.branch is b and iid != b.iid]
            while pending:
                progress = False
                for iid in list(pending):
                    o = m.objects[iid]
                    if o.parent.iid not in joined:
                        continue
                    parent = o.parent.iid
                    if o.role == "LOOKUP":
                        joins[b.iid].append(f"LEFT JOIN {sa[iid]} ON " + " AND ".join(f"{q(p, k)}={q(iid, l)}" for p, k, l in o.pairs))
                        if parent != b.iid:
                            deleted[iid] = f"({deleted[iid]} OR COALESCE({deleted[parent]},FALSE))"
                    else:
                        stages.append(self._aggregate_stage(o, sa, deleted, versions, agg_rows.get(iid, []), attrs, q))
                        joins[b.iid].append(f"LEFT JOIN {sa[iid]}_agg ON " + " AND ".join(f"{q(p, k)}={sa[iid]}_agg.{self.rcol(o, l)}" for p, k, l in o.pairs))
                        versions[iid] = f"{sa[iid]}_agg.V"
                    joined.add(iid)
                    pending.remove(iid)
                    progress = True
                if not progress:
                    self.fail("DEF_JOIN", "relationship graph cannot be ordered")
                    break
        self.stop_if_blocked()

        def expr(r, o):
            def sub(mo):
                tok = mo.group(1)
                if "." in tok:
                    a, col = tok.split(".", 1)
                    so = [x for x in m.instances(a) if x.branch is o.branch][0]
                else:
                    so, col = o, tok
                return q(so.iid, col)
            return re.sub(r"\{([^{}]+)\}", sub, r["target_expression"])

        # attribute catalogue (first spelling wins), per-branch rows, types
        order, spelling, rows_by = [], {}, defaultdict(dict)
        types, deferred = {}, []
        for r in m.mappings:
            n = r["target_attributes"]
            if n.upper() not in spelling:
                spelling[n.upper()] = n
                order.append(n)
            typ = r["target_mapping_type"].upper()
            if typ in ("COLUMN", "ENRICH", "AGGREGATE"):
                rows_by[n.upper()][r["_obj"].branch.iid] = r
            else:
                deferred.append(r)
            if r["target_data_type"]:
                types.setdefault(n, r["target_data_type"])
        for n in order:
            if n not in types:
                for r in rows_by.get(n.upper(), {}).values():
                    t = self._derive_type(r["_obj"], r)
                    if t:
                        types[n] = t
                        break
                else:
                    self.fail("TYPE_UNRESOLVED", f"target_data_type of {n} is blank and cannot be derived without source metadata")
        self.stop_if_blocked()
        base_order = [n for n in order if n.upper() in rows_by]
        keymap = {b.iid: {} for b in m.branches}
        branch_sql = []
        filtered = self.ci and any(b.filter for b in m.branches)
        for bi, b in enumerate(m.branches):
            cols = []
            for n in base_order:
                r = rows_by[n.upper()].get(b.iid)
                if r is None:
                    cols.append(f"CAST(NULL AS {types[n]}) AS {qcol(n)}")
                    continue
                o, typ = r["_obj"], r["target_mapping_type"].upper()
                if r["target_expression"] and expression_refs(r["target_expression"]) and typ != "AGGREGATE":
                    self.fail("DEF_EXPRESSION", f"line {r['_line']}: base expression of {n} has bare identifiers "
                                                f"{sorted(expression_refs(r['target_expression']))}; reference source columns as {{column}}")
                    continue
                x = attrs.get((o.iid, n.upper())) if typ == "AGGREGATE" else (expr(r, o) if r["target_expression"] else q(o.iid, r["source_attribute"]))
                if typ == "ENRICH" and not self.propagate:
                    x = f"IFF(COALESCE({deleted[o.iid]},FALSE),NULL,{x})"
                if typ == "COLUMN" and o is b and not r["target_expression"]:
                    keymap[b.iid][r["source_attribute"]] = n
                cols.append(f"CAST({x} AS {types[n]}) AS {qcol(n)}")
            branch_objs = [iid for iid, o in m.objects.items() if o.branch is b]
            ins = q(b.iid, audit[b.iid][0])
            vlist = [versions[i] for i in branch_objs]
            ver = vlist[0] if len(vlist) == 1 else "GREATEST_IGNORE_NULLS(" + ", ".join(vlist) + ")"
            flag_src = [deleted[b.iid]] + ([deleted[i] for i in branch_objs if m.objects[i].role == "LOOKUP"] if self.propagate else [])
            passes, where = f"COALESCE({self.fsql(b, sa[b.iid] + '.')},FALSE)" if b.filter else "TRUE", ""
            if b.filter and b.filter_action == "FLAG_DELETED":
                flag_src.append(f"NOT {passes}")
            elif b.filter and not self.ci:                    # REMOVE, native: the row is simply not part of the result
                where = f" WHERE {passes}"
            flag = "(" + " OR ".join(f"COALESCE({f},FALSE)" for f in flag_src) + ")" if len(flag_src) > 1 else f"COALESCE({flag_src[0]},FALSE)"
            cols += [f"{literal(c['SOURCE_NAME'])} AS SOURCE_NAME", f"{literal(c['FILE_NAME'])} AS FILE_NAME",
                     f"IFF({flag},'DELETE',IFF({ver}={ins},'INSERT','UPDATE')) AS SNF_CDC_STATUS", f"{flag} AS SNF_DELETED_FLAG",
                     f"{ins} AS SF_INSERT_TIMESTAMP", f"{ver} AS SF_UPDATE_TIMESTAMP"]
            if filtered:                                      # CUSTOM_INCREMENTAL: the MERGE inserts only passing rows (and removes REMOVE rows)
                cols.append(f"{passes} AS SNF_PASS")
            name = f"resolved_{bi}" if multi else "resolved"
            stages.append(f"{name} AS (SELECT {', '.join(cols)} FROM {sa[b.iid]} " + " ".join(joins[b.iid]) + where + ")")
            branch_sql.append(name)
        self.stop_if_blocked()
        if multi:
            stages.append("resolved AS (" + " UNION ALL BY NAME ".join(f"SELECT * FROM {x}" for x in branch_sql) + ")")

        key, derived, keycols = self._resolve_key(multi, keymap, types, rows_by, deferred, order)
        self.stop_if_blocked()
        prev, cte_files, recalc = "resolved", [], []
        for node in self._order_deferred(deferred, set(order) - {r["target_attributes"] for r in deferred}, keycols if derived else []):
            stage = f"step{len(stages)}"
            if node["kind"] == "cte":
                spec = self._cte_spec(node, keycols, keycols if multi else m.branches[0].keys)
                cte_files.append(node["file"])
                recalc.append(spec["recalc_by"])
                stages.append(f"{stage}_state AS (SELECT * FROM {prev} WHERE NOT SNF_DELETED_FLAG" + (" AND SNF_PASS" if filtered else "") + ")")
                stages.append(f"{stage}_cte AS (" + re.sub(r"\{\{\s*STATE\s*\}\}", f"{stage}_state", spec["sql"]) + "\n)")
                extra = ", ".join(f"CAST(b.{qcol(r['source_attribute'].upper())} AS {r['target_data_type']}) AS {qcol(r['target_attributes'])}" for r in node["rows"])
                on = " AND ".join(f"a.{qcol(k)}=b.{qcol(k.upper())}" for k in keycols)
                stages.append(f"{stage} AS (SELECT a.*, {extra} FROM {prev} a LEFT JOIN {stage}_cte b ON {on})")
            else:
                r = node["rows"][0]
                stages.append(f"{stage} AS (SELECT *, CAST({r['target_expression']} AS {r['target_data_type']}) AS {qcol(r['target_attributes'])} FROM {prev})")
            prev = stage
        self.stop_if_blocked()

        features = self._features(multi, attrs, derived, cte_files)
        columns = order + META_COLUMNS
        query = "WITH " + ",\n".join(stages) + "\nSELECT " + ", ".join(qcol(n) for n in columns) + f" FROM {prev}"
        st = self.settings
        lag = "DOWNSTREAM" if st["TARGET_LAG"].upper() == "DOWNSTREAM" else literal(st["TARGET_LAG"])
        mode, init = st["REFRESH_MODE"].upper(), st["INITIALIZE"].upper()
        head = f"CREATE OR REPLACE DYNAMIC TABLE\n    {loc_sql(m.loc)}.{ident(m.name)}"
        props = f"    TARGET_LAG = {lag}\n    WAREHOUSE = {ident(c['WAREHOUSE'])}\n    REFRESH_MODE = {mode}\n    INITIALIZE = {init}\n    COPY GRANTS\n"
        meta_types, checked = {}, query
        if mode == "CUSTOM_INCREMENTAL":
            if multi:
                self.fail("PATTERN_UNSUPPORTED", "REFRESH_MODE CUSTOM_INCREMENTAL is not implemented for a target with several drivers")
            meta_types = self._meta_types(audit)
            self.stop_if_blocked()
            source = self._custom_incremental(stages, src_count, sa, locs, keymap, order, prev, recalc, columns + (["SNF_PASS"] if filtered else []))
            self.stop_if_blocked()
            coldefs = ",\n".join(f"    {qcol(n)} {types.get(n) or meta_types[n]}" for n in columns)
            # one MERGE per refresh: the changed keys' current state replaces their rows; deleted rows are kept and flagged
            if not filtered:
                actions = "WHEN MATCHED THEN UPDATE ALL BY NAME\nWHEN NOT MATCHED THEN INSERT ALL BY NAME"
            else:                                             # SNF_PASS is not a column of the target: explicit lists; a never-passing row is never inserted
                drop = "WHEN MATCHED AND NOT S.SNF_PASS THEN DELETE\n" if m.branches[0].filter_action == "REMOVE" else ""
                actions = (f"{drop}WHEN MATCHED THEN UPDATE SET " + ", ".join(f"T.{qcol(n)} = S.{qcol(n)}" for n in columns) +
                           "\nWHEN NOT MATCHED AND S.SNF_PASS THEN INSERT (" + ", ".join(qcol(n) for n in columns) + ") VALUES (" +
                           ", ".join(f"S.{qcol(n)}" for n in columns) + ")")
            template = f"{head} (\n{coldefs}\n)\n{props}REFRESH USING (\nMERGE INTO SELF AS T USING (\n{source}\n) AS S\nON T.{qcol(key)} = S.{qcol(key)}\n{actions}\n);\n"
            checked = source
        else:
            # final deployment-ready statement; COPY GRANTS keeps the grants of an existing table when it is replaced
            template = f"{head}\n{props}AS\n{query};\n"
        outputs = OrderedDict((n, types.get(n)) for n in order)
        for n in META_COLUMNS:
            outputs[n] = meta_types.get(n)
        return {
            "target": m.name, "location": list(m.loc), "template": template, "query_template": checked, "key": key,
            "key_resolution": {"column": key, "source_key": [list(b.keys) for b in m.branches] if multi else list(m.branches[0].keys), "derived": derived,
                               "components_mapped": keycols,
                               "confirmation": "declared in configuration; composite encoding and NULL handling need human review" if derived else "single declared source key mapped 1:1"},
            "outputs": outputs, "features": sorted(features), "cte_files": cte_files,
            "delete_policy": "PROPAGATE_DELETE" if self.propagate else "KEEP_LIVE_BLANK_ENRICHMENT", "settings": dict(st),
            "filters": [{"source": o.alias, "role": o.role, "filter": o.filter, "action": o.filter_action or None} for o in m.objects.values() if o.filter],
            "branches": [b.iid for b in m.branches],
            "raw_requirements": {k: sorted(v) for k, v in sorted(raw_req.items())},
            "dt_requirements": {k: sorted(v) for k, v in sorted(dt_req.items())},
            "sources": [{"alias": o.alias, "iid": iid, "branch": o.branch.iid, "object": o.base, "role": o.role,
                         "kind": "DYNAMIC_TABLE" if o.is_dt else "RAW", "key": list(o.keys), "join": o.join or None} for iid, o in m.objects.items()],
        }

    def _meta_types(self, audit):
        """Column types of the appended metadata columns (an explicit column list is required by REFRESH USING).  SOURCE_NAME / FILE_NAME take the
        data_type of cdc_config.csv; the timestamps take the type of the driver's audit columns; status and flag are the engine's own values."""
        b = self.m.branches[0]
        ins_c, upd_c = audit[b.iid][0], audit[b.iid][1]
        if b.is_dt:
            up = (self.registry.get(b.base.upper()) or {}).get("outputs", {})
            ts = {"SF_INSERT_TIMESTAMP": up.get(ins_c), "SF_UPDATE_TIMESTAMP": up.get(upd_c)}
        else:
            cols = ((self.snapshot or {}).get("tables") or {}).get(b.base.upper()) or {}
            get = lambda n: (cols.get(n) or cols.get(n.upper()) or {}).get("sql_type")
            ts = {"SF_INSERT_TIMESTAMP": get(ins_c), "SF_UPDATE_TIMESTAMP": get(upd_c)}
        for n, t in ts.items():
            if not t:
                self.fail("TYPE_UNRESOLVED", f"type of {n} cannot be derived from {b.base} without source metadata (CUSTOM_INCREMENTAL needs typed columns)")
        return {**self.cfg["_TYPES"], "SNF_CDC_STATUS": "VARCHAR(6)", "SNF_DELETED_FLAG": "BOOLEAN", **ts}

    def _custom_incremental(self, stages, src_count, sa, locs, keymap, order, prev, recalc, columns):
        """MERGE source of a CUSTOM_INCREMENTAL target: the same resolved state as the native query, restricted to the driver keys touched in this
        refresh.  A key is touched by a change of the driver itself or of any source joined to it (traced back to the driver through the configured
        joins).  Without custom CTEs the driver is restricted before the joins; with CTEs (which read the whole live state) the result is restricted,
        widened to every row sharing a RECALCULATE_BY value with a touched row."""
        m = self.m
        b = m.branches[0]
        d = sa[b.iid]
        late = bool(recalc)
        drv = d if late else f"{d}_all"
        keys = [self.rcol(b, k) for k in b.keys]
        chg, paths = [], [f"SELECT {', '.join(keys)} FROM {d}_chg"]
        for iid, o in m.objects.items():
            own = list(b.keys) if o is b else [oc for _, _, oc in o.pairs]
            chg.append(f"{sa[iid]}_chg AS (SELECT DISTINCT {', '.join(self.rcol(o, x) for x in own)} FROM {locs[iid]} CHANGES(INFORMATION => DEFAULT))")
            if o is b:
                continue
            chain = [o]
            while chain[-1].parent is not None:
                chain.append(chain[-1].parent)
            chain.reverse()                                   # driver ... o
            sql = f"SELECT DISTINCT {', '.join('a0.' + k for k in keys)} FROM {drv} a0"
            for i, x in enumerate(chain[1:], start=1):
                src = f"{sa[x.iid]}_chg" if x is o else sa[x.iid]
                on = " AND ".join(f"a{i - 1}.{self.rcol(m.objects[p], pc)}=a{i}.{self.rcol(x, oc)}" for p, pc, oc in x.pairs)
                sql += f" JOIN {src} a{i} ON {on}"
            paths.append(sql)
        extra = chg + ["changed_keys AS (" + " UNION ".join(paths) + ")"]
        out = list(stages)
        where = ""
        if not late:
            idx = list(m.objects).index(b.iid)
            out[idx] = f"{d}_all" + out[idx][len(d):]
            on = " AND ".join(f"a.{k}=k.{k}" for k in keys)
            extra.append(f"{d} AS (SELECT a.* FROM {d}_all a JOIN changed_keys k ON {on})")
        else:
            km = [keymap[b.iid].get(k) for k in b.keys]
            tup = lambda cols: cols[0] if len(cols) == 1 else "(" + ", ".join(cols) + ")"
            touched = f"{tup([qcol(n) for n in km])} IN (SELECT {', '.join(keys)} FROM changed_keys)"
            conds = [touched]
            for cols in recalc:
                if not cols:
                    continue
                miss = [c for c in cols if c not in {n.upper() for n in columns}]
                if miss:
                    self.fail("CTE_CONTRACT", f"RECALCULATE_BY {', '.join(miss)} is not a target attribute of {m.name}")
                    continue
                names = [qcol(spelling_of(order, c)) for c in cols]
                conds.append(f"{tup(names)} IN (SELECT {', '.join(names)} FROM {prev} WHERE {touched})")
            where = " WHERE " + " OR ".join(conds)
        out = out[:src_count] + extra + out[src_count:]
        return "WITH " + ",\n".join(out) + "\nSELECT " + ", ".join(qcol(n) for n in columns) + f" FROM {prev}{where}"

    def _resolve_key(self, multi, keymap, types, rows_by, deferred, order):
        m = self.m
        key_row = next((r for r in deferred if r["target_attributes"].upper() == "SNF_KEY"), None)
        closed = {}
        if multi:
            if key_row is None or key_row["target_mapping_type"].upper() not in ("DERIVED", "TRANSFORM"):
                self.fail("KEY_UNRESOLVED", "a target with several drivers needs an explicit DERIVED SNF_KEY: identical business keys in different branches would collide")
                return None, True, []
            for n, per in rows_by.items():
                if set(per) == {b.iid for b in m.branches}:
                    vals = []
                    for r in per.values():
                        mo = _LITERAL_CONST.match(r["target_expression"] or "") if r["target_mapping_type"].upper() == "COLUMN" and not r["source_attribute"] else None
                        if not mo:
                            break
                        vals.append(mo.group(2).replace("''", "'") if mo.group(2) is not None else mo.group(1))
                    else:
                        if len(set(vals)) == len(vals):
                            closed[spelling_of(order, n)] = set(vals)
            key, keycols, derived = "SNF_KEY", ["SNF_KEY"], True
        else:
            b = m.branches[0]
            dk = b.keys
            km = [keymap[b.iid][k] for k in dk if k in keymap[b.iid]]
            if len(dk) == 1 and len(km) == 1:
                return km[0], False, km
            key, derived, keycols = "SNF_KEY", True, km
            if key_row is None:
                self.fail("KEY_UNRESOLVED", f"driver key ({','.join(dk)}) is composite or not mapped as a plain COLUMN: map SNF_KEY explicitly "
                                            f"(DERIVED); the key encoding and NULL handling are never inferred")
                return key, True, km
        if key_row is not None and key_row["target_mapping_type"].upper() in ("DERIVED", "TRANSFORM"):
            expr_text = key_row["target_expression"]
            refs = expression_refs(expr_text)
            for b in m.branches:
                comps = list(b.keys)
                up = self.registry.get(b.base.upper()) if b.is_dt else None
                if up and up.get("derived") and b.keys == (up["key"],):
                    comps = list(up["components"])
                unmapped = [k for k in comps if k not in keymap[b.iid]]
                lbl = f" (branch {b.alias})" if multi else ""
                if unmapped:
                    self.fail("KEY_COLLISION", f"SNF_KEY cannot be unique{lbl}: source key component(s) {', '.join(unmapped)} are not mapped as plain COLUMN attributes")
                    continue
                lost = [keymap[b.iid][k] for k in comps if keymap[b.iid][k] not in refs]
                if lost:
                    self.fail("KEY_COLLISION", f"SNF_KEY ignores key component(s) {', '.join(lost)}{lbl}: different source keys would collide")
            if multi:
                disc = [n for n in closed if n in refs]
                if not disc:
                    self.fail("KEY_DISCRIMINATOR", "SNF_KEY must include a source discriminator: a target attribute that every branch maps to a distinct constant "
                                                   "(COLUMN with a literal target_expression); none found in the key expression")
            for p in check_key_pattern(expr_text, types, closed):
                self.fail("KEY_PATTERN", f"SNF_KEY: {p}; only the approved pattern is accepted (other constructions need a new approved pattern)")
        return key, derived, keycols

    def _derive_type(self, o, r):
        if r["target_expression"]:
            return None
        if o.is_dt:
            return (self.registry.get(o.base.upper(), {}).get("outputs", {}) or {}).get(r["source_attribute"])
        snap = self.snapshot or {}
        col = ((snap.get("tables") or {}).get(o.base.upper()) or {}).get(r["source_attribute"] if self.quote else r["source_attribute"].upper())
        return col.get("sql_type") if col else None

    def _aggregate_stage(self, o, sa, deleted, versions, rows, attrs, q):
        iid, s = o.iid, sa[o.iid]
        group = ", ".join(f"{s}.{self.rcol(o, l)}" for _, _, l in o.pairs)
        group_names = [self.rcol(o, l) for _, _, l in o.pairs]
        par = o.parent
        pkeys = ", ".join(f"{sa[par.iid]}.{self.rcol(par, pc)} AS {self.rcol(o, l)}" for p, pc, l in o.pairs)
        aggs = []
        for r in rows:
            n = r["target_attributes"]
            x = r["target_expression"]
            if not re.search(r"COUNT\(\s*\*\s*\)|\{[^{}]+\}", x, re.I):
                self.fail("DEF_EXPRESSION", f"line {r['_line']}: aggregate {n} must read a child column or COUNT(*)")
                continue

            def sub(mo):
                tok = mo.group(1)
                if "." in tok:
                    al, col = tok.split(".", 1)
                    if al.upper() != o.alias.upper():
                        self.fail("DEF_EXPRESSION", f"line {r['_line']}: aggregate {n} may only read its own child {o.alias}, not {al}")
                        return "NULL"
                else:
                    col = tok
                return "l." + self.rcol(o, col)
            x = re.sub(r"\{([^{}]+)\}", sub, re.sub(r"COUNT\(\s*\*\s*\)", 'COUNT(l."SNF_LIVE")', x, flags=re.I))
            aggs.append(f"{x} AS {qcol(n)}")
            attrs[(iid, n.upper())] = f"{s}_agg.{qcol(n)}"
        k_keys = ", ".join(f"k.{g}" for g in group_names)
        on_v = " AND ".join(f"k.{g}=v.{g}" for g in group_names)
        on_l = " AND ".join(f"k.{g}=l.{g}" for g in group_names)
        body = ", ".join([k_keys, "v.V"] + aggs)
        return (f"{s}_agg AS (SELECT {body} FROM (SELECT DISTINCT {pkeys} FROM {sa[par.iid]}) k "
                f"LEFT JOIN (SELECT {group}, MAX({versions[iid]}) AS V FROM {s} GROUP BY {group}) v ON {on_v} "
                f"LEFT JOIN (SELECT *, 1 AS \"SNF_LIVE\" FROM {s} WHERE NOT COALESCE({deleted[iid]},FALSE)) l ON {on_l} GROUP BY {k_keys}, v.V)")

    def _order_deferred(self, deferred, base, key_refs):
        """Expression and CTE steps in dependency order; configuration order breaks ties; cycles and unresolved references are blockers."""
        nodes, cte_idx = [], {}
        for r in deferred:
            if r["target_mapping_type"].upper() == "CTE":
                f = r["cte_file"]
                if f not in cte_idx:
                    cte_idx[f] = len(nodes)
                    nodes.append({"kind": "cte", "file": f, "rows": [], "produces": set(), "refs": set(key_refs)})
                nodes[cte_idx[f]]["rows"].append(r)
                nodes[cte_idx[f]]["produces"].add(r["target_attributes"])
            else:
                nodes.append({"kind": "expr", "rows": [r], "produces": {r["target_attributes"]}, "refs": expression_refs(r["target_expression"])})
        available = set(base) | set(META_COLUMNS)
        producer = {x: i for i, nd in enumerate(nodes) for x in nd["produces"]}
        for i, nd in enumerate(nodes):
            for ref in sorted(nd["refs"]):
                if ref in producer:
                    if producer[ref] == i:
                        self.fail("EXPRESSION_CYCLE", f"{nd['rows'][0]['target_attributes']} refers to itself")
                elif ref not in available:
                    self.fail("EXPRESSION_UNRESOLVED", f"line {nd['rows'][0]['_line']}: {nd['rows'][0]['target_attributes']} references {ref}, "
                                                       f"which is not a target attribute or framework metadata column of {self.m.name}")
        self.stop_if_blocked()
        done, order, left = set(), [], list(range(len(nodes)))
        while left:
            ready = [i for i in left if all(producer.get(ref) is None or producer[ref] in done or producer[ref] == i for ref in nodes[i]["refs"])]
            if not ready:
                self.fail("EXPRESSION_CYCLE", "circular dependency between derived attributes: " + ", ".join(sorted(nodes[i]["rows"][0]["target_attributes"] for i in left)))
                raise _Stop()
            i = ready[0]
            order.append(nodes[i])
            done.add(i)
            left.remove(i)
        return order

    def _cte_spec(self, node, keycols, dk):
        f = node["file"]
        try:
            text = self.read_cte(f)
        except Exception as e:                                # noqa: BLE001 - any read failure is a blocker
            self.fail("CTE_FILE", f"{f}: cannot be read ({e})")
            raise _Stop()
        spec = parse_cte_file(text, f)
        for e in spec["errors"]:
            self.fail("CTE_CONTRACT", e)
        if len(keycols) != len(dk):
            self.fail("CTE_KEY", f"{f}: a CTE needs every driver key component mapped as a plain COLUMN to join its result back")
        for r in node["rows"]:
            out = r["source_attribute"].upper()
            if out not in spec["outputs"]:
                self.fail("CTE_OUTPUT", f"line {r['_line']}: {out} is not declared by '-- OUTPUT:' in {f}")
            elif norm_type(spec["outputs"][out]) != norm_type(r["target_data_type"]):
                self.fail("CTE_TYPE", f"line {r['_line']}: {out} is declared {spec['outputs'][out]} in {f} but mapped as {r['target_data_type']}")
        if not spec["errors"]:
            finals = final_select_names(spec["sql"])
            lack = [k for k in keycols if k.upper() not in finals]
            if lack:
                self.fail("CTE_KEY", f"{f}: the final SELECT must return the target key column(s) {', '.join(lack)}")
        self.stop_if_blocked()
        return spec

    def _features(self, multi, attrs, derived, cte_files):
        m = self.m
        objs = list(m.objects.values())
        f = {"ALWAYS"}
        if any(o.role == "LOOKUP" for o in objs):
            f |= {"LOOKUP", "RELATIONSHIP", "POLICY_PROPAGATE" if self.propagate else "POLICY_KEEP"}
        if attrs:
            f |= {"AGGREGATE", "RELATIONSHIP"}
        if derived:
            f |= {"COMPOSITE_PK", "DERIVED_KEY"}
        if cte_files:
            f.add("CTE")
        if any(o.filter for o in objs):
            f.add("FILTER")
        if any(r["target_mapping_type"].upper() == "TRANSFORM" for r in m.mappings):
            f.add("CONDITIONAL")
        if any(b.role == "BRIDGE" for b in m.branches):
            f.add("BRIDGE")
        if multi:
            f.add("MULTI_DRIVER")
        if any(o.is_dt for o in objs) or any(o.parent is not None and o.parent is not o.branch for o in objs):
            f.add("CHAIN")
        for b in m.branches:
            bases = [o.base.upper() for o in objs if o.branch is b]
            if len(set(bases)) < len(bases):
                f.add("SELF_JOIN")
        if any(len(o.pairs) > 1 for o in objs):
            f.add("COMPOSITE_JOIN")
        return f


def spelling_of(order, upper_name):
    return next((n for n in order if n.upper() == upper_name), upper_name)


def render(template, src_loc):
    """Substitute the raw-source location token; src_loc is (database, schema).  Target locations are already written in the template."""
    s = ".".join(src_ident(x, False) for x in src_loc)
    return template.replace(LOC_SRC, s)


def config_locations(cfg):
    quote = cfg["QUOTE_SOURCE_COLUMNS"].upper() == "TRUE"
    src = tuple(Quoted(src_ident(x, quote)) if quote else x for x in (cfg["SOURCE_DATABASE"], cfg["SOURCE_SCHEMA"]))
    return src


def target_locations(targets):
    """{target: (database, schema)} for the enabled targets of the definition."""
    return {t: target_location(rows) for t, rows in targets.items()}


def distinct_locations(locs):
    return sorted({(d, s) for d, s in locs.values()}, key=loc_key)


# ------------------------------------------------------------------ resolution pipeline (config + definition + CTE -> compiled targets)
def collect_inputs(pkg):
    """Load and digest everything that influences generated SQL.  Never raises for content problems; returns blockers."""
    inputs = {"blockers": [], "cfg": OrderedDict(), "targets": OrderedDict(), "counts": {}, "digests": {}}
    try:
        cfg_text, def_text = pkg.read_text("config/cdc_config.csv"), pkg.read_text("config/cdc_definition.csv")
    except Exception as e:                                    # noqa: BLE001
        inputs["blockers"].append(blocker("INPUT_MISSING", f"cannot read configuration ({pkg.describe()}): {e}"))
        return inputs
    try:
        cfg, b1 = load_config(cfg_text)
        targets, b2, counts = load_definition(def_text)
    except EngineError as e:
        inputs["blockers"] += e.blockers
        return inputs
    inputs.update(cfg=cfg, targets=targets, counts=counts)
    inputs["blockers"] += b1 + b2
    cte_digests = {}
    for rows in targets.values():
        for r in rows:
            f = r["cte_file"]
            if f and f not in cte_digests:
                try:
                    cte_digests[f] = sha256_text(pkg.read_text("custom_ctes/" + f)) if Path(f).name == f else "INVALID_NAME"
                except Exception:                              # noqa: BLE001
                    cte_digests[f] = "MISSING"
    inputs["digests"] = {"config": sha256_text(cfg_text), "definition": sha256_text(def_text), "custom_ctes": dict(sorted(cte_digests.items()))}
    inputs["input_digest"] = sha256_text(canonical_json({"framework_version": FRAMEWORK_VERSION, **inputs["digests"]}))
    return inputs


def compile_all(inputs, pkg, snapshot=None):
    """Resolve every target, build the hierarchy and generate SQL in dependency order.

    Returns dict(models, hierarchy, targets) where targets[name] = {status, blockers, result}.
    """
    cfg, defs = inputs["cfg"], inputs["targets"]
    global_blockers = list(inputs["blockers"])
    out = {"hierarchy": None, "targets": OrderedDict(), "global_blockers": global_blockers, "models": {}}
    if global_blockers:
        return out
    models = {t: resolve_target(t, rows, cfg, list(defs)) for t, rows in defs.items()}
    hier = build_hierarchy(models)
    out["models"], out["hierarchy"] = models, hier
    cyc_nodes = {n for cyc in hier["cycles"] for n in cyc}
    registry, status = {}, {}
    for t in hier["order"] + sorted(n for n in models if n not in hier["order"]):
        model = models[t]
        entry = {"status": "BLOCKED", "blockers": [], "result": None}
        out["targets"][t] = entry
        status[t] = "BLOCKED"
        if t in cyc_nodes:
            entry["blockers"].append(blocker("HIERARCHY_CYCLE", "circular dependency: " + " -> ".join(next(c for c in hier["cycles"] if t in c)), t))
            continue
        bad_up = [d for d in hier["dependencies"][t] if status.get(d) != "PASS"]
        if bad_up:
            entry["blockers"].append(blocker("UPSTREAM_BLOCKED", "upstream target(s) blocked: " + ", ".join(bad_up), t))
            if model.blockers:
                entry["blockers"] += model.blockers
            continue
        if model.settings["TARGET_LAG"].upper() == "DOWNSTREAM" and not hier["dependents"][t]:
            model.block("DEF_SETTING", "TARGET_LAG DOWNSTREAM on a target that no other target reads would never refresh; give it a fixed lag")
        if model.blockers:
            entry["blockers"] = list(model.blockers)
            continue
        comp = Compiler(cfg, model, registry, lambda f: pkg.read_text("custom_ctes/" + f) if Path(f).name == f else (_ for _ in ()).throw(EngineError("invalid cte_file")), snapshot)
        res = comp.compile()
        if res is None:
            entry["blockers"] = list(model.blockers)
            continue
        entry.update(status="PASS", result=res)
        status[t] = "PASS"
        registry[t.upper()] = {"loc": loc_sql(model.loc), "key": res["key"], "outputs": res["outputs"], "derived": res["key_resolution"]["derived"],
                               "components": res["key_resolution"]["components_mapped"]}
    return out


# ------------------------------------------------------------------ Snowflake adapters, metadata discovery
class Db:
    """Minimal database adapter: ``execute(sql) -> (rows, query_id)`` with rows as dicts keyed by UPPER-CASE column name."""

    def execute(self, sql):
        raise NotImplementedError

    def identity(self):
        rows, _ = self.execute("SELECT CURRENT_USER() AS U, CURRENT_ROLE() AS R, CURRENT_ACCOUNT() AS A")
        return {"user": rows[0]["U"], "role": rows[0]["R"], "account": rows[0]["A"]}


class SnowparkDb(Db):
    def __init__(self, session):
        self.session = session

    def execute(self, sql):
        job = self.session.sql(sql).collect_nowait()
        rows = job.result()
        return [{k.upper(): v for k, v in r.as_dict().items()} for r in rows], job.query_id


def sql_type_of(row):
    t = (row.get("DATA_TYPE") or "").upper()
    if t == "TEXT":
        n = row.get("CHARACTER_MAXIMUM_LENGTH")
        return f"VARCHAR({int(n)})" if n else "VARCHAR"
    if t in ("NUMBER", "FIXED"):
        return f"NUMBER({int(row.get('NUMERIC_PRECISION') or 38)},{int(row.get('NUMERIC_SCALE') or 0)})"
    if t in ("FLOAT", "REAL", "DOUBLE", "DATE", "BOOLEAN", "TIMESTAMP_NTZ", "TIMESTAMP_LTZ", "TIMESTAMP_TZ", "TIME", "BINARY", "VARIANT", "OBJECT", "ARRAY"):
        return t
    return None


def discover_metadata(db, cfg, locs):
    """Read source-column metadata and the existing objects of the target schema.  Read-only."""
    sdb, ssch = cfg["SOURCE_DATABASE"], cfg["SOURCE_SCHEMA"]
    rows, qid1 = db.execute(
        "SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE, CHARACTER_MAXIMUM_LENGTH, NUMERIC_PRECISION, NUMERIC_SCALE, IS_NULLABLE "
        f"FROM {src_ident(sdb, cfg['QUOTE_SOURCE_COLUMNS'].upper() == 'TRUE')}.INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = {literal(ssch)} ORDER BY TABLE_NAME, ORDINAL_POSITION")
    tables = {}
    for r in rows:
        tables.setdefault(r["TABLE_NAME"].upper(), {})[r["COLUMN_NAME"]] = {
            "data_type": r["DATA_TYPE"], "sql_type": sql_type_of(r), "nullable": r.get("IS_NULLABLE"),
            "length": r.get("CHARACTER_MAXIMUM_LENGTH"), "precision": r.get("NUMERIC_PRECISION"), "scale": r.get("NUMERIC_SCALE")}
    existing, qids = {}, [qid1]
    for tdb, tsch in distinct_locations(locs):                 # every schema a target is created in
        mine = {t.upper() for t, loc in locs.items() if loc == (tdb, tsch)}
        objs, q2 = db.execute(f"SELECT TABLE_NAME, IS_DYNAMIC FROM {ident(tdb)}.INFORMATION_SCHEMA.TABLES WHERE TABLE_SCHEMA = {literal(tsch)}")
        here = {r["TABLE_NAME"].upper(): {"dynamic": str(r.get("IS_DYNAMIC", "")).upper() == "YES", "columns": {}} for r in objs if r["TABLE_NAME"].upper() in mine}
        tcols, q3 = db.execute(
            "SELECT TABLE_NAME, COLUMN_NAME, DATA_TYPE, CHARACTER_MAXIMUM_LENGTH, NUMERIC_PRECISION, NUMERIC_SCALE "
            f"FROM {ident(tdb)}.INFORMATION_SCHEMA.COLUMNS WHERE TABLE_SCHEMA = {literal(tsch)} ORDER BY TABLE_NAME, ORDINAL_POSITION")
        for r in tcols:                                        # columns of the objects already deployed (downstream compatibility, reuse checks)
            if r["TABLE_NAME"].upper() in here:
                here[r["TABLE_NAME"].upper()]["columns"][r["COLUMN_NAME"].upper()] = sql_type_of(r)
        existing.update(here)
        qids += [q2, q3]
    snap = {"source": f"{sdb}.{ssch}", "target": ", ".join(loc_key(l).lower() for l in distinct_locations(locs)), "tables": tables,
            "existing_target_objects": existing, "query_ids": qids}
    snap["digest"] = sha256_text(canonical_json({"tables": tables, "existing": sorted(existing)}))
    return snap


def verify_sources(compiled, snapshot, cfg):
    """Check every raw source table and column that compiled targets read against a metadata snapshot.

    Returns {target: {"status": "VERIFIED"|"FAILED"|"UNVERIFIED", "problems": [...], "unresolved": [...]}}.
    Without a snapshot nothing is verified: every attribute is listed as unresolved, never assumed present.
    """
    quote = cfg["QUOTE_SOURCE_COLUMNS"].upper() == "TRUE"
    out = {}
    for t, e in compiled.items():
        if e["status"] != "PASS":
            continue
        req = e["result"]["raw_requirements"]
        if snapshot is None:
            out[t] = {"status": "UNVERIFIED", "problems": [], "unresolved": [f"{b}.{c}" for b, cols in req.items() for c in cols]}
            continue
        problems = []
        for base, cols in req.items():
            tab = snapshot["tables"].get(base.upper())
            if tab is None:
                problems.append(f"source table {base} not found in {snapshot['source']}")
                continue
            for c in cols:
                key = c if quote else c.upper()
                if key not in tab:
                    problems.append(f"column {c} not found in {base}")
            for c, want in ((cfg["UPDATED_AT"], "TIMESTAMP"), (cfg["INSERTED_AT"], "TIMESTAMP"), (cfg["DELETED_FLAG"], "BOOLEAN")):
                meta = tab.get(c if quote else c.upper())
                if meta and want not in (meta["data_type"] or "").upper():
                    problems.append(f"{base}.{c} is {meta['data_type']}, expected {want}")
        out[t] = {"status": "FAILED" if problems else "VERIFIED", "problems": problems, "unresolved": []}
    return out


def delete_flag_contract(db, cfg, compiled, snapshot):
    """Delete-flag contract evidence for every raw source, kept apart from data-quality observation.

    TRUE = deleted, FALSE = active, NULL = undefined source state.  The generated SQL reads NULL as active (COALESCE(flag, FALSE)), which redefines the
    source contract unless NULL cannot occur.  Per table:
      * metadata: the column is NOT NULL  -> NULL cannot occur (and no scan);
      * otherwise the column is nullable   -> the documented CDC behaviour applies (NULL = not deleted) and is recorded in the BUILD report;
        an existence probe (SELECT 1 ... LIMIT 1, no full scan) only reports whether NULLs are observed now - absence is never proof of the contract."""
    quote = cfg["QUOTE_SOURCE_COLUMNS"].upper() == "TRUE"
    flag = cfg["DELETED_FLAG"]
    key = flag if quote else flag.upper()
    col = qcol(flag) if quote else flag.upper()
    src = ".".join(src_ident(x, quote) for x in (cfg["SOURCE_DATABASE"], cfg["SOURCE_SCHEMA"]))
    tables = {}
    for base in sorted({b for e in compiled.values() if e["status"] == "PASS" for b in e["result"]["raw_requirements"]}):
        meta = ((snapshot or {}).get("tables", {}).get(base.upper()) or {}).get(key) or {}
        nullable = str(meta.get("nullable", "YES")).upper() != "NO"
        entry = {"nullable": nullable, "null_exists": None, "query_id": None}
        if nullable and db is not None:
            rows, qid = db.execute(f"SELECT 1 AS FOUND FROM {src}.{src_ident(base, quote)} WHERE {col} IS NULL LIMIT 1")
            entry.update(null_exists=bool(rows), query_id=qid)
        tables[base] = entry
    need = sorted(b for b, e in tables.items() if e["nullable"])
    if not need:
        status = "NOT_NULL_CONSTRAINT"
    elif any(tables[b]["null_exists"] for b in need):
        status = "NULLS_OBSERVED"
    else:
        status = "NULLABLE_NONE_OBSERVED" if db is not None else "UNVERIFIED"
    return {"status": status, "tables": tables, "nullable_in": need,
            "behavior": "a NULL delete flag is read as active (not deleted)" if need else "delete flag is NOT NULL in every raw source",
            "note": "absence of NULLs today does not prove the source contract; confirm with the data owner that NULL means active"}


# ------------------------------------------------------------------ artifact store
class LocalStore:
    """Immutable artifact store over a local folder (``<package>/generated``)."""

    def __init__(self, root):
        self.root = Path(root)

    def put(self, rel, text, overwrite=False):
        p = self.root / rel
        if p.exists() and not overwrite:
            raise EngineError(f"artifact {rel} already exists and artifacts are immutable")
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8", newline="\n")

    def get(self, rel):
        return (self.root / rel).read_text(encoding="utf-8").replace("\r\n", "\n")

    def exists(self, rel):
        return (self.root / rel).is_file()

    def children(self, prefix):
        p = self.root / prefix
        return sorted(x.name for x in p.iterdir()) if p.is_dir() else []

    def describe(self):
        return str(self.root)


class StageStore:
    """Artifact store on a Snowflake internal stage (Snowpark file API)."""

    def __init__(self, session, stage_path):
        self.session, self.stage = session, stage_path.rstrip("/")

    def put(self, rel, text, overwrite=False):
        if not overwrite and self.exists(rel):
            raise EngineError(f"artifact {rel} already exists and artifacts are immutable")
        self.session.file.put_stream(io.BytesIO(text.encode("utf-8")), f"{self.stage}/{rel}", auto_compress=False, overwrite=True)

    def get(self, rel):
        s = self.session.file.get_stream(f"{self.stage}/{rel}")
        try:
            return s.read().decode("utf-8").replace("\r\n", "\n")
        finally:
            s.close()

    def exists(self, rel):
        try:
            self.get(rel)
            return True
        except Exception:                                      # noqa: BLE001
            return False

    def children(self, prefix):
        """Immediate child names under ``prefix`` (LIST returns '<stage name>/<path>' entries)."""
        sid = self.stage.split("/")[0].lstrip("@").split(".")[-1].strip('"').lower()
        inner = self.stage.split("/", 1)[1] if "/" in self.stage else ""
        want = "/".join(x for x in (inner.strip("/"), prefix.strip("/")) if x)
        marker = (sid + "/" + (want + "/" if want else "")).lower()
        rows = self.session.sql(f"LIST {self.stage}/{prefix.strip('/')}{'/' if prefix.strip('/') else ''}").collect()
        names = set()
        for r in rows:
            d = r.as_dict()
            name = d.get("name") or d.get("NAME") or list(d.values())[0]
            idx = name.lower().find(marker)
            if idx >= 0:
                rest = name[idx + len(marker):]
                if rest:
                    names.add(rest.split("/")[0])
        return sorted(names)

    def describe(self):
        return self.stage


# ------------------------------------------------------------------ governance: CDC_RUN_HISTORY
#
# Trust model: the caller of RUN_CDC_ENGINE (and anyone with write access to the framework stage) is untrusted.  RUN_CDC_ENGINE runs with the
# the caller's rights (EXECUTE AS CALLER): Snowflake RBAC decides who may run it and which objects it may touch.  The single control table the engine uses:
#   CDC_RUN_HISTORY  - BUILD and DEPLOY runs: build identity, input and SQL digests, outcome, details (VARIANT: scope, change classification,
#                      deployment results, previous DDL ...)
# Snowflake RBAC protects it (grant INSERT only to the roles that may run BUILD/DEPLOY; everyone else reads).  Stage files are convenience copies and never authoritative.
# DEPLOY must be serialized externally (one pipeline per environment).  CDC_TEST_RESULTS and CDC_APPROVALS of earlier releases are not used and
# not touched; existing rows are never dropped.

LEDGER_TABLES = {
    "CDC_RUN_HISTORY": ["RUN_ID", "BUILD_ID", "ACTION", "TARGET", "EVENT", "STATUS", "ENVIRONMENT", "EXECUTOR", "RECORDED_AT", "INPUT_DIGEST", "SQL_DIGEST", "DETAILS"],
}
_VARIANT_COLUMNS = ("DETAILS",)


class Ledger:
    protected = False

    def insert(self, table, row):
        raise NotImplementedError

    def select(self, table, **where):
        """Rows (dicts, oldest first) whose columns equal ``where``."""
        raise NotImplementedError


class SnowflakeLedger(Ledger):
    """The three protected tables created by install.sql.  Only constructed inside the RUN_CDC_ENGINE procedure."""

    protected = True

    def __init__(self, db, schema_fqn):
        self.db, self.schema = db, schema_fqn

    def insert(self, table, row):
        cols = LEDGER_TABLES[table]
        vals = []
        for c in cols:
            v = row.get(c)
            if c == "RECORDED_AT":
                vals.append("CURRENT_TIMESTAMP()")
            elif c in _VARIANT_COLUMNS:
                vals.append(f"PARSE_JSON({literal(json.dumps(v if v is not None else {}, sort_keys=True, default=str))})")
            else:
                vals.append("NULL" if v is None else literal(str(v)))
        self.db.execute(f"INSERT INTO {self.schema}.{table} ({', '.join(cols)}) SELECT {', '.join(vals)}")

    def select(self, table, **where):
        cond = " AND ".join(f"{k} = {literal(str(v))}" for k, v in where.items()) or "TRUE"
        rows, _ = self.db.execute(f"SELECT * FROM {self.schema}.{table} WHERE {cond} ORDER BY RECORDED_AT, 1")
        out = []
        for r in rows:
            r = {k.upper(): v for k, v in r.items()}
            for c in _VARIANT_COLUMNS:
                if isinstance(r.get(c), str):
                    r[c] = json.loads(r[c])
            out.append(r)
        return out



def env_name(cfg):
    """The environment a run belongs to: the raw source schema this installation reads (targets may span several schemas)."""
    return f"{cfg['SOURCE_DATABASE']}.{cfg['SOURCE_SCHEMA']}".replace('"', "").upper()


class Governance:
    """BUILD/DEPLOY run history and deployment evidence on top of a Ledger."""

    def __init__(self, ledger=None):
        self.ledger = ledger

    @property
    def protected(self):
        return bool(self.ledger is not None and self.ledger.protected)

    def started(self, ctx, action, target, build_id, cfg):
        """Audit record of a DEPLOY start.  Serialization is enforced externally (one pipeline per environment), not by this table."""
        self.ledger.insert("CDC_RUN_HISTORY", {"RUN_ID": ctx.run_id, "BUILD_ID": build_id, "ACTION": action, "TARGET": target, "EVENT": "STARTED", "STATUS": "RUNNING",
                                                "ENVIRONMENT": env_name(cfg), "EXECUTOR": json.dumps(ctx.who())})

    def finish(self, ctx, resp):
        if self.ledger is None:
            return
        d = ctx.state.get("_details") or {}
        self.ledger.insert("CDC_RUN_HISTORY", {"RUN_ID": ctx.run_id, "BUILD_ID": resp.get("build_id"), "ACTION": resp.get("action"), "TARGET": resp.get("target"),
                                                "EVENT": "FINISHED", "STATUS": resp.get("status"), "ENVIRONMENT": ctx.state.get("_env"),
                                                "EXECUTOR": json.dumps(ctx.who()), "INPUT_DIGEST": (resp.get("details") or {}).get("input_digest"),
                                                "SQL_DIGEST": resp.get("sql_digest"),
                                                "DETAILS": {**d, "deployment_gate": resp.get("deployment_gate"), "blockers": resp.get("blockers", [])[:50],
                                                            "summary": resp.get("summary")}})

    def deployments(self, env):
        """{object: record of its newest successful deployment in ``env``} from the DEPLOY runs in CDC_RUN_HISTORY (a partial run still counts for the
        objects it deployed).  Empty without a ledger: nothing can then be matched to a recorded deployment."""
        out = {}
        if self.ledger is None:
            return out
        for rec in self.ledger.select("CDC_RUN_HISTORY", ACTION="DEPLOY", EVENT="FINISHED", ENVIRONMENT=env):
            for name, o in ((((rec.get("DETAILS") or {}).get("deployment") or {}).get("objects")) or {}).items():
                if o.get("status") == "DEPLOYED":
                    out[name] = {"sql_digest": o.get("sql_digest"), "refresh_mode": o.get("refresh_mode"), "run_id": rec["RUN_ID"], "build_id": rec.get("BUILD_ID")}
        return out


def engine_source_digest():
    return sha256_text(Path(__file__).read_text(encoding="utf-8"))


def build_record(ctx, manifest):
    """The BUILD run in the protected CDC_RUN_HISTORY (the stage manifest alone is not trusted).  Returns blockers."""
    if ctx.gov.ledger is None:
        return [blocker("CAPABILITY", "the protected CDC_RUN_HISTORY is not available")]
    rows = [r for r in ctx.gov.ledger.select("CDC_RUN_HISTORY", BUILD_ID=manifest["build_id"], ACTION="BUILD", EVENT="FINISHED") if r.get("STATUS") == "PASS"]
    if not rows:
        return [blocker("EVIDENCE", f"build {manifest['build_id']} has no PASS record in the protected CDC_RUN_HISTORY; BUILD through the procedure first")]
    r = rows[-1]
    if r.get("SQL_DIGEST") != manifest["sql_digest"] or r.get("INPUT_DIGEST") != manifest["input_digest"]:
        return [blocker("EVIDENCE", f"the stage manifest of build {manifest['build_id']} differs from its protected BUILD record (digests)")]
    return []


# ------------------------------------------------------------------ execution context and structured response
class Ctx:
    def __init__(self, pkg, store, db=None, options=None, executor=None, ledger=None, protected=False, allowed_env=None):
        self.pkg, self.store, self.db = pkg, store, db
        self.gov = Governance(ledger)
        self.allowed_env = allowed_env
        self.options = dict(options or {})
        self.run_id = _dt.datetime.now(_dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ") + "-" + uuid.uuid4().hex[:8]
        self.executor = executor
        self.protected = protected
        self.artifacts = []
        self.state = {}

    def who(self):
        if self.executor is None:
            self.executor = self.db.identity() if self.db else {"user": self.options.get("executor", "LOCAL"), "role": None, "account": None}
        return self.executor

    def env_blockers(self, cfg, locs):
        """The procedure is bound to the environment pinned in its body: a configuration reading another source schema, or creating targets in a
        schema that is not approved, is refused.  ``allowed_env``: {'source': 'DB.SCHEMA', 'targets': ['DB.SCHEMA', ...]} ('target': 'DB.SCHEMA' also accepted)."""
        if self.allowed_env is None:
            return []
        norm = lambda x: str(x).replace('"', "").upper()
        out = []
        got = f"{cfg['SOURCE_DATABASE']}.{cfg['SOURCE_SCHEMA']}"
        if norm(got) != norm(self.allowed_env.get("source", "")):
            out.append(blocker("CAPABILITY", f"this procedure is bound to the source environment {self.allowed_env.get('source')}; the configuration names {norm(got)}"))
        allowed = self.allowed_env.get("targets")
        allowed = {norm(x) for x in (allowed if isinstance(allowed, (list, tuple)) else [self.allowed_env.get("target", "")])}
        for loc in distinct_locations(locs):
            if loc_key(loc) not in allowed:
                out.append(blocker("CAPABILITY", f"this procedure is not approved to create targets in {loc_key(loc)}; approved target schemas: {', '.join(sorted(allowed))}"))
        return out

    def live_gate(self):
        """DEPLOY is only allowed inside the protected procedure writing the protected control table (Snowflake RBAC + protected execution boundary)."""
        if not self.protected:
            return [blocker("CAPABILITY", "DEPLOY runs only inside the RUN_CDC_ENGINE procedure (protected mode); this execution is not protected")]
        if not self.gov.protected:
            return [blocker("CAPABILITY", "the governance ledger is not the protected control table, so its evidence cannot be authoritative")]
        return []


def phase_status(blockers):
    if not blockers:
        return "PASS"
    soft = {"PATTERN_UNSUPPORTED", "CFG_UNSUPPORTED", "UPSTREAM_BLOCKED", "CAPABILITY", "EVIDENCE", "DOWNSTREAM_INCOMPATIBLE", "ENVIRONMENT"}
    return "BLOCKED" if all(b["code"] in soft for b in blockers) else "FAIL"


def make_response(ctx, action, target, status, build_id=None, cfg_digest=None, sql_digest=None, summary=None, compilation="NOT_RUN",
                  gate="NOT_EVALUATED", blockers=None, next_action=None, details=None):
    assert status in STATUSES
    return {"run_id": ctx.run_id, "build_id": build_id, "framework_version": FRAMEWORK_VERSION, "action": action, "target": target,
            "status": status, "configuration_digest": cfg_digest, "sql_digest": sql_digest,
            "summary": summary or {"targets_processed": 0, "targets_passed": 0, "targets_failed": 0},
            "compilation_status": compilation, "deployment_gate": gate, "blockers": blockers or [],
            "artifacts": ctx.artifacts, "next_action": next_action, "details": details or {}}


def resolve_target_name(models, target):
    if target is None or str(target).upper() == "ALL":
        return "ALL", None
    idx = {n.upper(): n for n in models}
    if str(target).upper() not in idx:
        return None, blocker("TARGET", f"target {target} is not defined in cdc_definition.csv")
    return idx[str(target).upper()], None


def digest_of_sql(rendered):
    return sha256_text(rendered)


def overall(statuses):
    s = list(statuses)
    if any(x == "FAIL" for x in s):
        return "FAIL"
    if any(x == "DEFERRED" for x in s):
        return "DEFERRED"
    return "PASS" if s else "NOT_RUN"


def compile_check(db, compiled, snapshot, cfg, order, unstable=()):
    """EXPLAIN each generated query where every object it reads exists and will not be (re)created by the same deployment; otherwise DEFERRED
    (never recorded as a pass).  ``unstable``: upper-case names of targets whose deployed definition differs from the one being built."""
    src = config_locations(cfg)
    existing = (snapshot or {}).get("existing_target_objects", {})
    res = {}
    for t in order:
        e = compiled.get(t)
        if not e or e["status"] != "PASS":
            continue
        if db is None or snapshot is None:
            res[t] = {"status": "DEFERRED", "reason": "no Snowflake session: SQL cannot be compiled offline"}
            continue
        ups = {s["object"].upper() for s in e["result"]["sources"] if s["kind"] == "DYNAMIC_TABLE"}
        missing = sorted(u for u in ups if u not in existing)
        pending = sorted(u for u in ups if u in unstable and u in existing)
        if missing or pending:
            res[t] = {"status": "DEFERRED", "reason": "upstream dynamic table(s) not yet deployed: " + ", ".join(missing) if missing
                      else "upstream dynamic table(s) will be created or replaced by DEPLOY: " + ", ".join(pending)}
            continue
        try:
            _, qid = db.execute("EXPLAIN USING TEXT " + render(e["result"]["query_template"], src))
            res[t] = {"status": "PASS", "query_id": qid}
        except Exception as ex:                                # noqa: BLE001 - preserve the complete error text
            res[t] = {"status": "FAIL", "error": str(ex)}
    return res


# ------------------------------------------------------------------ change classification and downstream compatibility
def canon_type(t):
    """Comparable form of a declared or discovered Snowflake type (VARCHAR = VARCHAR(16777216), NUMBER = NUMBER(38,0), TIMESTAMP(9) = TIMESTAMP_NTZ ...)."""
    t = norm_type(t)
    t = re.sub(r"^(STRING|TEXT|CHAR|CHARACTER|NVARCHAR|NCHAR)(?=\(|$)", "VARCHAR", t)
    t = re.sub(r"^(NUMERIC|DECIMAL|DEC)(?=\(|$)", "NUMBER", t)
    t = re.sub(r"^(INT|INTEGER|BIGINT|SMALLINT|TINYINT|BYTEINT)$", "NUMBER(38,0)", t)
    t = re.sub(r"^(DOUBLE|DOUBLEPRECISION|REAL|FLOAT4|FLOAT8)$", "FLOAT", t)
    t = re.sub(r"^TIMESTAMP(?:_NTZ)?(?:\(\d\))?$", "TIMESTAMP_NTZ", t)
    t = re.sub(r"^(TIMESTAMP_LTZ|TIMESTAMP_TZ)\(\d\)$", r"\1", t)
    if t == "VARCHAR":
        return "VARCHAR(16777216)"
    if t == "NUMBER":
        return "NUMBER(38,0)"
    m = re.fullmatch(r"NUMBER\((\d+)\)", t)
    return f"NUMBER({m.group(1)},0)" if m else t


def classify_changes(all_targets, hier, snapshot, previous, digests, enabled):
    """NEW / CHANGED / UNCHANGED / IMPACTED / BLOCKED / UNVERIFIED per enabled target, plus the REMOVED (previously deployed, no longer enabled) names.

    The generated-SQL digest is compared with the digest recorded by the last DEPLOY of that object; an existing object without such a record is
    UNVERIFIED, never assumed unchanged.  Removed targets are only reported, never dropped."""
    existing = (snapshot or {}).get("existing_target_objects")
    cls = {}
    for t, e in all_targets.items():
        if e["status"] != "PASS":
            cls[t] = ("BLOCKED", "; ".join(b["message"] for b in e["blockers"][:2]) or "validation failed")
        elif existing is None:
            cls[t] = ("UNVERIFIED", "no Snowflake session: existence and deployed definition cannot be established")
        elif t.upper() not in existing:
            cls[t] = ("NEW", "no such object in the target schema")
        elif not existing[t.upper()]["dynamic"]:
            cls[t] = ("UNVERIFIED", "an object of that name exists but is not a dynamic table")
        elif not (previous.get(t) or {}).get("sql_digest"):
            cls[t] = ("UNVERIFIED", "exists, but no recorded deployment can be matched to it")
        elif previous[t]["sql_digest"] == digests[t]:
            cls[t] = ("UNCHANGED", "generated SQL equals the last deployed SQL")
        else:
            cls[t] = ("CHANGED", "generated SQL differs from the last deployed SQL")
    changed = {t for t, (c, _) in cls.items() if c in ("NEW", "CHANGED")}
    for t, (c, _) in list(cls.items()):
        if c == "UNCHANGED":
            up = sorted(set(hier["upstream_closure"].get(t, [])) & changed)
            if up:
                cls[t] = ("IMPACTED", "upstream changed: " + ", ".join(up))
    keep = {x.upper() for x in enabled}
    return {t: {"class": c, "reason": r} for t, (c, r) in cls.items()}, sorted(n for n in previous if n.upper() not in keep)


def downstream_compat(deploy_set, scope, hier, all_targets, snapshot):
    """Known incompatibilities between the proposed definition of a table in ``deploy_set`` and dynamic tables OUTSIDE ``scope`` that read it.

    Evaluated against the downstream's current configuration and the columns of the deployed upstream: a column the downstream reads that is
    removed/renamed upstream, a changed data type, a key column that does not exist in the deployed upstream, or a downstream that no longer resolves
    against the proposed upstream.  Anything that cannot be determined is not reported (business semantics are never inferred)."""
    existing = (snapshot or {}).get("existing_target_objects", {})
    issues, inscope = [], set(scope)
    for t in deploy_set:
        up = all_targets.get(t)
        if not up or up["status"] != "PASS":
            continue
        deployed = (existing.get(t.upper()) or {}).get("columns") or {}
        outs = {k.upper(): v for k, v in up["result"]["outputs"].items()}
        for d in hier["dependents"].get(t, []):
            if d in inscope:
                continue
            de = all_targets.get(d)
            if not de:
                continue
            if de["status"] != "PASS":
                for b in de["blockers"]:
                    if b["code"] in ("UPSTREAM_COLUMN", "DEF_KEY"):
                        issues.append({"upstream": t, "downstream": d, "kind": "REFERENCE_BROKEN", "detail": b["message"]})
                continue
            reads = {k.upper(): [c.upper() for c in v] for k, v in de["result"].get("dt_requirements", {}).items()}.get(t.upper(), [])
            for c in reads:
                if deployed and c not in deployed:
                    continue                                   # not provided by the deployed table either: nothing deployed breaks
                if c not in outs and c not in META_COLUMNS:
                    issues.append({"upstream": t, "downstream": d, "kind": "COLUMN_REMOVED_OR_RENAMED", "detail": f"{d} reads {t}.{c}, which the proposed {t} no longer provides"})
                elif deployed and outs.get(c) and deployed.get(c) and canon_type(outs[c]) != canon_type(deployed[c]):
                    issues.append({"upstream": t, "downstream": d, "kind": "TYPE_CHANGED", "detail": f"{d} reads {t}.{c}: type changes from {deployed[c]} to {outs[c]}"})
            key = up["result"]["key"]
            if deployed and key and key.upper() not in deployed:
                issues.append({"upstream": t, "downstream": d, "kind": "KEY_CHANGED", "detail": f"the key of {t} becomes {key}, which the deployed {t} does not have; {d} joins on the key"})
    return issues


def scope_for(hier, models, name):
    if name != "ALL":
        return closure_for(hier, name)
    return sorted(models, key=lambda n: (n not in hier["order"], hier["order"].index(n) if n in hier["order"] else 0, n))


# ------------------------------------------------------------------ BUILD
def action_build(ctx, target):
    # 1-3: load configuration, validate it, digest the inputs
    inputs = collect_inputs(ctx.pkg)
    if not inputs["blockers"]:
        eb = ctx.env_blockers(inputs["cfg"], target_locations(inputs["targets"]))
        if eb:
            return make_response(ctx, "BUILD", target or "ALL", "BLOCKED", blockers=eb, next_action="FIX_ENVIRONMENT")
    # 4: discover Snowflake metadata (read-only)
    snapshot, meta_note = None, "UNVERIFIED: no Snowflake session; source attributes are listed as unresolved"
    if ctx.db is not None and not inputs["blockers"]:
        try:
            snapshot = discover_metadata(ctx.db, inputs["cfg"], target_locations(inputs["targets"]))
            meta_note = "discovered from Snowflake INFORMATION_SCHEMA"
        except Exception as ex:                                # noqa: BLE001
            inputs["blockers"].append(blocker("METADATA", f"metadata discovery failed: {ex}"))
    # 5-7, 9: resolve relationships, validate mappings, build the hierarchy, generate SQL.  Every enabled target is resolved in memory (the engine may
    # inspect the complete configuration); only the SQL of the requested scope is written out.
    out = compile_all(inputs, ctx.pkg, snapshot)
    cfg, digests = inputs["cfg"], inputs.get("digests", {})
    if out["global_blockers"] or out["hierarchy"] is None:
        return make_response(ctx, "BUILD", target or "ALL", phase_status(out["global_blockers"]), cfg_digest=digests.get("config"),
                             blockers=out["global_blockers"], next_action="FIX_CONFIGURATION")
    name, err = resolve_target_name(out["models"], target)
    if err:
        return make_response(ctx, "BUILD", target, "FAIL", cfg_digest=digests.get("config"), blockers=[err], next_action="FIX_REQUEST")
    hier = out["hierarchy"]
    ctx.state["_env"] = env_name(cfg)
    # 8: BUILD scope
    scope = scope_for(hier, out["models"], name)
    compiled = {t: out["targets"][t] for t in scope}
    blockers = [b for t in scope for b in compiled[t]["blockers"]]
    # 10: source metadata
    verification = verify_sources(compiled, snapshot, cfg)
    for t, v in verification.items():
        for p in v["problems"]:
            blockers.append(blocker("METADATA", p, t))
            compiled[t]["status"] = "BLOCKED"
    existing = (snapshot or {}).get("existing_target_objects", {})
    for t in scope:
        if t.upper() in existing and not existing[t.upper()]["dynamic"]:
            blockers.append(blocker("METADATA", f"{t}: an object of that name exists in the target schema and is not a dynamic table; CREATE OR REPLACE DYNAMIC TABLE cannot replace it", t))
    # 11: delete-flag contract
    dq = {"status": "UNVERIFIED", "tables": {}, "note": "no Snowflake session"}
    if ctx.db is not None and snapshot is not None and not blockers:
        try:
            dq = delete_flag_contract(ctx.db, cfg, compiled, snapshot)
        except Exception as ex:                                # noqa: BLE001
            dq = {"status": "UNVERIFIED", "tables": {}, "note": f"probe failed: {ex}"}
    # SQL of every compiled target (the digests drive change detection and the SQL text of the scope is what is written)
    src = config_locations(cfg)
    all_sql = {t: render(e["result"]["template"], src) for t, e in out["targets"].items() if e["status"] == "PASS"}
    all_digests = {t: digest_of_sql(s) for t, s in all_sql.items()}
    # 13: change detection against the recorded deployments
    previous = ctx.gov.deployments(env_name(cfg))
    classes, removed = classify_changes(out["targets"], hier, snapshot, previous, all_digests, list(out["models"]))
    # 12: SQL compilation (EXPLAIN where every object it reads exists; DEFERRED otherwise)
    unstable = {t.upper() for t, c in classes.items() if c["class"] in ("NEW", "CHANGED", "UNVERIFIED")}
    comp = compile_check(ctx.db, compiled, snapshot, cfg, scope, unstable)
    for t, c in comp.items():
        if c["status"] == "FAIL":
            blockers.append(blocker("COMPILATION", c["error"], t))
    # 14: downstream impact and compatibility (reported separately from the scope)
    passed = [t for t in scope if compiled[t]["status"] == "PASS" and t in all_sql]
    affected = sorted({d for t in scope for d in hier["downstream_impact"].get(t, [])} - set(scope))
    issues = downstream_compat([t for t in passed if classes[t]["class"] != "UNCHANGED"], scope, hier, out["targets"], snapshot) if name != "ALL" else []
    for i in issues:
        blockers.append(blocker("DOWNSTREAM_INCOMPATIBLE", f"{i['kind']}: {i['detail']}; BUILD ALL / DEPLOY ALL (or select a downstream target) to change them together", i["upstream"]))
    downstream = {"affected": affected, "compatibility_issues": issues,
                  "classification": {d: classes[d] for d in affected if d in classes}}
    # 15-16: artifacts and BUILD record
    sqls = {t: all_sql[t] for t in passed}
    sql_digests = {t: all_digests[t] for t in passed}
    sql_digest = sha256_text(canonical_json(sql_digests))
    status = phase_status(blockers)
    compilation = overall(c["status"] for c in comp.values()) if passed else "NOT_RUN"
    build_id = "B" + ctx.run_id.split("-")[0] + "-" + inputs["input_digest"][:10] + "-" + ctx.run_id.split("-")[1][:4]
    scope_info = {"requested": name, "targets": scope, "affected_downstream": affected}
    report = {
        "build_id": build_id, "run_id": ctx.run_id, "framework_version": FRAMEWORK_VERSION, "status": status, "created_at": now_utc(),
        "scope": scope_info, "input_digest": inputs["input_digest"], "input_digests": digests, "sql_digest": sql_digest,
        "metadata": {"status": "VERIFIED" if snapshot and all(v["status"] == "VERIFIED" for v in verification.values()) else ("FAILED" if snapshot else "UNVERIFIED"),
                     "note": meta_note, "digest": (snapshot or {}).get("digest"), "per_target": verification},
        "compilation": {"status": compilation, "per_target": comp},
        "delete_flag_contract": dq,
        "change_classification": {"scope": {t: classes[t] for t in scope if t in classes}, "removed": removed,
                                  "note": "REMOVED targets are reported only; nothing is dropped"},
        "downstream": downstream,
        "targets": {t: {"status": compiled[t]["status"], "blockers": compiled[t]["blockers"],
                        "key": compiled[t]["result"]["key_resolution"] if compiled[t]["result"] else None,
                        "features": compiled[t]["result"]["features"] if compiled[t]["result"] else None,
                        "sources": compiled[t]["result"]["sources"] if compiled[t]["result"] else None,
                        "cte_files": compiled[t]["result"]["cte_files"] if compiled[t]["result"] else None,
                        "raw_requirements": compiled[t]["result"]["raw_requirements"] if compiled[t]["result"] else None,
                        "sql_digest": sql_digests.get(t)} for t in scope},
        "blockers": blockers, "counts": inputs["counts"],
        "global_assumptions": ["A NULL delete flag is treated as not deleted (COALESCE(flag, FALSE)).",
                               "Derived composite keys (SNF_KEY) are taken as configured; encoding and NULL handling require human review."],
    }
    files = OrderedDict()
    files["hierarchy.json"] = canonical_json(hier)
    files["build_report.json"] = canonical_json(report)
    if snapshot:
        files["metadata_snapshot.json"] = canonical_json(snapshot)
    for t, s in sqls.items():
        files[f"sql/{t}.sql"] = s                              # exactly the statement DEPLOY executes; its digest is in the manifest
    manifest = {"build_id": build_id, "framework_version": FRAMEWORK_VERSION, "build_status": status, "input_digest": inputs["input_digest"],
                "input_digests": digests, "sql_digest": sql_digest, "configuration_digest": digests["config"], "scope": scope_info,
                "sql_digests": sql_digests, "files": {k: sha256_text(v) for k, v in files.items()}}
    for rel, text in files.items():
        ctx.store.put(f"{build_id}/{rel}", text)
        ctx.artifacts.append(f"{build_id}/{rel}")
    ctx.store.put(f"{build_id}/manifest.json", canonical_json(manifest))
    ctx.artifacts.append(f"{build_id}/manifest.json")
    ctx.state["_details"] = {"scope": scope, "requested": name, "targets_passed": len(passed), "metadata": report["metadata"]["status"], "compilation": compilation,
                             "change_classification": {t: classes[t]["class"] for t in scope if t in classes}, "removed": removed,
                             "affected_downstream": affected, "input_digest": inputs["input_digest"]}
    return make_response(ctx, "BUILD", name, status, build_id=build_id, cfg_digest=digests["config"], sql_digest=sql_digest,
                         summary={"targets_processed": len(scope), "targets_passed": len(passed), "targets_failed": len(scope) - len(passed)},
                         compilation=compilation, blockers=blockers, next_action="DEPLOY" if status == "PASS" else "FIX_CONFIGURATION",
                         details={"metadata": report["metadata"]["status"], "input_digest": inputs["input_digest"], "scope": scope_info,
                                  "change_classification": {t: classes[t]["class"] for t in scope if t in classes}, "removed": removed,
                                  "downstream": downstream})


_BUILD_ID_RE = re.compile(r"B\d{8}T\d{6}Z-[0-9a-f]{10}-[0-9a-f]{4}$")


def build_covers(manifest, target):
    if str(target).upper() == "ALL":
        return manifest["scope"]["requested"] == "ALL"
    return str(target).upper() in {s.upper() for s in manifest["scope"]["targets"]}


def load_build(ctx, build_id=None, target="ALL"):
    """Locate the BUILD artifact set DEPLOY must use and verify it: integrity, build status, freshness against current inputs, scope.
    Without a build id the newest PASS build of the current inputs that covers the requested scope is used.  Returns (build_id, manifest, blockers)."""
    problems = []
    cur = collect_inputs(ctx.pkg)
    if build_id is None:
        good = []
        for b in sorted((c for c in ctx.store.children("") if _BUILD_ID_RE.match(c)), reverse=True):
            try:
                mf = json.loads(ctx.store.get(f"{b}/manifest.json"))
            except Exception:                                  # noqa: BLE001
                continue
            if mf.get("build_status") == "PASS" and mf.get("input_digest") == cur.get("input_digest") and build_covers(mf, target):
                good.append(b)
        if not good:
            return None, None, [blocker("EVIDENCE", f"no current PASS build covering {target} exists for the present configuration; run BUILD {target} first")]
        build_id = good[0]
    if not ctx.store.exists(f"{build_id}/manifest.json"):
        return None, None, [blocker("EVIDENCE", f"build {build_id} not found")]
    manifest = json.loads(ctx.store.get(f"{build_id}/manifest.json"))
    for rel, digest in manifest["files"].items():
        try:
            if sha256_text(ctx.store.get(f"{build_id}/{rel}")) != digest:
                problems.append(blocker("EVIDENCE", f"artifact {rel} of build {build_id} has been modified"))
        except Exception:                                      # noqa: BLE001
            problems.append(blocker("EVIDENCE", f"artifact {rel} of build {build_id} is missing"))
    if manifest["build_status"] != "PASS":
        problems.append(blocker("EVIDENCE", f"build {build_id} is {manifest['build_status']}, not PASS"))
    if cur.get("input_digest") != manifest["input_digest"]:
        problems.append(blocker("EVIDENCE", f"build {build_id} is stale: configuration, definitions, custom CTEs or framework version changed since BUILD"))
    if not build_covers(manifest, target):
        problems.append(blocker("EVIDENCE", f"build {build_id} (requested {manifest['scope']['requested']}) does not cover {target}"))
    return build_id, manifest, problems


# ------------------------------------------------------------------ DEPLOY helpers
def refresh_assessment(configured, actual):
    configured, actual = configured.upper(), (actual or "").upper()
    if not actual:
        return "UNKNOWN"
    if configured == "AUTO":
        return "ACCEPTED" if actual == "INCREMENTAL" else "REVIEW_RECOMMENDED"
    return "ACCEPTED" if actual == configured else "MISMATCH"


def show_dynamic_table(db, loc, name):
    db_name, schema = loc
    rows, qid = db.execute(f"SHOW DYNAMIC TABLES LIKE {literal(name.upper())} IN SCHEMA {ident(db_name)}.{ident(schema)}")
    r = rows[0] if rows else {}
    return {"refresh_mode": r.get("REFRESH_MODE"), "refresh_mode_reason": r.get("REFRESH_MODE_REASON"),
            "scheduling_state": r.get("SCHEDULING_STATE"), "data_timestamp": str(r.get("DATA_TIMESTAMP")) if r.get("DATA_TIMESTAMP") else None,
            "exists": bool(rows), "query_id": qid}


def is_suspended(info):
    return str(info.get("scheduling_state") or "").upper().startswith("SUSPENDED")


def reuse_problem(ctx, cfg, name, res, digest, snap, previous, loc):
    """Why the existing upstream dynamic table ``name`` cannot be reused, or None when it is verified: deployed from exactly this SQL, defined with the
    expected columns, scheduling and refreshing as when it was deployed."""
    prev = previous.get(name)
    if prev is None or not prev.get("sql_digest"):
        return "no recorded deployment matches it (its definition cannot be verified); DEPLOY it explicitly or use DEPLOY ALL"
    if prev["sql_digest"] != digest:
        return "its deployed SQL differs from the build"
    ex = snap["existing_target_objects"].get(name.upper()) or {}
    if not ex.get("dynamic"):
        return "it is not a dynamic table"
    cols = ex.get("columns") or {}
    want = {k.upper(): v for k, v in res["outputs"].items()}
    if set(cols) != set(want):
        return "its columns differ from the definition (" + ", ".join(sorted(set(cols) ^ set(want))) + ")"
    for c, t in want.items():
        if t and cols.get(c) and canon_type(t) != canon_type(cols[c]):
            return f"column {c} is {cols[c]}, the definition declares {t}"
    info = show_dynamic_table(ctx.db, loc, name)
    if not info["exists"]:
        return "it does not exist"
    if is_suspended(info):
        return "it is suspended"
    if prev.get("refresh_mode") and info.get("refresh_mode") and str(info["refresh_mode"]).upper() != str(prev["refresh_mode"]).upper():
        return f"its refresh mode {info['refresh_mode']} differs from the deployed {prev['refresh_mode']}"
    return None


def check_environment(ctx, cfg, locs):
    """Step 19: connectivity, executing role and every configured target schema.  Privileges themselves are enforced by Snowflake RBAC when each
    statement runs; a refused statement is reported with its original error."""
    ident_ = ctx.who()
    if str(ident_.get("role") or "").upper() in FORBIDDEN_ROLES:
        return [blocker("CAPABILITY", f"DEPLOY must not run as {ident_.get('role')}")]
    out = []
    for tdb, tsch in distinct_locations(locs):
        rows, _ = ctx.db.execute(f"SELECT COUNT(*) AS N FROM {ident(tdb)}.INFORMATION_SCHEMA.SCHEMATA WHERE SCHEMA_NAME = {literal(tsch)}")
        if not rows or not rows[0]["N"]:
            out.append(blocker("ENVIRONMENT", f"target schema {tdb}.{tsch} does not exist or is not visible to {ident_.get('role')}"))
    return out


# ------------------------------------------------------------------ DEPLOY
def action_deploy(ctx, target):
    req = str(target or "ALL")
    # 17-18: load the BUILD and verify its integrity, freshness and scope
    build_id, manifest, problems = load_build(ctx, ctx.options.get("build_id"), req)
    if problems:
        return make_response(ctx, "DEPLOY", req, "BLOCKED", build_id=build_id, blockers=problems, next_action="BUILD")
    inputs = collect_inputs(ctx.pkg)
    cfg = inputs["cfg"]
    locs = target_locations(inputs["targets"])
    ctx.state["_env"] = env_name(cfg)

    def blocked(name, blockers, gate="BLOCKED", details=None):
        return make_response(ctx, "DEPLOY", name, "BLOCKED", build_id=build_id, cfg_digest=manifest["configuration_digest"], sql_digest=manifest["sql_digest"],
                             blockers=blockers, gate=gate, next_action="RESOLVE_BLOCKERS", details=details)
    blockers = ctx.env_blockers(cfg, locs) + ctx.live_gate()
    if not blockers:
        blockers += build_record(ctx, manifest)
    if ctx.db is None:
        blockers.append(blocker("CAPABILITY", "DEPLOY needs a Snowflake session"))
    if blockers:
        return blocked(req, blockers)
    # 19: environment
    try:
        blockers += check_environment(ctx, cfg, locs)
        # 20: rediscover source metadata
        snap = discover_metadata(ctx.db, cfg, locs)
    except Exception as ex:                                    # noqa: BLE001
        return blocked(req, [blocker("METADATA", f"environment or metadata discovery failed: {ex}")])
    comp = compile_all(inputs, ctx.pkg, snap)
    if comp["global_blockers"] or comp["hierarchy"] is None:
        return blocked(req, comp["global_blockers"])
    hier = comp["hierarchy"]
    name = "ALL" if req.upper() == "ALL" else next(t for t in comp["models"] if t.upper() == req.upper())
    scope = list(manifest["scope"]["targets"]) if name == "ALL" else closure_for(hier, name)
    missing = [t for t in scope if t not in manifest["sql_digests"]]
    if missing:
        blockers.append(blocker("EVIDENCE", "the build has no SQL for: " + ", ".join(missing)))
    ver = verify_sources({t: comp["targets"][t] for t in scope if t in comp["targets"]}, snap, cfg)
    drift = [f"{t}: {p}" for t, v in ver.items() for p in v["problems"]]
    blockers += [blocker("METADATA", d) for d in drift]
    # 21: the SQL to execute is the artifact of the BUILD; the configuration must still regenerate exactly that SQL
    src = config_locations(cfg)
    sqls = {}
    for t in scope:
        if t in missing:
            continue
        e = comp["targets"].get(t)
        try:
            text = ctx.store.get(f"{build_id}/sql/{t}.sql")
        except Exception:                                      # noqa: BLE001
            blockers.append(blocker("EVIDENCE", f"{t}: build artifact sql/{t}.sql cannot be read", t))
            continue
        if digest_of_sql(text) != manifest["sql_digests"][t]:
            blockers.append(blocker("EVIDENCE", f"{t}: artifact SQL does not match the build manifest", t))
        elif not e or e["status"] != "PASS" or digest_of_sql(render(e["result"]["template"], src)) != manifest["sql_digests"][t]:
            blockers.append(blocker("EVIDENCE", f"{t}: the SQL regenerated from the current configuration and metadata differs from the build; run BUILD again", t))
        sqls[t] = text
    if blockers:
        return blocked(name, blockers, details={"drift": drift})
    # 22-23: deployment scope; existing upstream tables are reused only when verified
    existing, previous = snap["existing_target_objects"], ctx.gov.deployments(env_name(cfg))
    decisions = {}
    for t in scope:
        ex = existing.get(t.upper())
        if ex is not None and not ex["dynamic"]:
            blockers.append(blocker("ENVIRONMENT", f"{t}: an object of that name exists and is not a dynamic table", t))
        elif name == "ALL" or t.upper() == name.upper():
            decisions[t] = {"action": "REPLACE" if ex else "CREATE", "reason": "requested" if name != "ALL" else "DEPLOY ALL deploys every enabled target"}
        elif ex is None:
            decisions[t] = {"action": "CREATE", "reason": "required upstream dependency is missing"}
        elif (previous.get(t) or {}).get("sql_digest") and previous[t]["sql_digest"] != manifest["sql_digests"][t]:
            decisions[t] = {"action": "REPLACE", "reason": "required upstream dependency changed"}
        else:
            why = reuse_problem(ctx, cfg, t, comp["targets"][t]["result"], manifest["sql_digests"][t], snap, previous, locs[t])
            if why:
                blockers.append(blocker("EVIDENCE", f"existing upstream {t} cannot be reused: {why}", t))
            else:
                decisions[t] = {"action": "REUSE", "reason": "unchanged, healthy and verified against the recorded deployment"}
    deploy_set = [t for t in scope if decisions.get(t, {}).get("action") in ("CREATE", "REPLACE")]
    # 24: downstream compatibility of everything that will be replaced
    issues = downstream_compat(deploy_set, scope, hier, comp["targets"], snap) if name != "ALL" else []
    blockers += [blocker("DOWNSTREAM_INCOMPATIBLE", f"{i['kind']}: {i['detail']}; BUILD ALL / DEPLOY ALL (or select a downstream target) to change them together", i["upstream"]) for i in issues]
    impacted = sorted({d for t in deploy_set for d in hier["downstream_impact"].get(t, [])} - set(deploy_set))
    before = {d: is_suspended(show_dynamic_table(ctx.db, locs[d], d)) for d in impacted if d.upper() in existing}
    # 25: deployment gate
    gate_items = [
        {"requirement": "BUILD status", "status": "PASS", "detail": f"{build_id} is PASS and recorded in CDC_RUN_HISTORY"},
        {"requirement": "BUILD freshness and artifact integrity", "status": "PASS", "detail": "input digest current; artifact hashes and SQL digests verified"},
        {"requirement": "Configuration, relationships, hierarchy", "status": "PASS", "detail": "acyclic hierarchy; every target in scope compiles"},
        {"requirement": "Source metadata", "status": "PASS" if not drift else "BLOCKED", "detail": "; ".join(drift) or "required source tables and columns exist"},
        {"requirement": "Upstream dependencies", "status": "PASS" if not any(b["code"] == "EVIDENCE" for b in blockers) else "BLOCKED",
         "detail": ", ".join(f"{t}:{d['action']}" for t, d in decisions.items())},
        {"requirement": "Downstream compatibility", "status": "PASS" if not issues else "BLOCKED", "detail": "; ".join(i["detail"] for i in issues) or "no known incompatible change outside the scope"},
        {"requirement": "Environment and permissions", "status": "PASS" if not any(b["code"] == "ENVIRONMENT" for b in blockers) else "BLOCKED",
         "detail": f"{env_name(cfg)} -> {', '.join(loc_key(l) for l in distinct_locations(locs))}; privileges are enforced by Snowflake RBAC per statement"}]
    gate = {"status": "PASS" if not blockers else "BLOCKED", "items": gate_items}
    run_path = f"{build_id}/deploy/{ctx.run_id}/deploy_report.json"
    ctx.artifacts.append(run_path)
    if blockers:
        ctx.store.put(run_path, canonical_json({"gate": gate, "blockers": blockers, "decisions": decisions}))
        ctx.state["_details"] = {"scope": scope, "decisions": decisions}
        return blocked(name, blockers, gate["status"], {"gate_items": gate_items, "decisions": decisions})
    # 26-29: capture the previous DDL, replace in dependency order, verify health, stop at the first failure
    ctx.gov.started(ctx, "DEPLOY", name, build_id, cfg)
    deployed, failed, skipped, evidence = [], [], [], {}
    for t in deploy_set:
        if failed:
            skipped.append(t)
            continue
        entry = {"action": decisions[t]["action"], "reason": decisions[t]["reason"], "sql_digest": digest_of_sql(sqls[t])}
        try:
            if decisions[t]["action"] == "REPLACE":            # recovery reference for manual rollback; if it cannot be captured the object is not replaced
                rows, _ = ctx.db.execute(f"SELECT GET_DDL('DYNAMIC_TABLE', {literal(loc_sql(locs[t]) + '.' + ident(t))}) AS DDL")
                entry["previous_ddl"] = next(iter(rows[0].values())) if rows else None
            _, entry["query_id"] = ctx.db.execute(sqls[t])
            info_t = show_dynamic_table(ctx.db, locs[t], t)
            entry.update(refresh_mode=info_t["refresh_mode"], scheduling_state=info_t["scheduling_state"], data_timestamp=info_t["data_timestamp"],
                         refresh_mode_assessment=refresh_assessment(comp["targets"][t]["result"]["settings"]["REFRESH_MODE"], info_t["refresh_mode"]))
            if not info_t["exists"]:
                entry["health"] = "MISSING"
            elif is_suspended(info_t):
                entry["health"] = "SUSPENDED"
            elif comp["targets"][t]["result"]["settings"]["INITIALIZE"].upper() == "ON_CREATE" and not info_t["data_timestamp"]:
                entry["health"] = "NOT_INITIALIZED"
            elif entry["refresh_mode_assessment"] in ("MISMATCH", "UNKNOWN"):
                entry["health"] = "REFRESH_MODE_" + entry["refresh_mode_assessment"]
            else:
                entry["health"] = "ACTIVE"
            entry["status"] = "DEPLOYED"
            deployed.append(t)
        except Exception as ex:                                # noqa: BLE001 - the complete Snowflake error is preserved
            entry.update(status="FAILED", error=str(ex))
            failed.append(t)
        evidence[t] = entry
    unhealthy = [t for t in deployed if evidence[t]["health"] != "ACTIVE"]
    downstream_health = {}
    for d, was in before.items():
        now = show_dynamic_table(ctx.db, locs[d], d)
        downstream_health[d] = {"suspended_before": was, "scheduling_state": now["scheduling_state"], "exists": now["exists"]}
    broken = [d for d, h in downstream_health.items() if not h["exists"] or (is_suspended({"scheduling_state": h["scheduling_state"]}) and not h["suspended_before"])]
    # 30-31: report and record
    removed = sorted(n for n in previous if n.upper() not in {m.upper() for m in comp["models"]})
    dep_report = {
        "run_id": ctx.run_id, "build_id": build_id, "created_at": now_utc(), "executor": ctx.who(), "mode": "ALL" if name == "ALL" else "SELECTIVE", "requested": name,
        "created": [t for t in deployed if decisions[t]["action"] == "CREATE"], "replaced": [t for t in deployed if decisions[t]["action"] == "REPLACE"],
        "reused": [t for t in scope if decisions.get(t, {}).get("action") == "REUSE"], "failed": failed, "skipped": skipped, "unhealthy": unhealthy,
        "impacted_downstream": impacted, "downstream_health": downstream_health, "removed_not_dropped": removed,
        "decisions": decisions, "objects": evidence, "atomic": False,
        "note": "a multi-object deployment is not atomic: created, replaced, failed and skipped objects are listed separately",
        "rollback": "no automated rollback; recreate a replaced object manually from the previous_ddl recorded for it"}
    ctx.store.put(run_path, canonical_json({"gate": gate, "deployment": dep_report}))
    ctx.state["_details"] = {"scope": scope, "deployment": dep_report}
    status = "FAIL" if (failed or unhealthy or broken) else "PASS"
    bl = [blocker("ERROR", f"deployment of {t} failed: {evidence[t]['error']}", t) for t in failed]
    bl += [blocker("EVIDENCE", f"{t} was deployed but is not healthy: {evidence[t]['health']}", t) for t in unhealthy]
    bl += [blocker("EVIDENCE", f"downstream {d} is missing or newly suspended after the deployment", d) for d in broken]
    bl += [blocker("ERROR", f"{t} was skipped because an earlier deployment failed", t, "WARNING") for t in skipped]
    return make_response(ctx, "DEPLOY", name, status, build_id=build_id, cfg_digest=manifest["configuration_digest"], sql_digest=manifest["sql_digest"],
                         summary={"targets_processed": len(deploy_set), "targets_passed": len(deployed) - len(unhealthy), "targets_failed": len(failed) + len(unhealthy)},
                         compilation="PASS", gate=gate["status"], blockers=bl, next_action="MONITOR" if status == "PASS" else "REVIEW_PARTIAL_DEPLOYMENT",
                         details={"created": dep_report["created"], "replaced": dep_report["replaced"], "reused": dep_report["reused"], "failed": failed,
                                  "skipped": skipped, "impacted_downstream": impacted, "removed_not_dropped": removed, "input_digest": manifest["input_digest"]})


# ------------------------------------------------------------------ entry points
def execute(action, target="ALL", *, package=None, root=None, store=None, db=None, options=None, executor=None, ledger=None, protected=False, allowed_env=None):
    """Run one primary action.  Returns the structured response; never raises for ordinary blockers.

    ``protected`` and a protected ``ledger`` are set only by the RUN_CDC_ENGINE procedure (run_cdc_engine); without them DEPLOY is refused."""
    action = str(action or "").upper()
    if action not in ACTIONS:
        return {"run_id": None, "framework_version": FRAMEWORK_VERSION, "action": action, "target": target, "status": "BLOCKED",
                "blockers": [blocker("ACTION", f"unknown action {action!r}; only {', '.join(ACTIONS)} are supported")], "next_action": "FIX_REQUEST"}
    pkg = package or Package(root or Path(__file__).resolve().parent)
    store = store or LocalStore(Path(root or Path(__file__).resolve().parent) / "generated")
    ctx = Ctx(pkg, store, db=db, options=options, executor=executor, ledger=ledger, protected=protected, allowed_env=allowed_env)
    try:
        resp = {"BUILD": action_build, "DEPLOY": action_deploy}[action](ctx, target)
    except EngineError as e:
        resp = make_response(ctx, action, target, "ERROR", blockers=e.blockers, next_action="RESOLVE_BLOCKERS")
    except Exception as e:                                     # noqa: BLE001 - the complete error is reported, never swallowed
        resp = make_response(ctx, action, target, "ERROR", blockers=[blocker("ERROR", f"{type(e).__name__}: {e}")], next_action="RESOLVE_BLOCKERS")
    try:
        ctx.gov.finish(ctx, resp)                              # always: records the run in CDC_RUN_HISTORY
    except Exception:                                          # noqa: BLE001 - a history failure must not hide the result
        resp["blockers"].append(blocker("ERROR", "the run could not be recorded in CDC_RUN_HISTORY", severity="WARNING"))
    return resp


def run_cdc_engine(session, action, target="ALL", build_id=None, stage_path=None, framework_schema=None, protected=False, engine_sha256=None, allowed_env=None):
    """Stored-procedure handler (RUN_CDC_ENGINE).  Reads the configuration from the CDC_CONFIG / CDC_DEFINITION tables of ``framework_schema`` and
    custom CTE files from an internal stage, writes artifacts to the same stage and the authoritative
    run records to CDC_RUN_HISTORY in ``framework_schema``.

    ``protected``, ``engine_sha256`` and ``allowed_env`` (the source/target environment this installation is approved for) are passed only by the
    procedure body installed by install.sql; the engine re-checks its own digest (defence in depth - the body is the trust root)."""
    if not stage_path:
        return {"status": "BLOCKED", "blockers": [blocker("CAPABILITY", "stage_path is not configured")], "framework_version": FRAMEWORK_VERSION}
    if protected and (not framework_schema or engine_sha256 != engine_source_digest() or not allowed_env):
        return {"status": "BLOCKED", "framework_version": FRAMEWORK_VERSION, "action": action,
                "blockers": [blocker("CAPABILITY", "protected mode requires the framework schema, the engine digest pinned in the installed procedure and its approved environment")]}
    db = SnowparkDb(session)
    ledger = SnowflakeLedger(db, framework_schema) if (framework_schema and protected) else None
    package = TablePackage(session, stage_path, framework_schema) if framework_schema else StagePackage(session, stage_path)
    return execute(action, target or "ALL", package=package, store=StageStore(session, stage_path + "/generated"), db=db,
                   options={"build_id": build_id} if build_id else {}, ledger=ledger, protected=protected, allowed_env=allowed_env)


def main(argv=None):
    p = argparse.ArgumentParser(description="Generic Openflow CDC Dynamic Table Framework engine.  Offline: BUILD validates and generates SQL without Snowflake "
                                            "(metadata, EXPLAIN and change detection are then reported as unverified); DEPLOY runs only inside the Snowflake procedure.")
    p.add_argument("action", choices=[a.lower() for a in ACTIONS] + list(ACTIONS))
    p.add_argument("target", nargs="?", default="ALL")
    p.add_argument("--root", type=Path, default=Path(__file__).resolve().parent)
    p.add_argument("--build-id")
    p.add_argument("--json", action="store_true", help="print the full structured response")
    a = p.parse_args(argv)
    resp = execute(a.action, a.target, root=a.root, options={"build_id": a.build_id} if a.build_id else {})
    if a.json:
        print(json.dumps(resp, indent=2, default=str))
    else:
        print(f"{resp['action']} {resp['target']}: {resp['status']}  build={resp.get('build_id')}  gate={resp.get('deployment_gate')}  next={resp.get('next_action')}")
        for b in resp["blockers"][:40]:
            print(f"  [{b['code']}] {b.get('target', '')}: {b['message']}")
    return 0 if resp["status"] == "PASS" else 1


if __name__ == "__main__":
    sys.exit(main())
