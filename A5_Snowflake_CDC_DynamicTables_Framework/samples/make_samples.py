"""make_samples.py - generate the Snowflake test kit for the example configuration.

    python -I samples/make_samples.py                      # the schemas configured in config/cdc_config.csv
    python -I samples/make_samples.py --sandbox            # separate schemas CDC_SAMPLE_RAW / CDC_SAMPLE_DT in the same databases
    python -I samples/make_samples.py --database DB --source-schema S --target-schema T

By default the kit works in the schemas configured in config/cdc_config.csv (SOURCE_* for the raw tables, TARGET_* for the dynamic tables).
Those may hold real objects, so every script that changes anything is guarded (see GUARDS below). Everything else (table list, keys,
mappings) comes from config/.

GUARDS: the raw tables are created with the marker comment CDC_SAMPLE_KIT and the dynamic tables are marked after creation.
  02 plain CREATE TABLE (fails if a table of that name exists: nothing is overwritten)
  03 / 05 start with a check that all raw tables carry the marker; otherwise they stop before any INSERT / UPDATE / DELETE
  04 plain CREATE DYNAMIC TABLE (not OR REPLACE: fails if one exists)
  06 drops only objects that carry the marker

Writes:
    01_setup.sql              database / schemas (CREATE ... IF NOT EXISTS) and USE WAREHOUSE
    02_raw_tables.sql         Openflow-style CDC raw tables (lower-case quoted columns, _SNOWFLAKE_* audit columns, change tracking ON)
    03_initial_load.sql       sample rows (also in data/*.csv)
    04_deploy_dynamic_tables.sql   the generated dynamic table DDL of every target (as reference/, but CREATE not CREATE OR REPLACE)
    05_cdc_scenarios.sql      DML (insert / update / delete / restore / key change / replay) + expected-vs-actual checks
    06_cleanup.sql            drops the marked sample objects
    data/<table>.csv          the initial rows, with audit columns

The expected values in 05 are derived from the framework rules; nothing here has been executed in Snowflake.
"""
from __future__ import annotations

import csv
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(next((d for d in ROOT.iterdir() if d.is_dir() and d.name.lower() == "utilities"), ROOT / "utilities")))
from cdc_config import Framework, metadata_name, quote_ident  # noqa: E402
from dt_generator import generate  # noqa: E402

MARKER = "CDC_SAMPLE_KIT"                       # comment on every object the kit creates
SANDBOX_SOURCE_SCHEMA = "CDC_SAMPLE_RAW"
SANDBOX_TARGET_SCHEMA = "CDC_SAMPLE_DT"
N, V50, V100, V255 = "NUMBER(38,0)", "VARCHAR(50)", "VARCHAR(100)", "VARCHAR(255)"
D2 = "NUMBER(38,2)"
T0 = "2026-01-01 08:00:00"          # initial load: every row inserted and updated at this instant

# ---------------------------------------------------------------- the raw tables: columns and initial rows
TABLES: dict[str, dict] = {
    "countries": dict(cols=[("country_id", N), ("country_name", V255), ("country_code", "VARCHAR(10)")],
                      rows=[(1, "United States", "us"), (2, "Canada", "ca"), (3, "United Kingdom", "gb")]),
    "customers": dict(cols=[("customer_id", N), ("customer_name", V255), ("customer_code", V50), ("country_id", N)],
                      rows=[(1, "  alice smith ", "C001", 1), (2, "Bob Jones", "C002", 2), (3, "Carol White", "C003", 3),
                            (4, "Dan Brown", "C004", 99)]),                     # country 99 does not exist yet: a missing parent
    "regions": dict(cols=[("region_id", N), ("region_name", V255)], rows=[(1, "North America"), (2, "Europe")]),
    "stores": dict(cols=[("store_id", N), ("store_name", V255), ("region_id", N)],
                   rows=[(1, "Downtown", 1), (2, "Airport", 1), (3, "London Flagship", 2)]),
    "employees": dict(cols=[("employee_id", N), ("employee_name", V255), ("manager_id", N), ("store_id", N)],
                      rows=[(1, "Ava Chen", None, 1), (2, "Ben Ortiz", 1, 1), (3, "Cara Lee", 2, 1), (4, "Dev Patel", 2, 2)]),
    "orders": dict(cols=[("order_id", N), ("customer_id", N), ("store_id", N), ("employee_id", N), ("order_timestamp", "TIMESTAMP_NTZ(9)")],
                   rows=[(1001, 1, 1, 3, "2026-01-05 10:15:00"), (1002, 2, 2, 4, "2026-01-06 11:30:00"),
                         (1003, 3, 3, None, "2026-01-07 09:00:00"), (1004, 1, 1, 3, "2026-01-08 16:45:00")]),
    "order_items": dict(cols=[("order_id", N), ("line_id", N), ("product_id", N), ("quantity", N), ("unit_price", D2)],
                        rows=[(1001, 1, 1, 2, "10.00"), (1001, 2, 2, 1, "25.00"), (1002, 1, 1, 5, "10.00"),
                              (1003, 1, 3, 1, "99.99"), (1004, 1, 2, 2, "25.00")]),
    "order_item_discounts": dict(cols=[("discount_id", N), ("order_id", N), ("line_id", N), ("discount_amount", D2)],
                                 rows=[(1, 1001, 1, "2.00"), (2, 1001, 1, "1.00"), (3, 1002, 1, "5.00")]),
    "payments": dict(cols=[("payment_id", N), ("order_id", N), ("payment_amount", D2)],
                     rows=[(1, 1001, "20.00"), (2, 1002, "50.00")]),
    "shipments": dict(cols=[("shipment_id", N), ("order_id", N), ("shipment_date", "DATE")],
                      rows=[(1, 1001, "2026-01-07"), (2, 1001, "2026-01-08"), (3, 1002, "2026-01-09")]),
    "products": dict(cols=[("product_id", N), ("product_name", V255)], rows=[(1, "Widget"), (2, "Gadget"), (3, "Gizmo")]),
    "tags": dict(cols=[("tag_id", N), ("tag_name", V100)], rows=[(1, "new"), (2, "sale"), (3, "popular")]),
    "product_tags": dict(cols=[("product_id", N), ("tag_id", N)], rows=[(1, 1), (1, 2), (2, 2), (3, 3)]),
    "online_orders": dict(cols=[("order_id", N), ("customer_id", N), ("order_amount", D2)],
                          rows=[(5001, 1, "120.00"), (5002, 2, "80.50")]),
    "store_orders": dict(cols=[("order_id", N), ("store_id", N), ("customer_id", N), ("order_amount", D2)],
                         rows=[(5001, 1, 3, "40.00"), (5002, 2, 1, "15.25")]),          # same order ids as online_orders on purpose
    "product_prices": dict(cols=[("product_id", N), ("effective_date", "DATE"), ("price", D2)],
                           rows=[(1, "2026-01-01", "9.99"), (1, "2026-04-01", "11.99"), (1, "2026-07-01", "12.99"),
                                 (2, "2026-01-01", "24.99"), (2, "2026-06-01", "26.99")]),
}
AUDIT = [("_SNOWFLAKE_INSERTED_AT", "TIMESTAMP_NTZ(9)"), ("_SNOWFLAKE_UPDATED_AT", "TIMESTAMP_NTZ(9)"), ("_SNOWFLAKE_DELETED", "BOOLEAN")]


NUMERIC = re.compile(r"^-?\d+(\.\d+)?$")


def lit(v) -> str:
    """SQL literal: numbers (also written as '25.00') unquoted, everything else a quoted string, None = NULL."""
    if v is None:
        return "NULL"
    if isinstance(v, (int, float)) or NUMERIC.match(str(v)):
        return str(v)
    return "'" + str(v).replace("'", "''") + "'"


class Kit:
    def __init__(self, database: str | None = None, source_schema: str | None = None, target_schema: str | None = None,
                 sandbox: bool = False):
        self.fw = Framework()
        self.sandbox = sandbox
        self.overrides: dict[str, str] = {}
        if sandbox:
            self.overrides.update(SOURCE_SCHEMA=SANDBOX_SOURCE_SCHEMA, TARGET_SCHEMA=SANDBOX_TARGET_SCHEMA)
        if source_schema:
            self.overrides["SOURCE_SCHEMA"] = source_schema
        if target_schema:
            self.overrides["TARGET_SCHEMA"] = target_schema
        if database:
            self.overrides.update(SOURCE_DATABASE=database, TARGET_DATABASE=database)
        self.p = self.fw.params(self.overrides)
        if (self.p["SOURCE_DATABASE"], self.p["SOURCE_SCHEMA"]) == (self.p["TARGET_DATABASE"], self.p["TARGET_SCHEMA"]):
            raise SystemExit("refusing: the raw-table schema and the dynamic-table schema must be different schemas")
        q = quote_ident
        self.src = f"{q(self.p['SOURCE_DATABASE'])}.{q(self.p['SOURCE_SCHEMA'])}"
        self.tgt = f"{q(self.p['TARGET_DATABASE'])}.{q(self.p['TARGET_SCHEMA'])}"
        self.tids = self.fw.creation_order()          # a table after the dynamic tables it reads
        self.models = {t: self.fw.table(t, self.overrides) for t in self.tids}
        self.dt = {t: m.target.fq for t, m in self.models.items()}
        self.mk = {t: m.merge_key.upper() for t, m in self.models.items()}

    def names(self, tables) -> str:
        return ", ".join(f"'{metadata_name(t)}'" for t in tables)

    def guard(self) -> str:
        """Scripting block that stops the script unless every raw table is one this kit created (marker comment)."""
        n = len(TABLES)
        return f"""-- SAFETY CHECK: stop unless all {n} raw tables below are the ones created by 02_raw_tables.sql (marker comment {MARKER}).
-- It protects real tables of the same name: nothing after this point runs if the check fails.
EXECUTE IMMEDIATE $$
DECLARE
  kit_tables NUMBER;
  not_kit EXCEPTION (-20002, 'STOP: a table in the source schema has a sample-kit name but was not created by 02_raw_tables.sql (marker comment missing). Nothing was changed.');
BEGIN
  kit_tables := (SELECT COUNT(*) FROM {quote_ident(self.p['SOURCE_DATABASE'])}.INFORMATION_SCHEMA.TABLES
                 WHERE TABLE_SCHEMA = '{metadata_name(self.p['SOURCE_SCHEMA'])}' AND COMMENT = '{MARKER}'
                   AND TABLE_NAME IN ({self.names(TABLES)}));
  IF (kit_tables <> {n}) THEN
    RAISE not_kit;
  END IF;
  RETURN 'OK: all {n} raw tables are sample-kit tables';
END;
$$;
"""

    def raw(self, t: str) -> str:
        return f"{self.src}.{t}"

    # -- statements
    def banner(self, title: str, lines: list[str]) -> str:
        bar = "-- " + "=" * 100
        return "\n".join([bar, f"-- {title}", *[f"-- {x}" for x in lines], bar, ""])

    def setup(self) -> str:
        p, q = self.p, quote_ident
        where = ("the SANDBOX schemas CDC_SAMPLE_RAW / CDC_SAMPLE_DT (not the configured ones)" if self.sandbox
                 else f"the schemas configured in config/cdc_config.csv: raw tables in {self.src}, dynamic tables in {self.tgt}")
        dbs = "\n".join(f"CREATE DATABASE IF NOT EXISTS {q(d)};" for d in dict.fromkeys([p["SOURCE_DATABASE"], p["TARGET_DATABASE"]]))
        return self.banner("01 - setup", [
            f"The kit works in {where}.",
            "Only CREATE ... IF NOT EXISTS (a no-op for objects that exist). Scripts 02-06 are guarded so they cannot change a real table.",
            "Use a development role. The warehouse must already exist (set WAREHOUSE in config/cdc_config.csv); create one first if needed.",
        ]) + f"""
{dbs}
CREATE SCHEMA IF NOT EXISTS {self.src};
CREATE SCHEMA IF NOT EXISTS {self.tgt};
-- CREATE WAREHOUSE IF NOT EXISTS {p['WAREHOUSE']} WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60 AUTO_RESUME = TRUE INITIALLY_SUSPENDED = TRUE;
USE WAREHOUSE {p['WAREHOUSE']};
"""

    def raw_tables(self) -> str:
        out = [self.banner("02 - Openflow-style CDC raw tables", [
            "One row per source key, lower-case quoted business columns, and the three Openflow audit columns.",
            "CHANGE_TRACKING = TRUE is required: the generated dynamic tables read these tables with CHANGES(INFORMATION => DEFAULT).",
            "CREATE TABLE (not OR REPLACE): the script fails instead of overwriting an existing table. Run 06_cleanup.sql first to re-run.",
            f"Every table gets COMMENT = '{MARKER}': scripts 03, 05 and 06 only act on tables that carry it.",
        ])]
        for t, spec in TABLES.items():
            cols = [f'    "{c}" {ty}' for c, ty in spec["cols"]] + [f"    {c} {ty}" for c, ty in AUDIT]
            out.append(f"CREATE TABLE {self.raw(t)} (\n" + ",\n".join(cols) + f"\n) CHANGE_TRACKING = TRUE COMMENT = '{MARKER}';\n")
        return "\n".join(out)

    def initial_load(self) -> str:
        out = [self.banner("03 - initial load", [
            f"Every row: _SNOWFLAKE_INSERTED_AT = _SNOWFLAKE_UPDATED_AT = {T0}, _SNOWFLAKE_DELETED = FALSE.",
            "Deliberate edge cases: customer 4 points at country 99 (missing parent); customer 1's name has spaces / lower case;",
            "employee 1 has no manager; order 1003 has no employee; order ids 5001/5002 exist in BOTH online_orders and store_orders.",
        ])]
        out.append(self.guard())
        for t, spec in TABLES.items():
            names = ", ".join(f'"{c}"' for c, _ in spec["cols"]) + ", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED"
            rows = ",\n".join("    (" + ", ".join(lit(v) for v in r) + f", '{T0}', '{T0}', FALSE)" for r in spec["rows"])
            out.append(f"INSERT INTO {self.raw(t)} ({names}) VALUES\n{rows};\n")
        return "\n".join(out)

    def deploy(self) -> str:
        out = [self.banner("04 - dynamic tables", [
            "The SQL generated by utilities/dt_generator.py for every target (as reference/*.sql), with one change: CREATE DYNAMIC TABLE instead of",
            "CREATE OR REPLACE DYNAMIC TABLE, so a dynamic table that already exists is never replaced (the statement fails instead).",
            f"Each table is then marked with COMMENT = '{MARKER}' so that 06_cleanup.sql can recognise it.",
            "Thirteen tables use the NATIVE strategy (a plain CREATE DYNAMIC TABLE ... AS SELECT, the default); DT_010 uses CUSTOM_INCREMENTAL",
            "(REFRESH USING / MERGE INTO SELF, the custom engine: unproven, see cdc_framework.md section 9). If a statement is rejected, the full error message",
            "is the first finding. After each create, check the refresh mode: SHOW DYNAMIC TABLES LIKE '<name>'; (refresh_mode, refresh_mode_reason).",
            "Create them in this order: DT_011 ... DT_014 are a chain (DT_013 reads DT_011 and DT_012, DT_014 reads DT_013), so a table is created after the ones it reads.",
            "DT_011 ... DT_013 have TARGET_LAG = DOWNSTREAM and DT_014 has 5 minutes: only DT_014 sets the freshness of the chain (refresh them parents first).",
        ])]
        for tid in self.tids:
            sql = generate(self.fw, tid, self.overrides)
            assert "CREATE OR REPLACE DYNAMIC TABLE " in sql
            sql = sql.replace("CREATE OR REPLACE DYNAMIC TABLE ", "CREATE DYNAMIC TABLE ", 1)
            out.append(f"-- ---- {tid}: {self.models[tid].target.table} ----\n" + sql
                       + f"ALTER DYNAMIC TABLE {self.dt[tid]} SET COMMENT = '{MARKER}';\n")
        return "\n".join(out)

    # -- scenario building blocks
    TS = "CURRENT_TIMESTAMP()::TIMESTAMP_NTZ"

    def insert(self, table: str, **vals) -> str:
        cols = ", ".join(f'"{c}"' for c in vals) + ", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED"
        return f"INSERT INTO {self.raw(table)} ({cols})\nSELECT {', '.join(lit(v) for v in vals.values())}, {self.TS}, {self.TS}, FALSE;"

    def update(self, table: str, sets: str, where: str) -> str:
        return f"UPDATE {self.raw(table)} SET {sets}, _SNOWFLAKE_UPDATED_AT = {self.TS}\nWHERE {where};"

    def refresh(self, *tids: str) -> str:
        ordered: list[str] = []
        for t in tids:                          # a table that reads dynamic tables is preceded by them (a DOWNSTREAM table does not refresh on its own)
            ordered += [q for q in self.fw.upstream_order(t) if q not in ordered]
        return "\n".join(f"ALTER DYNAMIC TABLE {self.dt[t]} REFRESH;" for t in ordered)

    @staticmethod
    def v(col: str) -> str:
        return f"COALESCE({col}::VARCHAR, '<null>')"

    def cat(self, *cols: str) -> str:
        return " || '|' || ".join(self.v(c) for c in cols)

    def check(self, scen: str, step: str, expected: str, select: str) -> str:
        e = expected.replace("'", "''")
        s = step.replace("'", "''")
        return (f"INSERT INTO sample_results (scenario, step, expected, actual)\n"
                f"SELECT '{scen}', '{s}', '{e}', COALESCE(({select}), '<no row>');")

    def scenarios(self) -> str:
        T, c, v = self.dt, self.cat, self.v
        step: list[str] = []

        def block(title: str, *parts: str):
            step.append(f"\n-- {'-' * 96}\n-- {title}\n-- {'-' * 96}\n" + "\n".join(parts) + "\n")

        step.append(self.banner("05 - CDC scenarios with expected results", [
            "Run the whole script in one worksheet (or statement by statement). It changes the RAW tables, refreshes the affected dynamic tables",
            "and records an expected-vs-actual check per step in a session-scoped temporary table; the last query shows PASS / FAIL.",
            "Event times are CURRENT_TIMESTAMP, so the checks compare values and statuses, not timestamps (except where noted).",
            "Expected values are derived from the framework rules and have never been run: a FAIL is a finding to investigate, not proof of a bug in either side.",
        ]))
        step.append(self.guard())
        step.append("""CREATE OR REPLACE TEMPORARY TABLE sample_results (
    seq NUMBER AUTOINCREMENT, scenario VARCHAR, step VARCHAR, expected VARCHAR, actual VARCHAR, result VARCHAR);
""")
        # ---- S0 initial load
        counts = {"DT_001": 3, "DT_002": 4, "DT_003": 4, "DT_004": 4, "DT_005": 5, "DT_006": 5, "DT_007": 4, "DT_008": 4, "DT_009": 4, "DT_010": 5,
                  "DT_011": 3, "DT_012": 4, "DT_013": 4, "DT_014": 4}
        parts = [self.refresh(*self.tids)]
        for tid, n in counts.items():
            parts.append(self.check("S0", f"{tid} row count after the first refresh", str(n), f"SELECT COUNT(*)::VARCHAR FROM {T[tid]}"))
        parts += [
            self.check("S0", "DT_002 customer 1: name normalised, parent joined", "ALICE SMITH|United States",
                       f"SELECT {c('CUSTOMER_NAME', 'COUNTRY_NAME')} FROM {T['DT_002']} WHERE CUSTOMER_ID = 1"),
            self.check("S0", "DT_002 customer 4: missing parent keeps the row live, enrichment empty", "<null>|FALSE",
                       f"SELECT {c('COUNTRY_NAME', 'SNF_DELETED_FLAG')} FROM {T['DT_002']} WHERE CUSTOMER_ID = 4"),
            self.check("S0", "DT_003 order 1001: chained lookups (customer->country, store->region, employee)",
                       "United States|Downtown|North America|Cara Lee",
                       f"SELECT {c('COUNTRY_NAME', 'STORE_NAME', 'REGION_NAME', 'EMPLOYEE_NAME')} FROM {T['DT_003']} WHERE ORDER_ID = 1001"),
            self.check("S0", "DT_004 order 1001: qty|amount|paid|balance|status|shipments|reference",
                       "3|45.00|20.00|25.00|PARTIALLY_PAID|2|C001-1001",
                       f"SELECT {c('TOTAL_QUANTITY', 'TOTAL_ORDER_AMOUNT', 'TOTAL_PAID', 'BALANCE_DUE', 'PAYMENT_STATUS', 'SHIPMENT_COUNT', 'ORDER_REFERENCE')} "
                       f"FROM {T['DT_004']} WHERE ORDER_ID = 1001"),
            self.check("S0", "DT_004 order 1003: no payment, no shipment", "99.99|<null>|UNPAID|<null>",
                       f"SELECT {c('TOTAL_ORDER_AMOUNT', 'TOTAL_PAID', 'PAYMENT_STATUS', 'SHIPMENT_COUNT')} FROM {T['DT_004']} WHERE ORDER_ID = 1003"),
            self.check("S0", "DT_005 composite key", "1001-1|20.00",
                       f"SELECT {c('SNF_KEY', 'LINE_AMOUNT')} FROM {T['DT_005']} WHERE ORDER_ID = 1001 AND LINE_ID = 1"),
            self.check("S0", "DT_006 discounts aggregated per order line (composite join)", "3.00",
                       f"SELECT {c('TOTAL_DISCOUNT')} FROM {T['DT_006']} WHERE ORDER_ID = 1001 AND LINE_ID = 1"),
            self.check("S0", "DT_007 employee 3: manager and senior manager (self-join)", "Ben Ortiz|Ava Chen",
                       f"SELECT {c('MANAGER_NAME', 'SENIOR_MANAGER_NAME')} FROM {T['DT_007']} WHERE EMPLOYEE_ID = 3"),
            self.check("S0", "DT_007 employee 2: no senior manager", "Ava Chen|<null>",
                       f"SELECT {c('MANAGER_NAME', 'SENIOR_MANAGER_NAME')} FROM {T['DT_007']} WHERE EMPLOYEE_ID = 2"),
            self.check("S0", "DT_008 many-to-many through the bridge", "1-1|Widget|new",
                       f"SELECT {c('SNF_KEY', 'PRODUCT_NAME', 'TAG_NAME')} FROM {T['DT_008']} WHERE PRODUCT_ID = 1 AND TAG_ID = 1"),
            self.check("S0", "DT_009 two drivers, same order id, different keys", "ONLINE-5001,ONLINE-5002,STORE-5001,STORE-5002",
                       f"SELECT LISTAGG(SNF_KEY, ',') WITHIN GROUP (ORDER BY SNF_KEY) FROM {T['DT_009']}"),
            self.check("S0", "DT_009 store order 5001 enriched from stores", "Downtown",
                       f"SELECT {c('STORE_NAME')} FROM {T['DT_009']} WHERE SNF_KEY = 'STORE-5001'"),
            self.check("S0", "DT_010 product 1: custom CTE end dates and durations",
                       "2026-01-01>2026-03-31:89 ; 2026-04-01>2026-06-30:90 ; 2026-07-01>open:-",
                       self.price_listing(T, "AND NOT SNF_DELETED_FLAG")),
        ]
        block("S0  Initial load: the first refresh must reproduce the raw tables. If a NATIVE table is empty, check refresh_mode / the create error; if only DT_010 "
              "(CUSTOM_INCREMENTAL) is empty, the first refresh does not backfill (open item 1 in cdc_framework.md section 9); stop and report it.", *parts)

        # ---- S1 child lifecycle on DT_001
        pk = '"country_id" = 4'
        block("S1  Basic CDC on a single table (DT_001): insert, update, logical delete, restore",
              self.insert("countries", country_id=4, country_name="Germany", country_code="de"), self.refresh("DT_001"),
              self.check("S1", "a: INSERT (code upper-cased)", "DE|INSERT|FALSE",
                         f"SELECT {c('COUNTRY_CODE', 'SNF_CDC_STATUS', 'SNF_DELETED_FLAG')} FROM {T['DT_001']} WHERE COUNTRY_ID = 4"),
              self.update("countries", "\"country_name\" = 'Deutschland'", pk), self.refresh("DT_001"),
              self.check("S1", "b: UPDATE applies the latest attributes", "Deutschland|UPDATE|FALSE",
                         f"SELECT {c('COUNTRY_NAME', 'SNF_CDC_STATUS', 'SNF_DELETED_FLAG')} FROM {T['DT_001']} WHERE COUNTRY_ID = 4"),
              self.update("countries", "_SNOWFLAKE_DELETED = TRUE", pk), self.refresh("DT_001"),
              self.check("S1", "c: logical DELETE keeps the row and its attributes", "Deutschland|DELETE|TRUE",
                         f"SELECT {c('COUNTRY_NAME', 'SNF_CDC_STATUS', 'SNF_DELETED_FLAG')} FROM {T['DT_001']} WHERE COUNTRY_ID = 4"),
              self.update("countries", "_SNOWFLAKE_DELETED = FALSE, \"country_name\" = 'Germany'", pk), self.refresh("DT_001"),
              self.check("S1", "d: restore makes the row active again", "Germany|UPDATE|FALSE",
                         f"SELECT {c('COUNTRY_NAME', 'SNF_CDC_STATUS', 'SNF_DELETED_FLAG')} FROM {T['DT_001']} WHERE COUNTRY_ID = 4"))

        # ---- S2 parent update propagates (chained)
        block("S2  Parent UPDATE refreshes the children, through a chain (country -> customer -> order); unrelated rows stay untouched",
              self.update("countries", "\"country_name\" = 'United States of America'", '"country_id" = 1'),
              self.refresh("DT_002", "DT_003"),
              self.check("S2", "DT_002 customer 1 sees the new country name", "United States of America|UPDATE",
                         f"SELECT {c('COUNTRY_NAME', 'SNF_CDC_STATUS')} FROM {T['DT_002']} WHERE CUSTOMER_ID = 1"),
              self.check("S2", "DT_003 order 1001 sees it through the customer", "United States of America",
                         f"SELECT {c('COUNTRY_NAME')} FROM {T['DT_003']} WHERE ORDER_ID = 1001"),
              self.check("S2", "DT_002 customer 2 (Canada) was not rewritten: version still the initial load", T0,
                         f"SELECT TO_CHAR(SF_UPDATE_TIMESTAMP, 'YYYY-MM-DD HH24:MI:SS') FROM {T['DT_002']} WHERE CUSTOMER_ID = 2"))

        # ---- S3 late parent
        block("S3  Late parent arrival: customer 4 pointed at country 99, which now arrives",
              self.insert("countries", country_id=99, country_name="Atlantis", country_code="at"), self.refresh("DT_002"),
              self.check("S3", "enrichment populated, row stays live", "Atlantis|UPDATE|FALSE",
                         f"SELECT {c('COUNTRY_NAME', 'SNF_CDC_STATUS', 'SNF_DELETED_FLAG')} FROM {T['DT_002']} WHERE CUSTOMER_ID = 4"))

        # ---- S4 parent logical delete / restore
        block("S4  Parent logical DELETE (policy KEEP_LIVE_BLANK_ENRICHMENT) and restore: region 2 -> store 3 -> order 1003",
              self.update("regions", "_SNOWFLAKE_DELETED = TRUE", '"region_id" = 2'), self.refresh("DT_003"),
              self.check("S4", "a: enrichment cleared, order stays live", "<null>|FALSE",
                         f"SELECT {c('REGION_NAME', 'SNF_DELETED_FLAG')} FROM {T['DT_003']} WHERE ORDER_ID = 1003"),
              self.update("regions", "_SNOWFLAKE_DELETED = FALSE", '"region_id" = 2'), self.refresh("DT_003"),
              self.check("S4", "b: parent restore refreshes the order", "Europe|FALSE",
                         f"SELECT {c('REGION_NAME', 'SNF_DELETED_FLAG')} FROM {T['DT_003']} WHERE ORDER_ID = 1003"))

        # ---- S5 hard delete of a parent at the source
        block("S5  Hard delete of a parent at the source: Openflow delivers it as _SNOWFLAKE_DELETED = TRUE on a row it keeps (store 2; two targets read it)",
              self.update("stores", "_SNOWFLAKE_DELETED = TRUE", '"store_id" = 2'), self.refresh("DT_003", "DT_009"),
              self.check("S5", "DT_003 order 1002: store name cleared, order live", "<null>|FALSE",
                         f"SELECT {c('STORE_NAME', 'SNF_DELETED_FLAG')} FROM {T['DT_003']} WHERE ORDER_ID = 1002"),
              self.check("S5", "DT_009 store order 5002: store name cleared", "<null>",
                         f"SELECT {c('STORE_NAME')} FROM {T['DT_009']} WHERE SNF_KEY = 'STORE-5002'"))

        # ---- S6 hard delete of a child at the source
        block("S6  Hard delete of a child at the source (flagged): order line (1004, 1) is deleted; the row stays, flagged, with its attributes",
              self.update("order_items", "_SNOWFLAKE_DELETED = TRUE", '"order_id" = 1004 AND "line_id" = 1'), self.refresh("DT_005", "DT_004"),
              self.check("S6", "DT_005: the row is retained as deleted with its attributes", "DELETE|TRUE|2",
                         f"SELECT {c('SNF_CDC_STATUS', 'SNF_DELETED_FLAG', 'QUANTITY')} FROM {T['DT_005']} WHERE SNF_KEY = '1004-1'"),
              self.check("S6", "DT_004 order 1004: totals recalculated (no live line left), order not deleted", "<null>|FALSE",
                         f"SELECT {c('TOTAL_ORDER_AMOUNT', 'SNF_DELETED_FLAG')} FROM {T['DT_004']} WHERE ORDER_ID = 1004"))

        # ---- S7 one-to-many aggregation
        pay3 = '"payment_id" = 3'
        block("S7  One-to-many aggregation: payments change an order's totals, never multiply it, never delete it",
              self.insert("payments", payment_id=3, order_id=1001, payment_amount="25.00"), self.refresh("DT_004"),
              self.check("S7", "a: new payment -> PAID (status|balance|paid)", "PAID|0.00|45.00",
                         f"SELECT {c('PAYMENT_STATUS', 'BALANCE_DUE', 'TOTAL_PAID')} FROM {T['DT_004']} WHERE ORDER_ID = 1001"),
              self.update("payments", "_SNOWFLAKE_DELETED = TRUE", pay3), self.refresh("DT_004"),
              self.check("S7", "b: payment deleted -> total recalculated, order live", "PARTIALLY_PAID|25.00|20.00|FALSE",
                         f"SELECT {c('PAYMENT_STATUS', 'BALANCE_DUE', 'TOTAL_PAID', 'SNF_DELETED_FLAG')} FROM {T['DT_004']} WHERE ORDER_ID = 1001"),
              "-- a duplicate raw row for payment 1 with a newer time (a replayed / re-sent CDC event): the latest record per key wins\n"
              + self.insert("payments", payment_id=1, order_id=1001, payment_amount="21.00"), self.refresh("DT_004"),
              self.check("S7", "c: duplicate source rows are deduplicated before the join (21.00, not 41.00)", "PARTIALLY_PAID|24.00|21.00",
                         f"SELECT {c('PAYMENT_STATUS', 'BALANCE_DUE', 'TOTAL_PAID')} FROM {T['DT_004']} WHERE ORDER_ID = 1001"))

        # ---- S8 composite key change, as Openflow delivers it
        block("S8  Composite key change: order line (1001, 2) becomes (1001, 9). Openflow delivers the old row flagged deleted and a new row for the new key",
              self.update("order_items", "_SNOWFLAKE_DELETED = TRUE", '"order_id" = 1001 AND "line_id" = 2'),
              self.insert("order_items", order_id=1001, line_id=9, product_id=2, quantity=1, unit_price="25.00"), self.refresh("DT_005", "DT_004"),
              self.check("S8", "DT_005 old key is marked deleted", "DELETE|TRUE",
                         f"SELECT {c('SNF_CDC_STATUS', 'SNF_DELETED_FLAG')} FROM {T['DT_005']} WHERE SNF_KEY = '1001-2'"),
              self.check("S8", "DT_005 new key is active", "FALSE|25.00",
                         f"SELECT {c('SNF_DELETED_FLAG', 'LINE_AMOUNT')} FROM {T['DT_005']} WHERE SNF_KEY = '1001-9'"),
              self.check("S8", "DT_004 order total is not double counted", "45.00",
                         f"SELECT {c('TOTAL_ORDER_AMOUNT')} FROM {T['DT_004']} WHERE ORDER_ID = 1001"))

        # ---- S9 self join
        block("S9  Self-join: a manager's name changes and refreshes every employee below",
              self.update("employees", "\"employee_name\" = 'Benjamin Ortiz'", '"employee_id" = 2'), self.refresh("DT_007"),
              self.check("S9", "employee 3", "Benjamin Ortiz|Ava Chen",
                         f"SELECT {c('MANAGER_NAME', 'SENIOR_MANAGER_NAME')} FROM {T['DT_007']} WHERE EMPLOYEE_ID = 3"),
              self.check("S9", "employee 4", "Benjamin Ortiz|Ava Chen",
                         f"SELECT {c('MANAGER_NAME', 'SENIOR_MANAGER_NAME')} FROM {T['DT_007']} WHERE EMPLOYEE_ID = 4"))

        # ---- S10 many to many
        block("S10  Many-to-many: a new product/tag link, then a tag renamed",
              self.insert("product_tags", product_id=2, tag_id=3), self.refresh("DT_008"),
              self.check("S10", "a: new link row at the product+tag grain", "2-3|Gadget|popular",
                         f"SELECT {c('SNF_KEY', 'PRODUCT_NAME', 'TAG_NAME')} FROM {T['DT_008']} WHERE PRODUCT_ID = 2 AND TAG_ID = 3"),
              self.update("tags", "\"tag_name\" = 'trending'", '"tag_id" = 3'), self.refresh("DT_008"),
              self.check("S10", "b: every link to that tag is refreshed", "2",
                         f"SELECT COUNT(*)::VARCHAR FROM {T['DT_008']} WHERE TAG_NAME = 'trending'"))

        # ---- S11 independent drivers
        block("S11  Independent drivers: the same order id in both sources stays two rows",
              self.insert("online_orders", order_id=5003, customer_id=1, order_amount="10.00"),
              self.insert("store_orders", order_id=5003, store_id=1, customer_id=1, order_amount="20.00"), self.refresh("DT_009"),
              self.check("S11", "channel discriminator keeps the keys apart", "ONLINE-5003,STORE-5003",
                         f"SELECT LISTAGG(SNF_KEY, ',') WITHIN GROUP (ORDER BY SNF_KEY) FROM {T['DT_009']} WHERE ORDER_ID = 5003"))

        # ---- S12 custom CTE
        pr = '"product_id" = 1 AND "effective_date" = \'2026-05-01\''
        block("S12  Custom CTE with RECALCULATE_BY: a new price re-dates its neighbour; deleting it restores the old dates",
              self.insert("product_prices", product_id=1, effective_date="2026-05-01", price="10.99"), self.refresh("DT_010"),
              self.check("S12", "a: previous price now ends 2026-04-30 (29 days); new price ends 2026-06-30 (60 days)",
                         "2026-01-01>2026-03-31:89 ; 2026-04-01>2026-04-30:29 ; 2026-05-01>2026-06-30:60 ; 2026-07-01>open:-",
                         self.price_listing(T, "AND NOT SNF_DELETED_FLAG")),
              self.update("product_prices", "_SNOWFLAKE_DELETED = TRUE", pr), self.refresh("DT_010"),
              self.check("S12", "b: price deleted -> neighbours recalculated back", "2026-01-01>2026-03-31:89 ; 2026-04-01>2026-06-30:90 ; 2026-07-01>open:-",
                         self.price_listing(T, "AND NOT SNF_DELETED_FLAG")),
              self.check("S12", "c: the deleted price is retained, flagged deleted", "DELETE|TRUE",
                         f"SELECT {c('SNF_CDC_STATUS', 'SNF_DELETED_FLAG')} FROM {T['DT_010']} WHERE SNF_KEY = '1-2026-05-01'"))

        # ---- S13 stale event
        c5 = '"country_id" = 5'
        block("S13  Stale event protection: an OLDER event for a key that is already deleted must not revive it",
              self.insert("countries", country_id=5, country_name="Spain", country_code="es"), self.refresh("DT_001"),
              self.update("countries", "_SNOWFLAKE_DELETED = TRUE", c5), self.refresh("DT_001"),
              self.check("S13", "a: deleted", "Spain|DELETE|TRUE",
                         f"SELECT {c('COUNTRY_NAME', 'SNF_CDC_STATUS', 'SNF_DELETED_FLAG')} FROM {T['DT_001']} WHERE COUNTRY_ID = 5"),
              "-- a replayed event with an event time ONE HOUR EARLIER than the delete (a second raw row for the same key)\n"
              f"INSERT INTO {self.raw('countries')} (\"country_id\", \"country_name\", \"country_code\", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)\n"
              f"SELECT 5, 'Spanien', 'xx', DATEADD(HOUR, -1, {self.TS}), DATEADD(HOUR, -1, {self.TS}), FALSE;",
              self.refresh("DT_001"),
              self.check("S13", "b: the late event is rejected, still deleted with the original attributes", "Spain|DELETE|TRUE",
                         f"SELECT {c('COUNTRY_NAME', 'SNF_CDC_STATUS', 'SNF_DELETED_FLAG')} FROM {T['DT_001']} WHERE COUNTRY_ID = 5"))

        # ---- S14 chain: dynamic tables reading dynamic tables (DOWNSTREAM parents, a final table with a fixed lag)
        pk = '"country_id" = 1'
        block("S14  Dynamic tables reading dynamic tables: DT_011/DT_012 -> DT_013 -> DT_014",
              self.refresh("DT_014"),
              self.check("S14", "a: the final table carries what the parents and the intermediate hold", "ALICE SMITH|United States|ALICE SMITH (United States)",
                         f"SELECT {c('CUSTOMER_NAME', 'COUNTRY_NAME', 'REPORT_LABEL')} FROM {T['DT_014']} WHERE CUSTOMER_ID = 1"),
              self.check("S14", "a: a customer whose country does not exist keeps the row, enrichment empty", "DAN BROWN|<null>|DAN BROWN (unknown)",
                         f"SELECT {c('CUSTOMER_NAME', 'COUNTRY_NAME', 'REPORT_LABEL')} FROM {T['DT_014']} WHERE CUSTOMER_ID = 4"),
              self.update("countries", "\"country_name\" = 'USA'", pk), self.refresh("DT_014"),
              self.check("S14", "b: a change in a parent reaches the final table through the intermediate", "USA|ALICE SMITH (USA)",
                         f"SELECT {c('COUNTRY_NAME', 'REPORT_LABEL')} FROM {T['DT_014']} WHERE CUSTOMER_ID = 1"),
              self.update("countries", "_SNOWFLAKE_DELETED = TRUE", pk), self.refresh("DT_014"),
              self.check("S14", "c: a deleted parent row blanks the enrichment down the chain, the customer stays live", "<null>|ALICE SMITH (unknown)|FALSE",
                         f"SELECT {c('COUNTRY_NAME', 'REPORT_LABEL', 'SNF_DELETED_FLAG')} FROM {T['DT_014']} WHERE CUSTOMER_ID = 1"),
              self.update("countries", "_SNOWFLAKE_DELETED = FALSE, \"country_name\" = 'United States'", pk), self.refresh("DT_014"),
              self.check("S14", "d: restored", "United States|ALICE SMITH (United States)",
                         f"SELECT {c('COUNTRY_NAME', 'REPORT_LABEL')} FROM {T['DT_014']} WHERE CUSTOMER_ID = 1"),
              self.update("customers", "_SNOWFLAKE_DELETED = TRUE", '"customer_id" = 3'), self.refresh("DT_014"),
              self.check("S14", "e: a deleted customer is flagged in DT_012, DT_013 and DT_014", "TRUE|TRUE|TRUE",
                         "SELECT " + " || '|' || ".join(f"(SELECT COALESCE(SNF_DELETED_FLAG, FALSE)::VARCHAR FROM {T[t]} WHERE CUSTOMER_ID = 3)" for t in ("DT_012", "DT_013", "DT_014"))),
              self.update("customers", "_SNOWFLAKE_DELETED = FALSE", '"customer_id" = 3'), self.refresh("DT_014"))

        # ---- S15 repeated refresh
        parts = [self.refresh(*self.tids), self.refresh(*self.tids)]
        for tid in self.tids:
            parts.append(self.check("S15", f"{tid}: one row per {self.mk[tid]} after repeated refreshes", "true",
                                    f"SELECT (COUNT(*) = COUNT(DISTINCT {self.mk[tid]}))::VARCHAR FROM {T[tid]}"))
        block("S15  Repeated refresh: no duplicate rows, nothing changes", *parts)

        step.append("""
-- ----------------------------------------------------------------------------------------------------
-- Results
-- ----------------------------------------------------------------------------------------------------
UPDATE sample_results SET result = IFF(expected = actual, 'PASS', 'FAIL');
SELECT result, COUNT(*) AS checks FROM sample_results GROUP BY result ORDER BY result;
SELECT seq, scenario, step, expected, actual, result FROM sample_results ORDER BY seq;
-- Failures only:
-- SELECT * FROM sample_results WHERE result = 'FAIL' ORDER BY seq;
""")
        return "\n".join(step)

    def price_listing(self, T, extra: str) -> str:
        return ("SELECT LISTAGG(EFFECTIVE_DATE::VARCHAR || '>' || COALESCE(PRICE_END_DATE::VARCHAR, 'open') || ':' || "
                "COALESCE(PRICE_DURATION_DAYS::VARCHAR, '-'), ' ; ') WITHIN GROUP (ORDER BY EFFECTIVE_DATE) "
                f"FROM {T['DT_010']} WHERE PRODUCT_ID = 1 {extra}")

    def cleanup(self) -> str:
        dt_names = self.names(self.models[t].target.table for t in self.tids)
        out = [self.banner("06 - cleanup", [
            f"Drops only the objects that carry the marker comment {MARKER} AND have a sample name:",
            f"the dynamic tables in {self.tgt} and the raw tables in {self.src}. Real tables are left alone even if the names match.",
            "First look at what would be dropped:",
        ])]
        out.append(f"""SELECT TABLE_SCHEMA, TABLE_NAME, COMMENT FROM {quote_ident(self.p['SOURCE_DATABASE'])}.INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = '{metadata_name(self.p['SOURCE_SCHEMA'])}' AND COMMENT = '{MARKER}' AND TABLE_NAME IN ({self.names(TABLES)})
UNION ALL
SELECT TABLE_SCHEMA, TABLE_NAME, COMMENT FROM {quote_ident(self.p['TARGET_DATABASE'])}.INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = '{metadata_name(self.p['TARGET_SCHEMA'])}' AND COMMENT = '{MARKER}' AND TABLE_NAME IN ({dt_names});

-- Then drop them (dynamic tables first):
EXECUTE IMMEDIATE $$
BEGIN
  LET dts CURSOR FOR
    SELECT TABLE_NAME FROM {quote_ident(self.p['TARGET_DATABASE'])}.INFORMATION_SCHEMA.TABLES
    WHERE TABLE_SCHEMA = '{metadata_name(self.p['TARGET_SCHEMA'])}' AND COMMENT = '{MARKER}' AND TABLE_NAME IN ({dt_names});
  FOR r IN dts DO
    EXECUTE IMMEDIATE 'DROP DYNAMIC TABLE IF EXISTS {self.tgt}.' || r.TABLE_NAME;
  END FOR;
  LET raws CURSOR FOR
    SELECT TABLE_NAME FROM {quote_ident(self.p['SOURCE_DATABASE'])}.INFORMATION_SCHEMA.TABLES
    WHERE TABLE_SCHEMA = '{metadata_name(self.p['SOURCE_SCHEMA'])}' AND COMMENT = '{MARKER}' AND TABLE_NAME IN ({self.names(TABLES)});
  FOR r IN raws DO
    EXECUTE IMMEDIATE 'DROP TABLE IF EXISTS {self.src}.' || r.TABLE_NAME;
  END FOR;
  RETURN 'sample objects dropped';
END;
$$;
""")
        out.append("-- The databases and schemas are left in place" + (" (the sandbox schemas are empty now; drop them yourself if you like)." if self.sandbox else "."))
        return "\n".join(out) + "\n"

    def write(self):
        files = {"01_setup.sql": self.setup(), "02_raw_tables.sql": self.raw_tables(), "03_initial_load.sql": self.initial_load(),
                 "04_deploy_dynamic_tables.sql": self.deploy(), "05_cdc_scenarios.sql": self.scenarios(), "06_cleanup.sql": self.cleanup()}
        for name, text in files.items():
            (HERE / name).write_text(text, encoding="utf-8")
        (HERE / "data").mkdir(exist_ok=True)
        for t, spec in TABLES.items():
            with (HERE / "data" / f"{t}.csv").open("w", newline="", encoding="utf-8") as fh:
                w = csv.writer(fh)
                w.writerow([c for c, _ in spec["cols"]] + [a for a, _ in AUDIT])
                for r in spec["rows"]:
                    w.writerow(["" if x is None else x for x in r] + [T0, T0, "false"])
        return list(files)


if __name__ == "__main__":
    import argparse
    ap = argparse.ArgumentParser(description="Generate the Snowflake test kit (default: the schemas configured in config/cdc_config.csv).")
    ap.add_argument("--sandbox", action="store_true", help=f"use separate schemas {SANDBOX_SOURCE_SCHEMA} / {SANDBOX_TARGET_SCHEMA} instead of the configured ones")
    ap.add_argument("--database", help="database for both schemas (default: the configured databases)")
    ap.add_argument("--source-schema", help="schema for the raw tables (default: SOURCE_SCHEMA in cdc_config.csv)")
    ap.add_argument("--target-schema", help="schema for the dynamic tables (default: TARGET_SCHEMA in cdc_config.csv)")
    a = ap.parse_args()
    kit = Kit(a.database, a.source_schema, a.target_schema, a.sandbox)
    print("raw tables in", kit.src, "| dynamic tables in", kit.tgt)
    print("wrote", ", ".join(kit.write()), "+ data/*.csv")
