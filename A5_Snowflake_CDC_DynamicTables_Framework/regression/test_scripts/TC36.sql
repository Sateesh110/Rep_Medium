-- Regression script TC36 - see sections 1-9 below. NON-PRODUCTION ONLY. Static SQL, not executed by the author.
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC36
--    Name ............. CTE result unique per target key
--    Category ......... Transformations
--    Catalog result ... One result per target key, a duplicate is a configuration error
--    Applies when ..... CTE
--    Bound target ..... DT_PRODUCT_PRICE_HISTORY

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    The CTE result is unique per target key: one result row per key. A CTE returning two rows for a key would duplicate the target row (configuration error) and is reported here as FAIL.

-- ======================================================================================================================
-- 3. REQUIRED ENVIRONMENT AND TARGET OBJECTS
-- ======================================================================================================================
--    NON-PRODUCTION ONLY: this script INSERTs, UPDATEs and DELETEs rows of the raw source tables (fixture rows only: keys SC_KEY+1 .. SC_KEY+999).
--    Nothing is created except two session-scoped TEMPORARY harness tables (RGR_CHECK, RGR_RESULT) in the current schema. No schema is created, no table is cloned.
--    Raw source tables in <SRC_DB>.<SRC_SCHEMA> (only the columns listed here are written, plus the audit columns
--    _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED):
--        PRODUCT_PRICES         (product_id, effective_date, price)
--    Dynamic Tables in <TGT_DB>.<TGT_SCHEMA>, deployed from the shipped definition, initialised and not suspended:
--        DT_PRODUCT_PRICE_HISTORY
--    Role: INSERT / UPDATE / DELETE on the source tables, SELECT and OPERATE (ALTER ... REFRESH) on the Dynamic Tables, a current database + schema (USE SCHEMA) that
--    allows CREATE TEMPORARY TABLE.
--    Business rule source: custom_ctes/price_end_date.sql. PRICE_END_DATE = the day before the NEXT EFFECTIVE_DATE of the same product, PRICE_DURATION_DAYS = days to the next
--    EFFECTIVE_DATE, PRICE_STATUS = CURRENT for the latest price of a product and HISTORICAL otherwise. Deleted price rows are not part of the CTE state (their CTE columns are NULL).
--    The expected values below come from THAT definition. If the CTE file changes, review every assertion of this script.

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
SET SRC_PRODUCT_PRICES = $SRC_FQN || '.PRODUCT_PRICES';
SET TGT_DT_PRODUCT_PRICE_HISTORY = $TGT_FQN || '.DT_PRODUCT_PRICE_HISTORY';

-- Session-scoped harness tables (TEMPORARY: they vanish with the session and are created in the current schema).
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_CHECK (
    SCENARIO_ID VARCHAR, CHECK_NO NUMBER, CHECK_NAME VARCHAR, PASSED BOOLEAN, EXPECTED VARCHAR, ACTUAL VARCHAR);
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_RESULT (
    SCENARIO_ID VARCHAR, TARGET_TABLE VARCHAR, RESULT VARCHAR, EXPECTED VARCHAR, ACTUAL VARCHAR, RUN_AT TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP());
-- <<< COMMON-END

-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 36000;   -- fixture keys of TC36 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_PRODUCT_PRICES) WHERE "product_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC36';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC36';

-- 4c. baseline fixture rows
-- (none: the rows used by this scenario are the CDC operations of section 5)

-- ======================================================================================================================
-- 5. CDC OPERATIONS: insert prices of two products and refresh
-- ======================================================================================================================
-- product 1: two prices
INSERT INTO IDENTIFIER($SRC_PRODUCT_PRICES)
    ("product_id", "effective_date", "price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, DATE '2021-01-01', 10.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_PRODUCT_PRICES)
    ("product_id", "effective_date", "price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, DATE '2021-06-01', 12.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- product 2: one price
INSERT INTO IDENTIFIER($SRC_PRODUCT_PRICES)
    ("product_id", "effective_date", "price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, DATE '2021-03-15', 5.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- 3 target rows, 3 distinct keys, duplicates would show as COUNT(*) > COUNT(DISTINCT SNF_KEY) and FAIL
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC36', 1, 'exactly one result row per target key',
       COALESCE(COUNT(*) = 3
           AND COUNT(DISTINCT SNF_KEY) = 3
           AND COUNT(SNF_KEY) = 3
           AND COUNT_IF(SNF_DELETED_FLAG) = 0, FALSE),
       '3 fixture prices give exactly 3 target rows with 3 distinct SNF_KEY values (a CTE that returned 2 rows for a key would make the join return 4 rows: COUNT(*) = 4 <> 3 -> FAIL)',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'distinct_keys=' || COALESCE((COUNT(DISTINCT SNF_KEY))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY)
WHERE PRODUCT_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC36', 2, 'no duplicate key anywhere in the target',
       COALESCE((SELECT COUNT(SNF_KEY) - COUNT(DISTINCT SNF_KEY) FROM IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY)) = 0, FALSE),
       'no duplicated SNF_KEY in the whole table',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY)
WHERE PRODUCT_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC36', 3, 'CTE values are correct for the keys',
       COALESCE(MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_END_DATE, NULL)) = DATEADD(DAY, -1, DATE '2021-06-01')
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_DURATION_DAYS, NULL)) = DATEDIFF(DAY, DATE '2021-01-01', DATE '2021-06-01')
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_STATUS, NULL)) = 'HISTORICAL'
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') AND PRICE_END_DATE IS NOT NULL) = 0)
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') AND PRICE_DURATION_DAYS IS NOT NULL) = 0)
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01', PRICE_STATUS, NULL)) = 'CURRENT'
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 2 AND EFFECTIVE_DATE = DATE '2021-03-15') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 2 AND EFFECTIVE_DATE = DATE '2021-03-15') AND PRICE_END_DATE IS NOT NULL) = 0)
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 2 AND EFFECTIVE_DATE = DATE '2021-03-15') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 2 AND EFFECTIVE_DATE = DATE '2021-03-15') AND PRICE_DURATION_DAYS IS NOT NULL) = 0)
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 2 AND EFFECTIVE_DATE = DATE '2021-03-15', PRICE_STATUS, NULL)) = 'CURRENT', FALSE),
       'product 1: 2021-01-01 HISTORICAL (END 2021-05-31), 2021-06-01 CURRENT - product 2 (single price): CURRENT',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'end_dates=' || COALESCE((LISTAGG(COALESCE(TO_VARCHAR(PRICE_END_DATE), '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL') || ' | ' ||
              'durations=' || COALESCE((LISTAGG(COALESCE(TO_VARCHAR(PRICE_DURATION_DAYS), '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL') || ' | ' ||
              'statuses=' || COALESCE((LISTAGG(COALESCE(PRICE_STATUS, '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY)
WHERE PRODUCT_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 3 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC36', 'DT_PRODUCT_PRICE_HISTORY',
       IFF(COUNT(*) = 3 AND COUNT_IF(PASSED) = 3, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC36';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC36';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_PRODUCT_PRICES) WHERE "product_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC36';

-- >>> DISPLAY-BEGIN (stripped in RUN_ALL.sql: it prints one summary at the end)
-- result of TC36 (captured in section 8 before the cleanup)
SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC36';
-- <<< DISPLAY-END
