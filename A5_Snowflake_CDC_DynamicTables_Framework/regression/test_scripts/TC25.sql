-- Regression script TC25 - see sections 1-9 below. NON-PRODUCTION ONLY. Static SQL, not executed by the author.
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC25
--    Name ............. One-to-many aggregation
--    Category ......... Transformations
--    Catalog result ... Correct totals without multiplication
--    Applies when ..... AGGREGATE
--    Bound target ..... DT_ORDER_SUMMARY

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    One parent with several children in three different child sets: every aggregate is correct, nothing is multiplied by the size of the other child sets.

-- ======================================================================================================================
-- 3. REQUIRED ENVIRONMENT AND TARGET OBJECTS
-- ======================================================================================================================
--    NON-PRODUCTION ONLY: this script INSERTs, UPDATEs and DELETEs rows of the raw source tables (fixture rows only: keys SC_KEY+1 .. SC_KEY+999).
--    Nothing is created except two session-scoped TEMPORARY harness tables (RGR_CHECK, RGR_RESULT) in the current schema. No schema is created, no table is cloned.
--    Raw source tables in <SRC_DB>.<SRC_SCHEMA> (only the columns listed here are written, plus the audit columns
--    _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED):
--        ORDERS                 (order_id, customer_id, order_timestamp, store_id, employee_id)
--        ORDER_ITEMS            (order_id, line_id, product_id, quantity, unit_price)
--        PAYMENTS               (payment_id, order_id, payment_amount)
--        SHIPMENTS              (shipment_id, order_id, shipment_date)
--    Dynamic Tables in <TGT_DB>.<TGT_SCHEMA>, deployed from the shipped definition, initialised and not suspended:
--        DT_ORDERS, DT_ORDER_ITEMS, DT_ORDER_SUMMARY, DT_PAYMENTS, DT_SHIPMENTS
--    Role: INSERT / UPDATE / DELETE on the source tables, SELECT and OPERATE (ALTER ... REFRESH) on the Dynamic Tables, a current database + schema (USE SCHEMA) that
--    allows CREATE TEMPORARY TABLE.
--    The lookups of DT_ORDERS (DT_CUSTOMERS, DT_STORES, DT_EMPLOYEES) are left untouched: the fixture orders refer to keys that have no parent row, so enrichment is NULL.

-- >>> COMMON-BEGIN (stripped in RUN_ALL.sql: set once at its top)
SET CONFIRM_NON_PROD = 'NO';   -- EDIT: set to 'YES' ONLY in a NON-PRODUCTION environment (these scripts INSERT / UPDATE / DELETE source rows)
SELECT TO_NUMBER(IFF($CONFIRM_NON_PROD = 'YES', '1', 'ABORT: set CONFIRM_NON_PROD=YES only in a non-production environment')) AS NON_PROD_GUARD;
-- ----------------------------------------------------------------------------------------------------------------------
-- ENVIRONMENT SETTINGS - EDIT THE VALUES BELOW. Defaults are the values of config/cdc_config.csv.
-- Names are always double-quoted by this script, so give them exactly as they are stored (case-sensitive).
-- ----------------------------------------------------------------------------------------------------------------------
SET SRC_DB                = 'IMX01_FIN_DEV';                    -- SOURCE_DATABASE : database of the Openflow raw tables
SET SRC_SCHEMA            = '00_ELT_OPF';                       -- SOURCE_SCHEMA   : schema of the Openflow raw tables
SET TGT_DB                = 'IMX01_FIN_DEV';                    -- TARGET_DATABASE : database of the deployed Dynamic Tables
SET TGT_SCHEMA            = '01_BRONZE_RAW2';                   -- TARGET_SCHEMA   : schema of the deployed Dynamic Tables
SET KEY_BASE              = 9000000000;                         -- fixture key base, far away from production-like keys (>= 1000000000)
SET PARENT_DELETE_POLICY  = 'KEEP_LIVE_BLANK_ENRICHMENT';       -- PARENT_DELETE_POLICY the Dynamic Tables were DEPLOYED with (only TC10 / TC11 read it)
SET TS0                   = '2020-01-01 00:00:00';              -- anchor of all fixture event timestamps (a fixed past time)
SET SRC_FQN = '"' || $SRC_DB || '"."' || $SRC_SCHEMA || '"';
SET TGT_FQN = '"' || $TGT_DB || '"."' || $TGT_SCHEMA || '"';
SELECT TO_NUMBER(IFF($KEY_BASE >= 1000000000, '1', 'ABORT: KEY_BASE must be at least 1000000000 so that fixture keys never touch real data')) AS KEY_BASE_GUARD;

-- Objects used by this scenario (fully qualified, quoted)
SET SRC_ORDERS = $SRC_FQN || '.ORDERS';
SET SRC_ORDER_ITEMS = $SRC_FQN || '.ORDER_ITEMS';
SET SRC_PAYMENTS = $SRC_FQN || '.PAYMENTS';
SET SRC_SHIPMENTS = $SRC_FQN || '.SHIPMENTS';
SET TGT_DT_ORDERS = $TGT_FQN || '.DT_ORDERS';
SET TGT_DT_ORDER_ITEMS = $TGT_FQN || '.DT_ORDER_ITEMS';
SET TGT_DT_ORDER_SUMMARY = $TGT_FQN || '.DT_ORDER_SUMMARY';
SET TGT_DT_PAYMENTS = $TGT_FQN || '.DT_PAYMENTS';
SET TGT_DT_SHIPMENTS = $TGT_FQN || '.DT_SHIPMENTS';

-- Session-scoped harness tables (TEMPORARY: they vanish with the session and are created in the current schema).
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_CHECK (
    SCENARIO_ID VARCHAR, CHECK_NO NUMBER, CHECK_NAME VARCHAR, PASSED BOOLEAN, EXPECTED VARCHAR, ACTUAL VARCHAR);
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_RESULT (
    SCENARIO_ID VARCHAR, TARGET_TABLE VARCHAR, RESULT VARCHAR, EXPECTED VARCHAR, ACTUAL VARCHAR, RUN_AT TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP());
-- <<< COMMON-END

-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 25000;   -- fixture keys of TC25 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_ORDERS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_ORDER_ITEMS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_PAYMENTS) WHERE "payment_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_SHIPMENTS) WHERE "shipment_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC25';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC25';

-- 4c. baseline fixture rows
-- order 1 with 2 items, 2 payments and 3 shipments
INSERT INTO IDENTIFIER($SRC_ORDERS)
    ("order_id", "customer_id", "order_timestamp", "store_id", "employee_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, $SC_KEY + 601, TIMESTAMP '2021-02-01 10:00:00', $SC_KEY + 701, $SC_KEY + 801,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- order 2 without any child
INSERT INTO IDENTIFIER($SRC_ORDERS)
    ("order_id", "customer_id", "order_timestamp", "store_id", "employee_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, $SC_KEY + 601, TIMESTAMP '2021-02-01 10:00:00', $SC_KEY + 701, $SC_KEY + 801,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- items: 2 x 10.00 and 3 x 5.00
INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 1, $SC_KEY + 501, 2, 10.00,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 2, $SC_KEY + 501, 3, 5.00,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- payments: 10.00 + 4.00
INSERT INTO IDENTIFIER($SRC_PAYMENTS)
    ("payment_id", "order_id", "payment_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, $SC_KEY + 1, 10.00,
       DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_PAYMENTS)
    ("payment_id", "order_id", "payment_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, $SC_KEY + 1, 4.00,
       DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), FALSE;

-- shipments on three dates (latest 2021-02-05)
INSERT INTO IDENTIFIER($SRC_SHIPMENTS)
    ("shipment_id", "order_id", "shipment_date", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, $SC_KEY + 1, DATE '2021-02-01',
       DATEADD(MINUTE, 40, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 40, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_SHIPMENTS)
    ("shipment_id", "order_id", "shipment_date", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, $SC_KEY + 1, DATE '2021-02-05',
       DATEADD(MINUTE, 40, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 40, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_SHIPMENTS)
    ("shipment_id", "order_id", "shipment_date", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 3, $SC_KEY + 1, DATE '2021-02-03',
       DATEADD(MINUTE, 40, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 40, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS: refresh the chain (upstream first)
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PAYMENTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_SHIPMENTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDERS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_SUMMARY) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- order 1: TOTAL_QUANTITY 5, TOTAL_ORDER_AMOUNT 35.00, TOTAL_PAID 14.00, SHIPMENT_COUNT 3, LAST_SHIPMENT_DATE 2021-02-05, BALANCE_DUE 21.00, PARTIALLY_PAID
-- order 2: NULL totals, SHIPMENT_COUNT 0, BALANCE_DUE 0.00, UNPAID
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC25', 1, 'totals are not multiplied by the other child sets',
       COALESCE(COUNT(*) = 2
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1, TOTAL_QUANTITY, NULL)) = 5
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1, TOTAL_ORDER_AMOUNT, NULL)) = 35.00
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1, TOTAL_PAID, NULL)) = 14.00
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1, SHIPMENT_COUNT, NULL)) = 3
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1, LAST_SHIPMENT_DATE, NULL)) = DATE '2021-02-05'
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1, BALANCE_DUE, NULL)) = 21.00
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1, PAYMENT_STATUS, NULL)) = 'PARTIALLY_PAID'
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1, ORDER_DATE, NULL)) = DATE '2021-02-01'
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1, CURRENCY_CODE, NULL)) = 'USD', FALSE),
       'order 1 (2 items, 2 payments, 3 shipments = 12 join combinations): quantity 5, amount 35.00, paid 14.00, shipments 3, last shipment 2021-02-05, balance 21.00, PARTIALLY_PAID',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'qty=' || COALESCE((MAX(IFF(ORDER_ID = $SC_KEY + 1, TOTAL_QUANTITY, NULL)))::VARCHAR, 'NULL') || ' | ' ||
              'amount=' || COALESCE((MAX(IFF(ORDER_ID = $SC_KEY + 1, TOTAL_ORDER_AMOUNT, NULL)))::VARCHAR, 'NULL') || ' | ' ||
              'paid=' || COALESCE((MAX(IFF(ORDER_ID = $SC_KEY + 1, TOTAL_PAID, NULL)))::VARCHAR, 'NULL') || ' | ' ||
              'shipments=' || COALESCE((MAX(IFF(ORDER_ID = $SC_KEY + 1, SHIPMENT_COUNT, NULL)))::VARCHAR, 'NULL') || ' | ' ||
              'balance=' || COALESCE((MAX(IFF(ORDER_ID = $SC_KEY + 1, BALANCE_DUE, NULL)))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_ORDER_SUMMARY)
WHERE ORDER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC25', 2, 'order without children',
       COALESCE((COUNT_IF(ORDER_ID = $SC_KEY + 2) = 1 AND COUNT_IF((ORDER_ID = $SC_KEY + 2) AND TOTAL_QUANTITY IS NOT NULL) = 0)
           AND (COUNT_IF(ORDER_ID = $SC_KEY + 2) = 1 AND COUNT_IF((ORDER_ID = $SC_KEY + 2) AND TOTAL_PAID IS NOT NULL) = 0)
           AND MAX(IFF(ORDER_ID = $SC_KEY + 2, SHIPMENT_COUNT, NULL)) = 0
           AND MAX(IFF(ORDER_ID = $SC_KEY + 2, BALANCE_DUE, NULL)) = 0.00
           AND MAX(IFF(ORDER_ID = $SC_KEY + 2, PAYMENT_STATUS, NULL)) = 'UNPAID', FALSE),
       'order 2: no quantity / paid (NULL), SHIPMENT_COUNT 0, BALANCE_DUE 0.00, UNPAID',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'shipments=' || COALESCE((MAX(IFF(ORDER_ID = $SC_KEY + 2, SHIPMENT_COUNT, NULL)))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(IFF(ORDER_ID = $SC_KEY + 2, PAYMENT_STATUS, NULL)))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_ORDER_SUMMARY)
WHERE ORDER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC25', 'DT_ORDER_SUMMARY',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC25';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC25';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_ORDERS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_ORDER_ITEMS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_PAYMENTS) WHERE "payment_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_SHIPMENTS) WHERE "shipment_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PAYMENTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_SHIPMENTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDERS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_SUMMARY) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC25';

-- >>> DISPLAY-BEGIN (stripped in RUN_ALL.sql: it prints one summary at the end)
-- result of TC25 (captured in section 8 before the cleanup)
SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC25';
-- <<< DISPLAY-END
