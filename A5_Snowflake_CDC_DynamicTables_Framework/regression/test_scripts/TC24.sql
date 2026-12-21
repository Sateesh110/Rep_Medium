-- Regression script TC24 - see sections 1-9 below. NON-PRODUCTION ONLY. Static SQL, not executed by the author.
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC24
--    Name ............. Multiple child changes
--    Category ......... Complex relationships
--    Catalog result ... Correct target state
--    Applies when ..... AGGREGATE
--    Bound target ..... DT_ORDER_ITEM_DETAILS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    Several child changes (update, delete, insert) arrive together: the aggregate covers exactly the live children.

-- ======================================================================================================================
-- 3. REQUIRED ENVIRONMENT AND TARGET OBJECTS
-- ======================================================================================================================
--    NON-PRODUCTION ONLY: this script INSERTs, UPDATEs and DELETEs rows of the raw source tables (fixture rows only: keys SC_KEY+1 .. SC_KEY+999).
--    Nothing is created except two session-scoped TEMPORARY harness tables (RGR_CHECK, RGR_RESULT) in the current schema. No schema is created, no table is cloned.
--    Raw source tables in <SRC_DB>.<SRC_SCHEMA> (only the columns listed here are written, plus the audit columns
--    _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED):
--        ORDER_ITEMS            (order_id, line_id, product_id, quantity, unit_price)
--        ORDER_ITEM_DISCOUNTS   (discount_id, order_id, line_id, discount_amount)
--    Dynamic Tables in <TGT_DB>.<TGT_SCHEMA>, deployed from the shipped definition, initialised and not suspended:
--        DT_ORDER_ITEMS, DT_ORDER_ITEM_DETAILS, DT_ORDER_ITEM_DISCOUNTS
--    Role: INSERT / UPDATE / DELETE on the source tables, SELECT and OPERATE (ALTER ... REFRESH) on the Dynamic Tables, a current database + schema (USE SCHEMA) that
--    allows CREATE TEMPORARY TABLE.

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
SET SRC_ORDER_ITEMS = $SRC_FQN || '.ORDER_ITEMS';
SET SRC_ORDER_ITEM_DISCOUNTS = $SRC_FQN || '.ORDER_ITEM_DISCOUNTS';
SET TGT_DT_ORDER_ITEMS = $TGT_FQN || '.DT_ORDER_ITEMS';
SET TGT_DT_ORDER_ITEM_DETAILS = $TGT_FQN || '.DT_ORDER_ITEM_DETAILS';
SET TGT_DT_ORDER_ITEM_DISCOUNTS = $TGT_FQN || '.DT_ORDER_ITEM_DISCOUNTS';

-- Session-scoped harness tables (TEMPORARY: they vanish with the session and are created in the current schema).
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_CHECK (
    SCENARIO_ID VARCHAR, CHECK_NO NUMBER, CHECK_NAME VARCHAR, PASSED BOOLEAN, EXPECTED VARCHAR, ACTUAL VARCHAR);
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_RESULT (
    SCENARIO_ID VARCHAR, TARGET_TABLE VARCHAR, RESULT VARCHAR, EXPECTED VARCHAR, ACTUAL VARCHAR, RUN_AT TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP());
-- <<< COMMON-END

-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 24000;   -- fixture keys of TC24 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_ORDER_ITEMS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS) WHERE "discount_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC24';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC24';

-- 4c. baseline fixture rows
-- parent item line 1
INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 1, $SC_KEY + 501, 1, 50.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- parent item line 2 (never gets a discount)
INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 2, $SC_KEY + 501, 1, 20.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- three discounts (children) of line 1
INSERT INTO IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS)
    ("discount_id", "order_id", "line_id", "discount_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, $SC_KEY + 1, 1, 5.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS)
    ("discount_id", "order_id", "line_id", "discount_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, $SC_KEY + 1, 1, 7.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS)
    ("discount_id", "order_id", "line_id", "discount_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 3, $SC_KEY + 1, 1, 3.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEM_DISCOUNTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEM_DETAILS) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC24', 1, 'initial aggregate',
       COALESCE(COUNT(*) = 2
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1 AND LINE_ID = 1, TOTAL_DISCOUNT, NULL)) = 15.00
           AND (COUNT_IF(ORDER_ID = $SC_KEY + 1 AND LINE_ID = 2) = 1 AND COUNT_IF((ORDER_ID = $SC_KEY + 1 AND LINE_ID = 2) AND TOTAL_DISCOUNT IS NOT NULL) = 0), FALSE),
       'line 1: TOTAL_DISCOUNT = 5 + 7 + 3 = 15.00, line 2 (no discount): NULL',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'line1_total=' || COALESCE((MAX(IFF(LINE_ID = 1, TOTAL_DISCOUNT, NULL)))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_ORDER_ITEM_DETAILS)
WHERE ORDER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: update + delete + insert of children, then refresh
-- ======================================================================================================================
-- several child changes before ONE refresh: update discount 1 (5.00 -> 6.00)
UPDATE IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS)
   SET "discount_amount" = 6.00,
       _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ)
 WHERE "discount_id" = $SC_KEY + 1;

-- delete discount 2 (7.00)
UPDATE IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS)
   SET _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = TRUE
 WHERE "discount_id" = $SC_KEY + 2;

-- insert discount 4 (20.00)
INSERT INTO IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS)
    ("discount_id", "order_id", "line_id", "discount_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 4, $SC_KEY + 1, 1, 20.00,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEM_DISCOUNTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEM_DETAILS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- baseline TOTAL_DISCOUNT 15.00
-- after the changes 6.00 + 3.00 + 20.00 = 29.00, line 2 NULL
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC24', 2, 'totals after update, delete and insert of children',
       COALESCE(COUNT(*) = 2
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1 AND LINE_ID = 1, TOTAL_DISCOUNT, NULL)) = 29.00
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1 AND LINE_ID = 1, QUANTITY, NULL)) = 1
           AND (COUNT_IF(ORDER_ID = $SC_KEY + 1 AND LINE_ID = 2) = 1 AND COUNT_IF((ORDER_ID = $SC_KEY + 1 AND LINE_ID = 2) AND TOTAL_DISCOUNT IS NOT NULL) = 0), FALSE),
       'line 1: TOTAL_DISCOUNT = 6 (updated) + 3 + 20 (inserted) = 29.00 (the deleted 7.00 child is excluded), the parent rows stay active, line 2 still NULL',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'line1_total=' || COALESCE((MAX(IFF(LINE_ID = 1, TOTAL_DISCOUNT, NULL)))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_ORDER_ITEM_DETAILS)
WHERE ORDER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC24', 'DT_ORDER_ITEM_DETAILS',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC24';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC24';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_ORDER_ITEMS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS) WHERE "discount_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEM_DISCOUNTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEM_DETAILS) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC24';

-- >>> DISPLAY-BEGIN (stripped in RUN_ALL.sql: it prints one summary at the end)
-- result of TC24 (captured in section 8 before the cleanup)
SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC24';
-- <<< DISPLAY-END
