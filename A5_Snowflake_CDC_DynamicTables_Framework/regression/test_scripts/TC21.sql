-- Regression script TC21 - see sections 1-9 below. NON-PRODUCTION ONLY. Static SQL, not executed by the author.
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC21
--    Name ............. Missing derived-key component
--    Category ......... Key integrity
--    Catalog result ... SQL NULL
--    Applies when ..... DERIVED_KEY
--    Bound target ..... DT_ORDER_ITEMS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    The derived key SNF_KEY = ORDER_ID || '-' || LINE_ID is SQL NULL when a component is missing (NULL), never a partial string.

-- ======================================================================================================================
-- 3. REQUIRED ENVIRONMENT AND TARGET OBJECTS
-- ======================================================================================================================
--    NON-PRODUCTION ONLY: this script INSERTs, UPDATEs and DELETEs rows of the raw source tables (fixture rows only: keys SC_KEY+1 .. SC_KEY+999).
--    Nothing is created except two session-scoped TEMPORARY harness tables (RGR_CHECK, RGR_RESULT) in the current schema. No schema is created, no table is cloned.
--    Raw source tables in <SRC_DB>.<SRC_SCHEMA> (only the columns listed here are written, plus the audit columns
--    _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED):
--        ORDER_ITEMS            (order_id, line_id, product_id, quantity, unit_price)
--    Dynamic Tables in <TGT_DB>.<TGT_SCHEMA>, deployed from the shipped definition, initialised and not suspended:
--        DT_ORDER_ITEMS
--    Role: INSERT / UPDATE / DELETE on the source tables, SELECT and OPERATE (ALTER ... REFRESH) on the Dynamic Tables, a current database + schema (USE SCHEMA) that
--    allows CREATE TEMPORARY TABLE.
--    Assumption: the raw table ORDER_ITEMS allows NULL in line_id. If it enforces NOT NULL the INSERT fails and the script stops with an error (it is not reported as PASS).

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
SET TGT_DT_ORDER_ITEMS = $TGT_FQN || '.DT_ORDER_ITEMS';

-- Session-scoped harness tables (TEMPORARY: they vanish with the session and are created in the current schema).
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_CHECK (
    SCENARIO_ID VARCHAR, CHECK_NO NUMBER, CHECK_NAME VARCHAR, PASSED BOOLEAN, EXPECTED VARCHAR, ACTUAL VARCHAR);
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_RESULT (
    SCENARIO_ID VARCHAR, TARGET_TABLE VARCHAR, RESULT VARCHAR, EXPECTED VARCHAR, ACTUAL VARCHAR, RUN_AT TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP());
-- <<< COMMON-END

-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 21000;   -- fixture keys of TC21 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_ORDER_ITEMS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC21';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC21';

-- 4c. baseline fixture rows
-- (none: the rows used by this scenario are the CDC operations of section 5)

-- ======================================================================================================================
-- 5. CDC OPERATIONS: insert a row with a missing key component and a complete row
-- ======================================================================================================================
-- the key component LINE_ID is missing (NULL)
INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, NULL, $SC_KEY + 501, 1, 5.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- a complete key for comparison
INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 1, $SC_KEY + 501, 1, 5.00,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- the NULL-component row exists once with SNF_KEY NULL
-- the complete row has SNF_KEY = <order>-1
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC21', 1, 'missing key component gives a NULL derived key',
       COALESCE(COUNT(*) = 2
           AND COUNT_IF(ORDER_ID = $SC_KEY + 1 AND LINE_ID IS NULL AND SNF_KEY IS NULL) = 1
           AND COUNT_IF(ORDER_ID = $SC_KEY + 2 AND LINE_ID = 1 AND SNF_KEY = TO_VARCHAR($SC_KEY + 2) || '-1') = 1, FALSE),
       'row with LINE_ID NULL has SNF_KEY = NULL (SQL NULL, not a string like 123-), the complete row has SNF_KEY = <order>-1',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'null_keys=' || COALESCE((COUNT_IF(SNF_KEY IS NULL))::VARCHAR, 'NULL') || ' | ' ||
              'keys=' || COALESCE((LISTAGG(SNF_KEY, ',') WITHIN GROUP (ORDER BY ORDER_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_ORDER_ITEMS)
WHERE ORDER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 1 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC21', 'DT_ORDER_ITEMS',
       IFF(COUNT(*) = 1 AND COUNT_IF(PASSED) = 1, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC21';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC21';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_ORDER_ITEMS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC21';

-- >>> DISPLAY-BEGIN (stripped in RUN_ALL.sql: it prints one summary at the end)
-- result of TC21 (captured in section 8 before the cleanup)
SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC21';
-- <<< DISPLAY-END
