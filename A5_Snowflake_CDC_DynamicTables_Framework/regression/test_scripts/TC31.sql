-- Regression script TC31 - see sections 1-9 below. NON-PRODUCTION ONLY. Static SQL, not executed by the author.
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC31
--    Name ............. Conditional transformation
--    Category ......... Transformations
--    Catalog result ... Expected business value
--    Applies when ..... CONDITIONAL
--    Bound target ..... DT_ORDER_SUMMARY

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    The conditional transformation PAYMENT_STATUS (CASE in cdc_definition.csv) returns the expected business value, including its boundaries.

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
--    Dynamic Tables in <TGT_DB>.<TGT_SCHEMA>, deployed from the shipped definition, initialised and not suspended:
--        DT_ORDERS, DT_ORDER_ITEMS, DT_ORDER_SUMMARY, DT_PAYMENTS
--    Role: INSERT / UPDATE / DELETE on the source tables, SELECT and OPERATE (ALTER ... REFRESH) on the Dynamic Tables, a current database + schema (USE SCHEMA) that
--    allows CREATE TEMPORARY TABLE.
--    Business rule source: cdc_definition.csv, target DT_ORDER_SUMMARY, attribute PAYMENT_STATUS:
--      CASE WHEN TOTAL_PAID >= TOTAL_ORDER_AMOUNT THEN 'PAID' WHEN TOTAL_PAID > 0 THEN 'PARTIALLY_PAID' ELSE 'UNPAID' END
--    The expected values below come from THAT definition. If the CASE changes, review every assertion of this script.
--    No shipments are used: DT_SHIPMENTS is not touched by this scenario.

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
SET TGT_DT_ORDERS = $TGT_FQN || '.DT_ORDERS';
SET TGT_DT_ORDER_ITEMS = $TGT_FQN || '.DT_ORDER_ITEMS';
SET TGT_DT_ORDER_SUMMARY = $TGT_FQN || '.DT_ORDER_SUMMARY';
SET TGT_DT_PAYMENTS = $TGT_FQN || '.DT_PAYMENTS';

-- Session-scoped harness tables (TEMPORARY: they vanish with the session and are created in the current schema).
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_CHECK (
    SCENARIO_ID VARCHAR, CHECK_NO NUMBER, CHECK_NAME VARCHAR, PASSED BOOLEAN, EXPECTED VARCHAR, ACTUAL VARCHAR);
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_RESULT (
    SCENARIO_ID VARCHAR, TARGET_TABLE VARCHAR, RESULT VARCHAR, EXPECTED VARCHAR, ACTUAL VARCHAR, RUN_AT TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP());
-- <<< COMMON-END

-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 31000;   -- fixture keys of TC31 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_ORDERS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_ORDER_ITEMS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_PAYMENTS) WHERE "payment_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC31';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC31';

-- 4c. baseline fixture rows
INSERT INTO IDENTIFIER($SRC_ORDERS)
    ("order_id", "customer_id", "order_timestamp", "store_id", "employee_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, $SC_KEY + 601, TIMESTAMP '2021-02-01 10:00:00', $SC_KEY + 701, $SC_KEY + 801,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- order 1: one item, amount 100.00
INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 1, $SC_KEY + 501, 1, 100.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDERS)
    ("order_id", "customer_id", "order_timestamp", "store_id", "employee_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, $SC_KEY + 601, TIMESTAMP '2021-02-01 10:00:00', $SC_KEY + 701, $SC_KEY + 801,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 1, $SC_KEY + 501, 1, 100.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDERS)
    ("order_id", "customer_id", "order_timestamp", "store_id", "employee_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 3, $SC_KEY + 601, TIMESTAMP '2021-02-01 10:00:00', $SC_KEY + 701, $SC_KEY + 801,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 3, 1, $SC_KEY + 501, 1, 100.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDERS)
    ("order_id", "customer_id", "order_timestamp", "store_id", "employee_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 4, $SC_KEY + 601, TIMESTAMP '2021-02-01 10:00:00', $SC_KEY + 701, $SC_KEY + 801,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 4, 1, $SC_KEY + 501, 1, 100.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- order 1 pays 100.00 (paid = amount)
INSERT INTO IDENTIFIER($SRC_PAYMENTS)
    ("payment_id", "order_id", "payment_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, $SC_KEY + 1, 100.00,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- order 2 pays 40.00
INSERT INTO IDENTIFIER($SRC_PAYMENTS)
    ("payment_id", "order_id", "payment_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, $SC_KEY + 2, 40.00,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- order 4 pays 120.00 (overpaid)
INSERT INTO IDENTIFIER($SRC_PAYMENTS)
    ("payment_id", "order_id", "payment_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 3, $SC_KEY + 4, 120.00,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PAYMENTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDERS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_SUMMARY) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC31', 1, 'payment status of four orders',
       COALESCE(COUNT(*) = 4
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1, PAYMENT_STATUS, NULL)) = 'PAID'
           AND MAX(IFF(ORDER_ID = $SC_KEY + 2, PAYMENT_STATUS, NULL)) = 'PARTIALLY_PAID'
           AND MAX(IFF(ORDER_ID = $SC_KEY + 3, PAYMENT_STATUS, NULL)) = 'UNPAID'
           AND MAX(IFF(ORDER_ID = $SC_KEY + 4, PAYMENT_STATUS, NULL)) = 'PAID'
           AND MAX(IFF(ORDER_ID = $SC_KEY + 2, TOTAL_PAID, NULL)) = 40.00
           AND MAX(IFF(ORDER_ID = $SC_KEY + 2, BALANCE_DUE, NULL)) = 60.00
           AND (COUNT_IF(ORDER_ID = $SC_KEY + 3) = 1 AND COUNT_IF((ORDER_ID = $SC_KEY + 3) AND TOTAL_PAID IS NOT NULL) = 0), FALSE),
       'order 1 paid 100 of 100 = PAID, order 2 paid 40 of 100 = PARTIALLY_PAID (balance 60.00), order 3 nothing paid = UNPAID, order 4 paid 120 of 100 = PAID',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'statuses=' || COALESCE((LISTAGG(PAYMENT_STATUS, ',') WITHIN GROUP (ORDER BY ORDER_ID))::VARCHAR, 'NULL') || ' | ' ||
              'balances=' || COALESCE((LISTAGG(BALANCE_DUE::VARCHAR, ',') WITHIN GROUP (ORDER BY ORDER_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_ORDER_SUMMARY)
WHERE ORDER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: further payments
-- ======================================================================================================================
-- order 2 pays the remaining 60.00
INSERT INTO IDENTIFIER($SRC_PAYMENTS)
    ("payment_id", "order_id", "payment_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 4, $SC_KEY + 2, 60.00,
       DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), FALSE;

-- order 3 receives a payment of 0.00
INSERT INTO IDENTIFIER($SRC_PAYMENTS)
    ("payment_id", "order_id", "payment_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 5, $SC_KEY + 3, 0.00,
       DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PAYMENTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDERS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_SUMMARY) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- initial: order 1 PAID, order 2 PARTIALLY_PAID, order 3 UNPAID, order 4 PAID
-- after the extra payments: order 2 PAID, order 3 still UNPAID
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC31', 2, 'status follows the payments',
       COALESCE(COUNT(*) = 4
           AND MAX(IFF(ORDER_ID = $SC_KEY + 2, PAYMENT_STATUS, NULL)) = 'PAID'
           AND MAX(IFF(ORDER_ID = $SC_KEY + 2, TOTAL_PAID, NULL)) = 100.00
           AND MAX(IFF(ORDER_ID = $SC_KEY + 2, BALANCE_DUE, NULL)) = 0.00
           AND MAX(IFF(ORDER_ID = $SC_KEY + 3, PAYMENT_STATUS, NULL)) = 'UNPAID'
           AND MAX(IFF(ORDER_ID = $SC_KEY + 3, TOTAL_PAID, NULL)) = 0.00
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1, PAYMENT_STATUS, NULL)) = 'PAID'
           AND MAX(IFF(ORDER_ID = $SC_KEY + 4, PAYMENT_STATUS, NULL)) = 'PAID', FALSE),
       'order 2 with a second payment of 60.00 reaches 100.00 = PAID (boundary: paid >= amount), order 3 with a 0.00 payment stays UNPAID (paid > 0 is false), orders 1 and 4 unchanged',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'statuses=' || COALESCE((LISTAGG(PAYMENT_STATUS, ',') WITHIN GROUP (ORDER BY ORDER_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_ORDER_SUMMARY)
WHERE ORDER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC31', 'DT_ORDER_SUMMARY',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC31';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC31';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_ORDERS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_ORDER_ITEMS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_PAYMENTS) WHERE "payment_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PAYMENTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDERS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_SUMMARY) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC31';

-- >>> DISPLAY-BEGIN (stripped in RUN_ALL.sql: it prints one summary at the end)
-- result of TC31 (captured in section 8 before the cleanup)
SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC31';
-- <<< DISPLAY-END
