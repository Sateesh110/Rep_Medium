-- Regression script TC28 - see sections 1-9 below. NON-PRODUCTION ONLY. Static SQL, not executed by the author.
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC28
--    Name ............. Product price deletion
--    Category ......... Transformations
--    Catalog result ... Affected price end dates recalculated
--    Applies when ..... CTE
--    Bound target ..... DT_PRODUCT_PRICE_HISTORY

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    Deleting a product price recalculates the end dates of the affected remaining prices (CTE partition deletion).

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
SET SC_KEY = $KEY_BASE + 28000;   -- fixture keys of TC28 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_PRODUCT_PRICES) WHERE "product_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC28';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC28';

-- 4c. baseline fixture rows
INSERT INTO IDENTIFIER($SRC_PRODUCT_PRICES)
    ("product_id", "effective_date", "price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, DATE '2021-01-01', 10.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_PRODUCT_PRICES)
    ("product_id", "effective_date", "price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, DATE '2021-06-01', 12.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_PRODUCT_PRICES)
    ("product_id", "effective_date", "price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, DATE '2021-09-01', 15.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 3: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 3 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC28', 1, 'three prices',
       COALESCE(COUNT(*) = 3
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_END_DATE, NULL)) = DATEADD(DAY, -1, DATE '2021-06-01')
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_DURATION_DAYS, NULL)) = DATEDIFF(DAY, DATE '2021-01-01', DATE '2021-06-01')
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_STATUS, NULL)) = 'HISTORICAL'
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01', PRICE_END_DATE, NULL)) = DATEADD(DAY, -1, DATE '2021-09-01')
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01', PRICE_DURATION_DAYS, NULL)) = DATEDIFF(DAY, DATE '2021-06-01', DATE '2021-09-01')
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01', PRICE_STATUS, NULL)) = 'HISTORICAL'
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01') AND PRICE_END_DATE IS NOT NULL) = 0)
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01') AND PRICE_DURATION_DAYS IS NOT NULL) = 0)
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01', PRICE_STATUS, NULL)) = 'CURRENT', FALSE),
       '2021-01-01: END 2021-05-31, 2021-06-01: END 2021-08-31, 2021-09-01: CURRENT',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'end_dates=' || COALESCE((LISTAGG(COALESCE(TO_VARCHAR(PRICE_END_DATE), '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL') || ' | ' ||
              'durations=' || COALESCE((LISTAGG(COALESCE(TO_VARCHAR(PRICE_DURATION_DAYS), '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL') || ' | ' ||
              'statuses=' || COALESCE((LISTAGG(COALESCE(PRICE_STATUS, '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY)
WHERE PRODUCT_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 3: delete the middle price
-- ======================================================================================================================
-- delete (flag) the MIDDLE price
UPDATE IDENTIFIER($SRC_PRODUCT_PRICES)
   SET _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = TRUE
 WHERE "product_id" = $SC_KEY + 1 AND "effective_date" = DATE '2021-06-01';

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 3 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC28', 2, 'middle price deleted: previous price now ends before the last price',
       COALESCE(COUNT(*) = 3
           AND COUNT_IF(SNF_DELETED_FLAG) = 1
           AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') AND SNF_DELETED_FLAG AND SNF_CDC_STATUS = 'DELETE') = 1
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') AND PRICE_END_DATE IS NOT NULL) = 0)
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') AND PRICE_STATUS IS NOT NULL) = 0)
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_END_DATE, NULL)) = DATEADD(DAY, -1, DATE '2021-09-01')
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_DURATION_DAYS, NULL)) = DATEDIFF(DAY, DATE '2021-01-01', DATE '2021-09-01')
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_STATUS, NULL)) = 'HISTORICAL'
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01') AND PRICE_END_DATE IS NOT NULL) = 0)
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01') AND PRICE_DURATION_DAYS IS NOT NULL) = 0)
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01', PRICE_STATUS, NULL)) = 'CURRENT', FALSE),
       '2021-01-01 recalculated: END 2021-08-31, 243 days, HISTORICAL - 2021-06-01 deleted (DELETE) with NULL CTE columns - 2021-09-01 still CURRENT',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'end_dates=' || COALESCE((LISTAGG(COALESCE(TO_VARCHAR(PRICE_END_DATE), '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL') || ' | ' ||
              'durations=' || COALESCE((LISTAGG(COALESCE(TO_VARCHAR(PRICE_DURATION_DAYS), '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL') || ' | ' ||
              'statuses=' || COALESCE((LISTAGG(COALESCE(PRICE_STATUS, '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY)
WHERE PRODUCT_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 3 of 3: delete the latest price
-- ======================================================================================================================
-- delete (flag) the LATEST price
UPDATE IDENTIFIER($SRC_PRODUCT_PRICES)
   SET _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = TRUE
 WHERE "product_id" = $SC_KEY + 1 AND "effective_date" = DATE '2021-09-01';

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 3 of 3 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- after deleting 2021-06-01: 2021-01-01 ends 2021-08-31 (243 days)
-- after also deleting 2021-09-01: 2021-01-01 is CURRENT (no end date)
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC28', 3, 'latest price deleted: the remaining price becomes current',
       COALESCE(COUNT(*) = 3
           AND COUNT_IF(SNF_DELETED_FLAG) = 2
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01') AND PRICE_END_DATE IS NOT NULL) = 0)
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01') AND PRICE_DURATION_DAYS IS NOT NULL) = 0)
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_STATUS, NULL)) = 'CURRENT'
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01') AND PRICE_STATUS IS NOT NULL) = 0)
           AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01') AND SNF_DELETED_FLAG) = 1
           AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') AND SNF_DELETED_FLAG) = 1, FALSE),
       '2021-01-01: CURRENT, END NULL, DURATION NULL - 2021-06-01 and 2021-09-01 both deleted',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'end_dates=' || COALESCE((LISTAGG(COALESCE(TO_VARCHAR(PRICE_END_DATE), '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL') || ' | ' ||
              'durations=' || COALESCE((LISTAGG(COALESCE(TO_VARCHAR(PRICE_DURATION_DAYS), '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL') || ' | ' ||
              'statuses=' || COALESCE((LISTAGG(COALESCE(PRICE_STATUS, '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY)
WHERE PRODUCT_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 3 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC28', 'DT_PRODUCT_PRICE_HISTORY',
       IFF(COUNT(*) = 3 AND COUNT_IF(PASSED) = 3, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC28';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC28';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_PRODUCT_PRICES) WHERE "product_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC28';

-- >>> DISPLAY-BEGIN (stripped in RUN_ALL.sql: it prints one summary at the end)
-- result of TC28 (captured in section 8 before the cleanup)
SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC28';
-- <<< DISPLAY-END
