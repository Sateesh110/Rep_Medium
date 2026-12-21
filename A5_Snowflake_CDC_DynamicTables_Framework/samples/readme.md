# Sandbox test kit

Sample Openflow-style CDC raw tables, data, the generated dynamic tables and a CDC test script with expected results, for the example configuration in `config/`.
Everything is generated from `config/` by `python -I samples/make_samples.py [--database DB] [--source-schema S] [--target-schema T]` (re-run it after changing the config; `tests/` fails if the files are stale).

> **Status:** written from the framework rules and **never executed in Snowflake**. Nine of the ten tables are plain `CREATE DYNAMIC TABLE ... AS SELECT` (the NATIVE strategy, the default); `DT_010` uses the custom `CUSTOM_INCREMENTAL` engine,
> which is the proposed, unproven design. The kit finds out what Snowflake accepts. A failure is a finding (see `cdc_framework.md` section 9), not necessarily a bug in the kit.

## Where it runs
By default the kit uses the schemas in `config/cdc_config.csv`: the 16 sample raw tables go into `IX01_DEV."00_ELT_OPF"` and the 10 dynamic tables into `IX01_DEV."01_BRONZE_RAW2"`.
Those schemas may hold real objects, so every script that changes anything is **guarded**:

| Script | Guard |
|---|---|
| `02` | plain `CREATE TABLE`: it fails if a table of that name exists, it never overwrites. Each table is created with `COMMENT = 'CDC_SAMPLE_KIT'` |
| `03`, `05` | start with a check that all 16 raw tables carry the marker; otherwise they stop with an error **before any INSERT, UPDATE or DELETE**. A real table with a sample name (`orders`, `customers`, ...) can therefore never be changed |
| `04` | plain `CREATE DYNAMIC TABLE` (not `OR REPLACE`): it fails if one exists. Each new table is then marked with the same comment |
| `06` | drops only objects that carry the marker **and** have a sample name; it first lists what it would drop |

Prefer total separation? `python -I samples/make_samples.py --sandbox` uses `CDC_SAMPLE_RAW` / `CDC_SAMPLE_DT` in the same databases instead; `--database`, `--source-schema` and `--target-schema` choose other names.
The warehouse from the config (`WH_CDC_XS` today) must exist; the `CREATE WAREHOUSE` line in `01` is commented out. Run everything with a development role that may create tables and dynamic tables in those schemas.
Because the guards use Snowflake Scripting and `INFORMATION_SCHEMA` they are, like the rest of the kit, written but not yet run: if a guard itself errors, that stops the script too, which is the safe direction.

## Run order
| Step | File | What it does |
|---|---|---|
| 1 | `01_setup.sql` | `CREATE ... IF NOT EXISTS` for the database(s) and the two schemas, then `USE WAREHOUSE` |
| 2 | `02_raw_tables.sql` | 16 raw tables: lower-case quoted columns + `_SNOWFLAKE_INSERTED_AT / _UPDATED_AT / _DELETED`, `CHANGE_TRACKING = TRUE` (plain `CREATE TABLE` with a marker comment: fails rather than overwrite) |
| 3 | `03_initial_load.sql` | the sample rows (also in `data/*.csv`, e.g. for the Snowsight load wizard); all stamped `2026-01-01 08:00:00` |
| 4 | `04_deploy_dynamic_tables.sql` | the 10 generated dynamic tables, `DT_001` ... `DT_010` (as `reference/*.sql`, but `CREATE`, not `CREATE OR REPLACE`) |
| 5 | `05_cdc_scenarios.sql` | refreshes them, then changes the raw tables scenario by scenario and records expected vs actual; the last queries show PASS / FAIL |
| 6 | `06_cleanup.sql` | lists, then drops, only the marked sample dynamic tables and raw tables |

Run `05` in one worksheet with *Run all*; it uses a session-scoped temporary results table. Re-running from scratch: `06`, then `02` ... `05`. The sample tables use the framework's example names; if a real table already has one of them, `02` fails and the guards in `03` / `05` stop the run, which is intended.

## The data
16 small tables of a generic e-commerce domain, with deliberate edge cases: a customer whose country does not exist yet (missing parent), a name with spaces and lower case (normalisation), an employee without a manager (self-join),
an order without an employee, and the same order ids in two independent sources. Raw tables hold one row per key, as the Openflow destination does; deletes are the flag `_SNOWFLAKE_DELETED = TRUE` on a row that stays (no scenario removes a row from a raw table). Duplicates only appear where a scenario adds one on purpose (a replayed event).

## What `05` covers
| Scenario | Pattern / rule | Targets |
|---|---|---|
| S0 | initial load, normalisation, chained lookups, aggregation, composite key and join, self-join, bridge, two drivers, custom CTE | all 10 |
| S1 | insert, update, logical delete (attributes kept), restore | `DT_001` |
| S2 | parent update through a chain; unrelated rows untouched | `DT_002`, `DT_003` |
| S3 | late parent arrival | `DT_002` |
| S4 | parent logical delete (keep live, blank enrichment) and restore | `DT_003` |
| S5 | hard delete of a parent at the source (the flag) | `DT_003`, `DT_009` |
| S6 | hard delete of a child at the source (the flag): row retained, totals recalculated | `DT_005`, `DT_004` |
| S7 | one-to-many aggregation: add / delete a payment, duplicate source rows | `DT_004` |
| S8 | composite key change as Openflow delivers it: old row flagged deleted + a new row | `DT_005`, `DT_004` |
| S9 | self-join manager rename | `DT_007` |
| S10 | many-to-many link added, tag renamed | `DT_008` |
| S11 | independent drivers, same order id | `DT_009` |
| S12 | custom CTE with `RECALCULATE_BY`: a new price re-dates its neighbour, deletion restores it | `DT_010` |
| S13 | stale event: an older event for a deleted key is rejected | `DT_001` |
| S14 | repeated refresh: one row per MERGE key | all 10 |

## If something fails
0. **A guard stops a script** (`STOP: a table in the source schema has a sample-kit name ...`): a table with a sample name already exists and was not created by `02`. Nothing was changed; use `--sandbox` or other schema names.
1. **`04` rejects a statement**: keep the **whole** error text. For a NATIVE table check the query (`python -I utilities/dt_generator.py <id> --select-only`, then `EXPLAIN`) and `refresh_mode` in `SHOW DYNAMIC TABLES`. For `DT_010` (`CUSTOM_INCREMENTAL`, `REFRESH USING`, `MERGE INTO SELF`, `CHANGES`) it is open item 1 or 9 in `cdc_framework.md` section 9.
2. **S0 counts are 0 for `DT_010` only**: the custom engine's first refresh does not backfill existing rows (initialization is an open item). The native tables are computed from the current source state and do not have this problem.
3. **S5 / S6 / S8 fail**: they model deletes the way Openflow delivers them (`_SNOWFLAKE_DELETED = TRUE` on a row that stays; a key change = old row flagged + new row). Compare `expected` and `actual`; the native tables read only the flag and the latest record per key.
4. **S12 (`DT_010`, custom) fails**: the custom engine is unproven (`cdc_framework.md` section 9).
5. Any other FAIL: compare `expected` and `actual`, then open the generated CTEs in `reference/` for the affected target.
Timestamps in `05` are `CURRENT_TIMESTAMP` (so event order is real); the only literal time check is S2 (the initial-load stamp).
