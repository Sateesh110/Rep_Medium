-- Regression script TC22 - see sections 1-9 below. NON-PRODUCTION ONLY. Static SQL, not executed by the author.
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC22
--    Name ............. Multi-level lookup change
--    Category ......... Complex relationships
--    Catalog result ... Affected descendants refreshed
--    Applies when ..... CHAIN
--    Bound target ..... DT_CHAIN_CUSTOMER_REPORT

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A change in the first level of a multi-level chain (country -> customer -> profile -> report) reaches every descendant.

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
--        DT_CHAIN_COUNTRIES, DT_CHAIN_CUSTOMERS, DT_CHAIN_CUSTOMER_PROFILE, DT_CHAIN_CUSTOMER_REPORT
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
SET TGT_DT_CHAIN_COUNTRIES = $TGT_FQN || '.DT_CHAIN_COUNTRIES';
SET TGT_DT_CHAIN_CUSTOMERS = $TGT_FQN || '.DT_CHAIN_CUSTOMERS';
SET TGT_DT_CHAIN_CUSTOMER_PROFILE = $TGT_FQN || '.DT_CHAIN_CUSTOMER_PROFILE';
SET TGT_DT_CHAIN_CUSTOMER_REPORT = $TGT_FQN || '.DT_CHAIN_CUSTOMER_REPORT';

-- Session-scoped harness tables (TEMPORARY: they vanish with the session and are created in the current schema).
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_CHECK (
    SCENARIO_ID VARCHAR, CHECK_NO NUMBER, CHECK_NAME VARCHAR, PASSED BOOLEAN, EXPECTED VARCHAR, ACTUAL VARCHAR);
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_RESULT (
    SCENARIO_ID VARCHAR, TARGET_TABLE VARCHAR, RESULT VARCHAR, EXPECTED VARCHAR, ACTUAL VARCHAR, RUN_AT TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP());
-- <<< COMMON-END

-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 22000;   -- fixture keys of TC22 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC22';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC22';

-- 4c. baseline fixture rows
-- level 1: the country
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 51, 'Alpha', 'aa',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- level 2: customer of that country (name is trimmed and upper-cased by the definition)
INSERT INTO IDENTIFIER($SRC_CUSTOMERS)
    ("customer_id", "customer_name", "country_id", "customer_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, '  cust one  ', $SC_KEY + 51, 'c-1',
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- customer whose country does not exist (label must show unknown)
INSERT INTO IDENTIFIER($SRC_CUSTOMERS)
    ("customer_id", "customer_name", "country_id", "customer_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 'cust two', $SC_KEY + 99, 'c-2',
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: refresh the whole chain, upstream first
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CHAIN_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CHAIN_CUSTOMERS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CHAIN_CUSTOMER_PROFILE) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CHAIN_CUSTOMER_REPORT) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC22', 1, 'initial chain result',
       COALESCE(COUNT(*) = 2
           AND MAX(IFF(CUSTOMER_ID = $SC_KEY + 1, COUNTRY_NAME, NULL)) = 'Alpha'
           AND MAX(IFF(CUSTOMER_ID = $SC_KEY + 1, REPORT_LABEL, NULL)) = 'CUST ONE (Alpha)'
           AND (COUNT_IF(CUSTOMER_ID = $SC_KEY + 2) = 1 AND COUNT_IF((CUSTOMER_ID = $SC_KEY + 2) AND COUNTRY_NAME IS NOT NULL) = 0)
           AND MAX(IFF(CUSTOMER_ID = $SC_KEY + 2, REPORT_LABEL, NULL)) = 'CUST TWO (unknown)', FALSE),
       'customer 1: Alpha / CUST ONE (Alpha), customer 2 (country missing): COUNTRY_NAME NULL, label CUST TWO (unknown)',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'labels=' || COALESCE((LISTAGG(REPORT_LABEL, ',') WITHIN GROUP (ORDER BY CUSTOMER_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CHAIN_CUSTOMER_REPORT)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: change the country and refresh the whole chain
-- ======================================================================================================================
-- change the country at the TOP of the chain
UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET "country_name" = 'Beta',
       "country_code" = 'bb',
       _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ)
 WHERE "country_id" = $SC_KEY + 51;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CHAIN_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CHAIN_CUSTOMERS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CHAIN_CUSTOMER_PROFILE) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CHAIN_CUSTOMER_REPORT) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- initial: Alpha reaches the report
-- after the change: Beta in profile and report, REPORT_LABEL rebuilt
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC22', 2, 'change at the top of the chain reaches the last level',
       COALESCE(COUNT(*) = 2
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(IFF(CUSTOMER_ID = $SC_KEY + 1, COUNTRY_NAME, NULL)) = 'Beta'
           AND MAX(IFF(CUSTOMER_ID = $SC_KEY + 1, REPORT_LABEL, NULL)) = 'CUST ONE (Beta)'
           AND MAX(IFF(CUSTOMER_ID = $SC_KEY + 2, REPORT_LABEL, NULL)) = 'CUST TWO (unknown)', FALSE),
       'report of customer 1 shows Beta / CUST ONE (Beta) (country -> customer -> profile -> report), customer 2 unaffected',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'labels=' || COALESCE((LISTAGG(REPORT_LABEL, ',') WITHIN GROUP (ORDER BY CUSTOMER_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CHAIN_CUSTOMER_REPORT)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC22', 3, 'intermediate level (profile) refreshed too',
       COALESCE(COUNT(*) = 2
           AND MAX(IFF(CUSTOMER_ID = $SC_KEY + 1, COUNTRY_NAME, NULL)) = 'Beta'
           AND MAX(IFF(CUSTOMER_ID = $SC_KEY + 1, COUNTRY_CODE, NULL)) = 'bb', FALSE),
       'profile of customer 1: COUNTRY_NAME = Beta, COUNTRY_CODE = bb (no UPPER in the chain definition)',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'names=' || COALESCE((LISTAGG(COUNTRY_NAME, ',') WITHIN GROUP (ORDER BY CUSTOMER_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CHAIN_CUSTOMER_PROFILE)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 3 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC22', 'DT_CHAIN_CUSTOMER_REPORT',
       IFF(COUNT(*) = 3 AND COUNT_IF(PASSED) = 3, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC22';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC22';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CHAIN_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CHAIN_CUSTOMERS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CHAIN_CUSTOMER_PROFILE) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CHAIN_CUSTOMER_REPORT) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC22';

-- >>> DISPLAY-BEGIN (stripped in RUN_ALL.sql: it prints one summary at the end)
-- result of TC22 (captured in section 8 before the cleanup)
SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC22';
-- <<< DISPLAY-END
