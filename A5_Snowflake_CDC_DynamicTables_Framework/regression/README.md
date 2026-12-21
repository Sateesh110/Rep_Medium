# CDC regression scripts (static Snowflake SQL)

Hand-readable SQL regression scripts for the CDC Dynamic Table framework, one file per scenario of `cdc_test_scenarios.csv`
(35 active scenarios, TC01-TC36 without the retired TC29), plus one consolidated worksheet.

```
regression/
  cdc_test_scenarios.csv     catalog of the scenarios (ID, name, expected result)
  README.md                  this file
  RUN_ALL.sql                the whole suite in ONE worksheet (the 35 files inlined, variables set once at the top)
  test_scripts/TC01.sql ... TC36.sql   (35 files, no TC29)
```

**Honest status:** these scripts were written statically and have NOT been executed in Snowflake by their author. They are plain SQL
(session variables, `IDENTIFIER($var)`, aggregates). They only count as evidence after a person ran them in a Snowflake environment.
A static syntax and structure check was done outside Snowflake (see "Static checks" at the end).

## WARNING - non-production only

The scripts INSERT, UPDATE and DELETE rows in the **raw source tables** and refresh Dynamic Tables. They only ever touch
fixture rows (keys `KEY_BASE + scenario offset + 1..999`), but they must **never** be run against production.
Every file starts with a guard that raises an error (and therefore halts a Run-All) unless you executed `SET CONFIRM_NON_PROD = 'YES'`.

The scripts never create schemas and never clone tables. The regression does not create a test environment: **you prepare a non-production
source schema with the raw tables and deploy the Dynamic Tables from the shipped definition yourself** (BUILD + DEPLOY of the framework).

## Prerequisites

1. A NON-PRODUCTION source schema holding the Openflow raw tables used by the scenarios (`COUNTRIES`, `CUSTOMERS`, `ORDER_ITEMS`,
   `ORDER_ITEM_DISCOUNTS`, `PRODUCT_PRICES`, `EMPLOYEES`, `PRODUCTS`, `TAGS`, `PRODUCT_TAGS`, `ORDERS`, `PAYMENTS`, `SHIPMENTS`)
   with lower-case quoted business columns (`QUOTE_SOURCE_COLUMNS = TRUE`) and the audit columns `_SNOWFLAKE_INSERTED_AT`,
   `_SNOWFLAKE_UPDATED_AT`, `_SNOWFLAKE_DELETED`.
2. All Dynamic Tables of the shipped `config/cdc_definition.csv` deployed in the target schema (22 tables; TC35 reads all of them), initialised and not suspended.
3. A role with INSERT / UPDATE / DELETE on the source tables, SELECT + OPERATE (for `ALTER DYNAMIC TABLE ... REFRESH`) on the Dynamic Tables,
   and a current database + schema where `CREATE TEMPORARY TABLE` is allowed (`USE SCHEMA <db>.<schema>` before running).
4. A running warehouse (`USE WAREHOUSE ...`).

## Session variables (edit them at the top of each file / of RUN_ALL.sql)

| Variable | Default | Meaning |
|---|---|---|
| `CONFIRM_NON_PROD` | `'NO'` | Set to `'YES'` only in a non-production environment. Anything else aborts the script. |
| `SRC_DB`, `SRC_SCHEMA` | `IMX01_FIN_DEV`, `00_ELT_OPF` | `SOURCE_DATABASE` / `SOURCE_SCHEMA` of `cdc_config.csv` (raw tables). |
| `TGT_DB`, `TGT_SCHEMA` | `IMX01_FIN_DEV`, `01_BRONZE_RAW2` | `TARGET_DATABASE` / `TARGET_SCHEMA` (Dynamic Tables). |
| `KEY_BASE` | `9000000000` | Base of all fixture keys. Must be >= 1000000000 (guard). Scenario `TCnn` uses `KEY_BASE + nn*1000 + 1..999`. |
| `PARENT_DELETE_POLICY` | `KEEP_LIVE_BLANK_ENRICHMENT` | The policy the Dynamic Tables were **deployed** with. Only TC10 and TC11 read it. |
| `TS0` | `2020-01-01 00:00:00` | Fixed past anchor of all fixture event timestamps (event `n` = `TS0 + 10*n` minutes). |

Convention (one, used everywhere): the names are quoted and joined into fully qualified object variables
(`SET SRC_COUNTRIES = $SRC_FQN || '.COUNTRIES';`, `SET TGT_DT_COUNTRIES = ...`) and objects are referenced as `IDENTIFIER($SRC_COUNTRIES)`.
Names are always double-quoted, so give them exactly as stored (case-sensitive; the shipped `00_ELT_OPF` / `01_BRONZE_RAW2` start with a digit and need the quotes).

## Running one scenario or all

* **One scenario:** open `test_scripts/TCnn.sql` in a worksheet, `USE` a database/schema and a warehouse, edit the variable block
  (`CONFIRM_NON_PROD` at least), run all statements. The last result shows the scenario row.
* **All scenarios:** open `RUN_ALL.sql`, edit the variable block once at the top, run all statements. The run halts on the first SQL error.
  It ends with a ZZ_SUMMARY row, a count query and `SELECT * FROM RGR_RESULT ORDER BY SCENARIO_ID`.
  A full run issues several hundred statements and many `ALTER DYNAMIC TABLE ... REFRESH` (warehouse credits).

Every file has the same nine sections, in this order: 1 scenario ID and description, 2 test objective, 3 required environment and target objects,
4 test data preparation, 5 CDC operations (INSERT / UPDATE / flagged delete), 6 Dynamic Table refresh (upstream first, explicit `ALTER DYNAMIC TABLE <fqn> REFRESH`),
7 expected result (comments), 8 SQL assertions, 9 cleanup. Scenarios with several steps interleave sections 5 and 6 (operation, refresh, operation, refresh).
A step may carry a *checkpoint assertion* right after its refresh (the state is overwritten by the next step); the checkpoint is collected like any other assertion.

## Reading the result

Assertions are collected in the session-scoped TEMPORARY table `RGR_CHECK` (one row per assertion: `PASSED`, `EXPECTED`, `ACTUAL`),
and each scenario writes exactly one row into the TEMPORARY table `RGR_RESULT` with the columns `SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL, RUN_AT`.

| RESULT | Meaning |
|---|---|
| `PASS` | exactly the expected number of assertions was evaluated and every one passed |
| `FAIL` | an assertion failed, an assertion row is missing, or the data could not be evaluated (zero rows never pass) |
| `NOT_APPLICABLE` | TC10 / TC11 only: the scenario belongs to the other parent-delete policy (never PASS) |
| `NOT_RUN` | TC35 only: not evaluable in SQL (never PASS) |

Expected values are computed from the fixture literals written in the file, never read from the object under test. Each assertion is an aggregate query
(always exactly one row), so a missing target row yields `FAIL`, not silence. `ACTUAL` shows the observed values. A SQL error (missing table, missing column,
NOT NULL violation) stops the script: that is also not a PASS.

RUN_ALL counts `PASS`, `FAIL`, `NOT_RUN` and `NOT_APPLICABLE` separately; the ZZ_SUMMARY verdict is `FAILED` (any FAIL), `INCOMPLETE` (not all 36 result rows = 35 scenarios + `TC35_SUPPLEMENTARY`),
`NO_FAILURES_BUT_NOT_ALL_PASSED` (no FAIL but some NOT_RUN / NOT_APPLICABLE) or `ALL_PASSED`. Because TC35 is always NOT_RUN, `ALL_PASSED` cannot occur by design;
with the shipped configuration the best verdict is `NO_FAILURES_BUT_NOT_ALL_PASSED` (TC35 NOT_RUN, TC10 NOT_APPLICABLE).

## Cleanup

Section 9 of every file (and therefore RUN_ALL) deletes the fixture rows by key range from every source table the scenario used, refreshes the same Dynamic Tables
(so the targets drop the fixture rows), and drops scenario-specific temporary tables. Section 4a also removes leftovers of an aborted earlier run, so a script is re-runnable.
`RGR_CHECK` / `RGR_RESULT` are TEMPORARY tables that stay until the session ends (RUN_ALL needs them for the summary). If a run was interrupted by an error,
fix the cause and re-run the same file: its 4a step cleans the fixture range first.
Nothing outside the key range `KEY_BASE + nn*1000 .. + 999` is ever modified.

## Policy scenarios (TC10 / TC11)

The shipped `PARENT_DELETE_POLICY` is `KEEP_LIVE_BLANK_ENRICHMENT`: TC11 runs and TC10 reports `NOT_APPLICABLE`.
To exercise TC10: set `PARENT_DELETE_POLICY` to `PROPAGATE_DELETE` in `config/cdc_config.csv`, BUILD and DEPLOY again, set the session variable
`PARENT_DELETE_POLICY` to `PROPAGATE_DELETE`; TC10 then runs and TC11 reports `NOT_APPLICABLE`. If the variable does not match the deployment the
behavioural assertion fails (it never silently passes). The fixture statements of the non-applicable scenario still run and are cleaned up.

## Scenario to target mapping

Targets are concrete Dynamic Tables of the shipped definition. Section 6 of each file lists the Dynamic Tables it refreshes, upstream first.

| ID | Name | applies_when | Target | Notes |
|---|---|---|---|---|
| TC01 | Initial load | ALWAYS | DT_COUNTRIES | plain driver, TRIM / UPPER transformations |
| TC02 | Child INSERT | ALWAYS | DT_COUNTRIES |  |
| TC03 | Child UPDATE | ALWAYS | DT_COUNTRIES |  |
| TC04 | Hard delete at the source (flagged) | ALWAYS | DT_COUNTRIES | hard delete modelled as a newer flagged delete event row |
| TC05 | Logical delete at the source (flagged) | ALWAYS | DT_COUNTRIES | logical delete = flag set on the existing row |
| TC06 | Child restore | ALWAYS | DT_COUNTRIES |  |
| TC07 | Duplicate child | ALWAYS | DT_COUNTRIES | three events of one key, newest wins regardless of physical order |
| TC08 | Duplicate parent | LOOKUP | DT_CUSTOMERS | lookup DT_COUNTRIES, parent delivered twice |
| TC09 | Parent UPDATE | LOOKUP | DT_CUSTOMERS | lookup DT_COUNTRIES |
| TC10 | Parent DELETE - propagate | POLICY_PROPAGATE | DT_CUSTOMERS | NOT_APPLICABLE unless deployed with PROPAGATE_DELETE (see Policy scenarios) |
| TC11 | Parent DELETE - keep live | POLICY_KEEP | DT_CUSTOMERS | NOT_APPLICABLE unless deployed with KEEP_LIVE_BLANK_ENRICHMENT (shipped value) |
| TC12 | Parent restore | LOOKUP | DT_CUSTOMERS | valid under both policies |
| TC13 | Missing parent | LOOKUP | DT_CUSTOMERS |  |
| TC14 | Late parent arrival | LOOKUP | DT_CUSTOMERS |  |
| TC15 | Composite key change | COMPOSITE_PK | DT_ORDER_ITEMS | composite key (order_id, line_id), derived SNF_KEY |
| TC16 | Child and parent change together | LOOKUP | DT_CUSTOMERS |  |
| TC17 | Same timestamp | ALWAYS | DT_COUNTRIES | tie: delete wins, both physical orders |
| TC18 | Newer DELETE vs. older active row | ALWAYS | DT_COUNTRIES |  |
| TC19 | Late UPDATE after DELETE | ALWAYS | DT_COUNTRIES |  |
| TC20 | Repeated refresh | ALWAYS | DT_COUNTRIES |  |
| TC21 | Missing derived-key component | DERIVED_KEY | DT_ORDER_ITEMS | needs line_id nullable in the raw table |
| TC22 | Multi-level lookup change | CHAIN | DT_CHAIN_CUSTOMER_REPORT | 4-level chain DT_CHAIN_* |
| TC23 | Self-join manager update | SELF_JOIN | DT_EMPLOYEE_HIERARCHY | DT_EMPLOYEES joined twice (mgr, senior_mgr) |
| TC24 | Multiple child changes | AGGREGATE | DT_ORDER_ITEM_DETAILS | child DT_ORDER_ITEM_DISCOUNTS, SUM(discount_amount) |
| TC25 | One-to-many aggregation | AGGREGATE | DT_ORDER_SUMMARY | three child sets (items, payments, shipments), orders lookups left empty |
| TC26 | Many-to-many relationship | BRIDGE | DT_PRODUCT_TAGS | bridge product_tags, lookups DT_PRODUCTS and DT_TAGS |
| TC27 | New product price | CTE | DT_PRODUCT_PRICE_HISTORY | business rule from custom_ctes/price_end_date.sql |
| TC28 | Product price deletion | CTE | DT_PRODUCT_PRICE_HISTORY | business rule from custom_ctes/price_end_date.sql |
| TC30 | Unrelated source change | ALWAYS | DT_COUNTRIES | snapshot compare via a TEMPORARY table |
| TC31 | Conditional transformation | CONDITIONAL | DT_ORDER_SUMMARY | business rule = PAYMENT_STATUS CASE in cdc_definition.csv |
| TC32 | Parent restore after child DELETE | LOOKUP | DT_CUSTOMERS |  |
| TC33 | Relationship key changes | RELATIONSHIP | DT_CUSTOMERS | child relationship key moves from one parent to another |
| TC34 | Composite join | COMPOSITE_JOIN | DT_ORDER_ITEM_DETAILS | composite join (order_id AND line_id) to DT_ORDER_ITEM_DISCOUNTS |
| TC35 | Duplicate target key | ALWAYS | all 22 DTs (supplementary) | NOT_RUN by design + TC35_SUPPLEMENTARY (key uniqueness in all 22 Dynamic Tables) |
| TC36 | CTE result unique per target key | CTE | DT_PRODUCT_PRICE_HISTORY | business rule from custom_ctes/price_end_date.sql, duplicate would surface as FAIL |

## Limitations and assumptions

* **Not executed here.** No Snowflake was available to the author. No script has been run; syntax was only checked statically.
* **Source columns:** a fixture row inserts only the columns the definition reads plus the three audit columns. A raw table that has other
  NOT NULL columns without a default makes the INSERT fail (the script stops with an error): add those columns to the INSERT statements of that table.
  Assumed raw columns: `countries(country_id, country_name, country_code)`, `customers(customer_id, customer_name, country_id, customer_code)`,
  `order_items(order_id, line_id, product_id, quantity, unit_price)`, `order_item_discounts(discount_id, order_id, line_id, discount_amount)`,
  `product_prices(product_id, effective_date, price)`, `employees(employee_id, employee_name, manager_id)`, `products(product_id, product_name)`, `tags(tag_id, tag_name)`,
  `product_tags(product_id, tag_id)`, `orders(order_id, customer_id, order_timestamp, store_id, employee_id)`, `payments(payment_id, order_id, payment_amount)`,
  `shipments(shipment_id, order_id, shipment_date)`. TC21 additionally needs `order_items.line_id` to accept NULL.
* **Column quoting:** the scripts assume `QUOTE_SOURCE_COLUMNS = TRUE` (lower-case quoted business columns, as shipped). With `FALSE` the quoted column names must be upper-cased in the INSERT / UPDATE / DELETE statements.
  Audit columns are written unquoted (upper case), as in the shipped config; adapt them if `INSERTED_AT`, `UPDATED_AT` or `DELETED_FLAG` differ.
* **Hard delete** at the source is modelled, as in the catalog, as a flagged delete event (`_SNOWFLAKE_DELETED = TRUE`): TC04 inserts a newer delete event row, TC05 flags the existing row.
* **TC35 (duplicate target key / duplicated target attribute)** is validated by the engine's configuration validation in BUILD. A worksheet cannot exercise it, so the TC35 result is always
  `NOT_RUN`, never PASS. The file adds a separately labelled `TC35_SUPPLEMENTARY` check (key uniqueness in all 22 deployed Dynamic Tables, requires all of them to exist).
* **Business-rule scenarios (TC27, TC28, TC31, TC36):** the expected values come from `custom_ctes/price_end_date.sql` (PRICE_END_DATE, PRICE_DURATION_DAYS, PRICE_STATUS) and from the
  PAYMENT_STATUS `CASE` in `cdc_definition.csv`. If either definition changes, review the assertions of those files.
* **TC36:** a CTE returning two rows for one key would duplicate the joined target row; the assertion `COUNT(*) = COUNT(DISTINCT SNF_KEY) = 3` then fails.
* **TC25 / TC31** use `DT_ORDER_SUMMARY`; the lookups of `DT_ORDERS` (`DT_CUSTOMERS`, `DT_STORES`, `DT_EMPLOYEES`) are not populated (fixture orders reference keys without parent rows), those Dynamic Tables are not refreshed by the scripts.
* **Refresh behaviour:** a manual refresh is issued per Dynamic Table, upstream first. Whether Snowflake refreshes an upstream table implicitly is irrelevant to the order used here.
  A Dynamic Table that is suspended or never initialised will fail the `ALTER ... REFRESH` (script error, not a PASS).
* **MULTI_DRIVER** (`DT_CUSTOMER_TRANSACTIONS`) has no catalog scenario and is only touched by the TC35 supplementary uniqueness check.
* **Shared environment:** running scripts concurrently in several sessions against the same tables is not supported (fixture ranges and refreshes are shared).
  A concurrent refresh by the target lag may pick up fixture rows at any time: that is harmless, the scripts always refresh explicitly before they assert.
* Tie policy (TC17) documented as: the delete event wins (the engine orders by event timestamp, then by the delete flag).

## Static checks done on these files (outside Snowflake)

Performed with a throwaway script (not part of the project): 35 files with the exact IDs and no TC29; statement splitting with quote/comment awareness and every statement terminated by `;`;
no `;` inside strings or comments; balanced parentheses and quotes per statement; all nine sections present and in order; the non-production guard is the first executable statement; the
cleanup section is present; ASCII only. `sqlglot` was not installed, so no SQL parser was applied.
