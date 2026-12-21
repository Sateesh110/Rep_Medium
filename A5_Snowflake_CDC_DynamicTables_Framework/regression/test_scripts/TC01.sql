-- Regression script TC01 - see sections 1-9 below. NON-PRODUCTION ONLY. Static SQL, not executed by the author.
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC01
--    Name ............. Initial load
--    Category ......... Basic CDC
--    Catalog result ... Source records loaded
--    Applies when ..... ALWAYS   (smoke scenario)
--    Bound target ..... DT_COUNTRIES

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    Three new source rows are loaded into the target as three active rows with transformed attributes and unique keys.

-- ======================================================================================================================
-- 3. REQUIRED ENVIRONMENT AND TARGET OBJECTS
-- ======================================================================================================================
--    NON-PRODUCTION ONLY: this script INSERTs, UPDATEs and DELETEs rows of the raw source tables (fixture rows only: keys SC_KEY+1 .. SC_KEY+999).
--    Nothing is created except two session-scoped TEMPORARY harness tables (RGR_CHECK, RGR_RESULT) in the current schema. No schema is created, no table is cloned.
--    Raw source tables in <SRC_DB>.<SRC_SCHEMA> (only the columns listed here are written, plus the audit columns
--    _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED):
--        COUNTRIES              (country_id, country_name, country_code)
--    Dynamic Tables in <TGT_DB>.<TGT_SCHEMA>, deployed from the shipped definition, initialised and not suspended:
--        DT_COUNTRIES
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
SET SRC_COUNTRIES = $SRC_FQN || '.COUNTRIES';
SET TGT_DT_COUNTRIES = $TGT_FQN || '.DT_COUNTRIES';

-- Session-scoped harness tables (TEMPORARY: they vanish with the session and are created in the current schema).
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_CHECK (
    SCENARIO_ID VARCHAR, CHECK_NO NUMBER, CHECK_NAME VARCHAR, PASSED BOOLEAN, EXPECTED VARCHAR, ACTUAL VARCHAR);
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_RESULT (
    SCENARIO_ID VARCHAR, TARGET_TABLE VARCHAR, RESULT VARCHAR, EXPECTED VARCHAR, ACTUAL VARCHAR, RUN_AT TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP());
-- <<< COMMON-END

-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 1000;   -- fixture keys of TC01 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC01';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC01';

-- 4c. baseline fixture rows
-- (none: the rows used by this scenario are the CDC operations of section 5)

-- ======================================================================================================================
-- 5. CDC OPERATIONS: load three new source rows
-- ======================================================================================================================
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa1',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 'Beta', 'bb2',
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- the name is padded with blanks: the definition TRIMs it, the code is UPPER-cased
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 3, '  padded  ', 'cc3',
       DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- 3 target rows (keys SC_KEY+1..+3), SNF_DELETED_FLAG = FALSE, SNF_CDC_STATUS = INSERT
-- COUNTRY_NAME: Alpha / Beta / padded (TRIM applied), COUNTRY_CODE: AA1 / BB2 / CC3 (UPPER applied)
-- the target key COUNTRY_ID is non-NULL and unique
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC01', 1, 'three source rows loaded',
       COALESCE(COUNT(*) = 3
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND COUNT_IF(SNF_CDC_STATUS = 'INSERT') = 3
           AND MAX(IFF(COUNTRY_ID = $SC_KEY + 1, COUNTRY_NAME, NULL)) = 'Alpha'
           AND MAX(IFF(COUNTRY_ID = $SC_KEY + 1, COUNTRY_CODE, NULL)) = 'AA1'
           AND MAX(IFF(COUNTRY_ID = $SC_KEY + 2, COUNTRY_NAME, NULL)) = 'Beta'
           AND MAX(IFF(COUNTRY_ID = $SC_KEY + 2, COUNTRY_CODE, NULL)) = 'BB2'
           AND MAX(IFF(COUNTRY_ID = $SC_KEY + 3, COUNTRY_NAME, NULL)) = 'padded'
           AND MAX(IFF(COUNTRY_ID = $SC_KEY + 3, COUNTRY_CODE, NULL)) = 'CC3', FALSE),
       '3 rows, none deleted, all INSERT, names Alpha/Beta/padded, codes AA1/BB2/CC3',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'insert_status=' || COALESCE((COUNT_IF(SNF_CDC_STATUS = 'INSERT'))::VARCHAR, 'NULL') || ' | ' ||
              'names=' || COALESCE((LISTAGG(COUNTRY_NAME, ',') WITHIN GROUP (ORDER BY COUNTRY_ID))::VARCHAR, 'NULL') || ' | ' ||
              'codes=' || COALESCE((LISTAGG(COUNTRY_CODE, ',') WITHIN GROUP (ORDER BY COUNTRY_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC01', 2, 'target key unique and not NULL',
       COALESCE(COUNT(COUNTRY_ID) = 3
           AND COUNT(DISTINCT COUNTRY_ID) = 3
           AND (SELECT COUNT(COUNTRY_ID) - COUNT(DISTINCT COUNTRY_ID) FROM IDENTIFIER($TGT_DT_COUNTRIES)) = 0, FALSE),
       '3 distinct non-NULL keys, no duplicate key anywhere in the table',
       'keys=' || COALESCE((COUNT(COUNTRY_ID))::VARCHAR, 'NULL') || ' | ' ||
              'distinct_keys=' || COALESCE((COUNT(DISTINCT COUNTRY_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC01', 'DT_COUNTRIES',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC01';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC01';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC01';

-- >>> DISPLAY-BEGIN (stripped in RUN_ALL.sql: it prints one summary at the end)
-- result of TC01 (captured in section 8 before the cleanup)
SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC01';
-- <<< DISPLAY-END
