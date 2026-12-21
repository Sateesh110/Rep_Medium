-- Regression script TC32 - see sections 1-9 below. NON-PRODUCTION ONLY. Static SQL, not executed by the author.
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC32
--    Name ............. Parent restore after child DELETE
--    Category ......... Relationships
--    Catalog result ... Child remains deleted
--    Applies when ..... LOOKUP
--    Bound target ..... DT_CUSTOMERS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    Restoring a parent does not revive a child that was deleted independently.

-- ======================================================================================================================
-- 3. REQUIRED ENVIRONMENT AND TARGET OBJECTS
-- ======================================================================================================================
--    NON-PRODUCTION ONLY: this script INSERTs, UPDATEs and DELETEs rows of the raw source tables (fixture rows only: keys SC_KEY+1 .. SC_KEY+999).
--    Nothing is created except two session-scoped TEMPORARY harness tables (RGR_CHECK, RGR_RESULT) in the current schema. No schema is created, no table is cloned.
--    Raw source tables in <SRC_DB>.<SRC_SCHEMA> (only the columns listed here are written, plus the audit columns
--    _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED):
--        COUNTRIES              (country_id, country_name, country_code)
--        CUSTOMERS              (customer_id, customer_name, country_id, customer_code)
--    Dynamic Tables in <TGT_DB>.<TGT_SCHEMA>, deployed from the shipped definition, initialised and not suspended:
--        DT_COUNTRIES, DT_CUSTOMERS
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
SET SRC_CUSTOMERS = $SRC_FQN || '.CUSTOMERS';
SET TGT_DT_COUNTRIES = $TGT_FQN || '.DT_COUNTRIES';
SET TGT_DT_CUSTOMERS = $TGT_FQN || '.DT_CUSTOMERS';

-- Session-scoped harness tables (TEMPORARY: they vanish with the session and are created in the current schema).
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_CHECK (
    SCENARIO_ID VARCHAR, CHECK_NO NUMBER, CHECK_NAME VARCHAR, PASSED BOOLEAN, EXPECTED VARCHAR, ACTUAL VARCHAR);
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_RESULT (
    SCENARIO_ID VARCHAR, TARGET_TABLE VARCHAR, RESULT VARCHAR, EXPECTED VARCHAR, ACTUAL VARCHAR, RUN_AT TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP());
-- <<< COMMON-END

-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 32000;   -- fixture keys of TC32 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC32';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC32';

-- 4c. baseline fixture rows
-- parent
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 51, 'Alpha', 'aa',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- child
INSERT INTO IDENTIFIER($SRC_CUSTOMERS)
    ("customer_id", "customer_name", "country_id", "customer_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'cust one', $SC_KEY + 51, 'c-1',
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: delete child and parent
-- ======================================================================================================================
-- delete the CHILD, then delete the PARENT
UPDATE IDENTIFIER($SRC_CUSTOMERS)
   SET _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = TRUE
 WHERE "customer_id" = $SC_KEY + 1;

UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 40, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = TRUE
 WHERE "country_id" = $SC_KEY + 51;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC32', 1, 'child deleted, parent deleted',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 1, FALSE),
       'child row deleted',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: restore the parent
-- ======================================================================================================================
-- restore the parent only
UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET "country_name" = 'Gamma',
       "country_code" = 'gg',
       _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 50, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = FALSE
 WHERE "country_id" = $SC_KEY + 51;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- the child stays deleted, the parent is active again
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC32', 2, 'restoring the parent does not revive the deleted child',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 1
           AND MAX(SNF_CDC_STATUS) = 'DELETE', FALSE),
       'child row still deleted (SNF_DELETED_FLAG = TRUE, DELETE)',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC32', 3, 'the parent really was restored',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(COUNTRY_NAME) = 'Gamma', FALSE),
       'DT_COUNTRIES row active with Gamma (proves the restore was processed)',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 3 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC32', 'DT_CUSTOMERS',
       IFF(COUNT(*) = 3 AND COUNT_IF(PASSED) = 3, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC32';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC32';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC32';

-- >>> DISPLAY-BEGIN (stripped in RUN_ALL.sql: it prints one summary at the end)
-- result of TC32 (captured in section 8 before the cleanup)
SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC32';
-- <<< DISPLAY-END
