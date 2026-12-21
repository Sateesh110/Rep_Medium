-- ======================================================================================================================
-- RUN_ALL.sql - complete CDC regression suite (35 scenarios) as ONE Snowsight / SnowSQL worksheet.
-- NON-PRODUCTION ONLY. The scenarios INSERT / UPDATE / DELETE fixture rows in the raw source tables and refresh Dynamic Tables.
-- 1. USE a database + schema where TEMPORARY tables may be created.   2. Edit the settings below (CONFIRM_NON_PROD last).   3. Run all.
-- The run halts on the first SQL error. Each scenario is the content of test_scripts/<ID>.sql (sections 1-9) with the variable block moved here.
-- The last statement prints RGR_RESULT: one row per scenario (PASS / FAIL / NOT_RUN / NOT_APPLICABLE) plus the supplementary TC35 row and a ZZ_SUMMARY row.
-- ======================================================================================================================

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
SET SRC_EMPLOYEES = $SRC_FQN || '.EMPLOYEES';
SET SRC_ORDERS = $SRC_FQN || '.ORDERS';
SET SRC_ORDER_ITEMS = $SRC_FQN || '.ORDER_ITEMS';
SET SRC_ORDER_ITEM_DISCOUNTS = $SRC_FQN || '.ORDER_ITEM_DISCOUNTS';
SET SRC_PAYMENTS = $SRC_FQN || '.PAYMENTS';
SET SRC_PRODUCTS = $SRC_FQN || '.PRODUCTS';
SET SRC_PRODUCT_PRICES = $SRC_FQN || '.PRODUCT_PRICES';
SET SRC_PRODUCT_TAGS = $SRC_FQN || '.PRODUCT_TAGS';
SET SRC_SHIPMENTS = $SRC_FQN || '.SHIPMENTS';
SET SRC_TAGS = $SRC_FQN || '.TAGS';
SET TGT_DT_CHAIN_COUNTRIES = $TGT_FQN || '.DT_CHAIN_COUNTRIES';
SET TGT_DT_CHAIN_CUSTOMERS = $TGT_FQN || '.DT_CHAIN_CUSTOMERS';
SET TGT_DT_CHAIN_CUSTOMER_PROFILE = $TGT_FQN || '.DT_CHAIN_CUSTOMER_PROFILE';
SET TGT_DT_CHAIN_CUSTOMER_REPORT = $TGT_FQN || '.DT_CHAIN_CUSTOMER_REPORT';
SET TGT_DT_COUNTRIES = $TGT_FQN || '.DT_COUNTRIES';
SET TGT_DT_CUSTOMERS = $TGT_FQN || '.DT_CUSTOMERS';
SET TGT_DT_CUSTOMER_TRANSACTIONS = $TGT_FQN || '.DT_CUSTOMER_TRANSACTIONS';
SET TGT_DT_EMPLOYEES = $TGT_FQN || '.DT_EMPLOYEES';
SET TGT_DT_EMPLOYEE_HIERARCHY = $TGT_FQN || '.DT_EMPLOYEE_HIERARCHY';
SET TGT_DT_ORDERS = $TGT_FQN || '.DT_ORDERS';
SET TGT_DT_ORDER_ITEMS = $TGT_FQN || '.DT_ORDER_ITEMS';
SET TGT_DT_ORDER_ITEM_DETAILS = $TGT_FQN || '.DT_ORDER_ITEM_DETAILS';
SET TGT_DT_ORDER_ITEM_DISCOUNTS = $TGT_FQN || '.DT_ORDER_ITEM_DISCOUNTS';
SET TGT_DT_ORDER_SUMMARY = $TGT_FQN || '.DT_ORDER_SUMMARY';
SET TGT_DT_PAYMENTS = $TGT_FQN || '.DT_PAYMENTS';
SET TGT_DT_PRODUCTS = $TGT_FQN || '.DT_PRODUCTS';
SET TGT_DT_PRODUCT_PRICE_HISTORY = $TGT_FQN || '.DT_PRODUCT_PRICE_HISTORY';
SET TGT_DT_PRODUCT_TAGS = $TGT_FQN || '.DT_PRODUCT_TAGS';
SET TGT_DT_REGIONS = $TGT_FQN || '.DT_REGIONS';
SET TGT_DT_SHIPMENTS = $TGT_FQN || '.DT_SHIPMENTS';
SET TGT_DT_STORES = $TGT_FQN || '.DT_STORES';
SET TGT_DT_TAGS = $TGT_FQN || '.DT_TAGS';

-- Session-scoped harness tables (TEMPORARY: they vanish with the session and are created in the current schema).
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_CHECK (
    SCENARIO_ID VARCHAR, CHECK_NO NUMBER, CHECK_NAME VARCHAR, PASSED BOOLEAN, EXPECTED VARCHAR, ACTUAL VARCHAR);
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_RESULT (
    SCENARIO_ID VARCHAR, TARGET_TABLE VARCHAR, RESULT VARCHAR, EXPECTED VARCHAR, ACTUAL VARCHAR, RUN_AT TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP());

-- start from clean harness tables
TRUNCATE TABLE RGR_CHECK;
TRUNCATE TABLE RGR_RESULT;

-- ######################################################################################################################
-- SCENARIO TC01
-- ######################################################################################################################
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

-- ######################################################################################################################
-- SCENARIO TC02
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC02
--    Name ............. Child INSERT
--    Category ......... Basic CDC
--    Catalog result ... New target row
--    Applies when ..... ALWAYS
--    Bound target ..... DT_COUNTRIES

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A source row inserted after the first load becomes a new target row, the existing row is not disturbed.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 2000;   -- fixture keys of TC02 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC02';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC02';

-- 4c. baseline fixture rows
-- baseline row (loaded and refreshed first)
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa1',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC02', 1, 'baseline row loaded',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(SNF_CDC_STATUS) = 'INSERT'
           AND MAX(COUNTRY_NAME) = 'Alpha', FALSE),
       '1 row, active, INSERT, Alpha',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: insert one new source row
-- ======================================================================================================================
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 'Beta', 'bb2',
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- after the baseline refresh: 1 row (Alpha)
-- after the new insert: 2 active rows, Alpha unchanged, Beta new with SNF_CDC_STATUS = INSERT
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC02', 2, 'new row appears next to the existing one',
       COALESCE(COUNT(*) = 2
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND COUNT_IF(SNF_CDC_STATUS = 'INSERT') = 2
           AND MAX(IFF(COUNTRY_ID = $SC_KEY + 1, COUNTRY_NAME, NULL)) = 'Alpha'
           AND MAX(IFF(COUNTRY_ID = $SC_KEY + 2, COUNTRY_NAME, NULL)) = 'Beta'
           AND MAX(IFF(COUNTRY_ID = $SC_KEY + 2, COUNTRY_CODE, NULL)) = 'BB2', FALSE),
       '2 active rows: the existing Alpha is unchanged, the new Beta (code BB2) is a new INSERT row',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'names=' || COALESCE((LISTAGG(COUNTRY_NAME, ',') WITHIN GROUP (ORDER BY COUNTRY_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC02', 'DT_COUNTRIES',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC02';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC02';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC02';

-- ######################################################################################################################
-- SCENARIO TC03
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC03
--    Name ............. Child UPDATE
--    Category ......... Basic CDC
--    Catalog result ... Latest attributes applied
--    Applies when ..... ALWAYS
--    Bound target ..... DT_COUNTRIES

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    An update of a source row changes the attributes of the existing target row, the newest event wins.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 3000;   -- fixture keys of TC03 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC03';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC03';

-- 4c. baseline fixture rows
-- baseline row
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa1',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC03', 1, 'baseline row loaded',
       COALESCE(COUNT(*) = 1
           AND MAX(COUNTRY_NAME) = 'Alpha'
           AND MAX(SNF_CDC_STATUS) = 'INSERT', FALSE),
       '1 row, Alpha, INSERT',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: update the source row
-- ======================================================================================================================
-- the source row is updated in place: newer event timestamp, new attribute values
UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET "country_name" = 'Alpha Updated',
       "country_code" = 'zz9',
       _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ)
 WHERE "country_id" = $SC_KEY + 1;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- baseline: Alpha / INSERT
-- after the update: one active row, COUNTRY_NAME = Alpha Updated, COUNTRY_CODE = ZZ9 (UPPER), SNF_CDC_STATUS = UPDATE
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC03', 2, 'latest attributes applied',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(COUNTRY_NAME) = 'Alpha Updated'
           AND MAX(COUNTRY_CODE) = 'ZZ9'
           AND MAX(SNF_CDC_STATUS) = 'UPDATE', FALSE),
       '1 active row, COUNTRY_NAME = Alpha Updated, COUNTRY_CODE = ZZ9, SNF_CDC_STATUS = UPDATE',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC03', 'DT_COUNTRIES',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC03';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC03';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC03';

-- ######################################################################################################################
-- SCENARIO TC04
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC04
--    Name ............. Hard delete at the source (flagged)
--    Category ......... Basic CDC
--    Catalog result ... Deleted row retained with the flag set
--    Applies when ..... ALWAYS
--    Bound target ..... DT_COUNTRIES

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A hard delete at the source (delivered by Openflow as a flagged delete event row) is retained in the target with the delete flag set, the row is not physically removed.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 4000;   -- fixture keys of TC04 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC04';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC04';

-- 4c. baseline fixture rows
-- baseline row
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa1',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC04', 1, 'baseline row active',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(SNF_CDC_STATUS) = 'INSERT', FALSE),
       '1 active row, INSERT',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: delete at the source
-- ======================================================================================================================
-- hard delete at the source = Openflow delivers a delete event: a NEWER event row of the same key with _SNOWFLAKE_DELETED = TRUE
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa1',
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), TRUE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- baseline: one active row
-- after the delete: the SAME key is still in the target (count 1) with SNF_DELETED_FLAG = TRUE and SNF_CDC_STATUS = DELETE
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC04', 2, 'deleted row retained with the flag set',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 1
           AND MAX(SNF_CDC_STATUS) = 'DELETE', FALSE),
       '1 row still present in the target, SNF_DELETED_FLAG = TRUE, SNF_CDC_STATUS = DELETE',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC04', 'DT_COUNTRIES',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC04';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC04';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC04';

-- ######################################################################################################################
-- SCENARIO TC05
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC05
--    Name ............. Logical delete at the source (flagged)
--    Category ......... Basic CDC
--    Catalog result ... Deleted flag set
--    Applies when ..... ALWAYS   (smoke scenario)
--    Bound target ..... DT_COUNTRIES

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A logical delete at the source (flag set on the existing row) sets the delete flag on the target row, the row is retained.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 5000;   -- fixture keys of TC05 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC05';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC05';

-- 4c. baseline fixture rows
-- baseline row
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa1',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC05', 1, 'baseline row active',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(SNF_CDC_STATUS) = 'INSERT', FALSE),
       '1 active row, INSERT',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: delete at the source
-- ======================================================================================================================
-- logical delete: the existing source row is flagged _SNOWFLAKE_DELETED = TRUE with a newer event timestamp
UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = TRUE
 WHERE "country_id" = $SC_KEY + 1;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- baseline: one active row
-- after the delete: the SAME key is still in the target (count 1) with SNF_DELETED_FLAG = TRUE and SNF_CDC_STATUS = DELETE
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC05', 2, 'deleted row retained with the flag set',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 1
           AND MAX(SNF_CDC_STATUS) = 'DELETE', FALSE),
       '1 row still present in the target, SNF_DELETED_FLAG = TRUE, SNF_CDC_STATUS = DELETE',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC05', 'DT_COUNTRIES',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC05';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC05';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC05';

-- ######################################################################################################################
-- SCENARIO TC06
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC06
--    Name ............. Child restore
--    Category ......... Basic CDC
--    Catalog result ... Active row
--    Applies when ..... ALWAYS
--    Bound target ..... DT_COUNTRIES

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A deleted source row that is restored (flag cleared by a newer event) becomes an active target row again.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 6000;   -- fixture keys of TC06 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC06';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC06';

-- 4c. baseline fixture rows
-- baseline row
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa1',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: delete the source row (flag = TRUE, newer event)
-- ======================================================================================================================
UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = TRUE
 WHERE "country_id" = $SC_KEY + 1;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC06', 1, 'row is deleted before the restore',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 1
           AND MAX(SNF_CDC_STATUS) = 'DELETE', FALSE),
       '1 row, deleted, DELETE',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: restore the source row (flag = FALSE, newer event)
-- ======================================================================================================================
UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = FALSE
 WHERE "country_id" = $SC_KEY + 1;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- after the delete: deleted row (DELETE)
-- after the restore: one ACTIVE row, SNF_CDC_STATUS = UPDATE
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC06', 2, 'restored row is active again',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(SNF_CDC_STATUS) = 'UPDATE'
           AND MAX(COUNTRY_NAME) = 'Alpha', FALSE),
       '1 row, SNF_DELETED_FLAG = FALSE, SNF_CDC_STATUS = UPDATE (event timestamp differs from the insert timestamp), Alpha',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC06', 'DT_COUNTRIES',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC06';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC06';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC06';

-- ######################################################################################################################
-- SCENARIO TC07
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC07
--    Name ............. Duplicate child
--    Category ......... Deduplication
--    Catalog result ... Latest record selected
--    Applies when ..... ALWAYS
--    Bound target ..... DT_COUNTRIES

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    Several source events of one key collapse to one target row that carries the newest event.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 7000;   -- fixture keys of TC07 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC07';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC07';

-- 4c. baseline fixture rows
-- (none: the rows used by this scenario are the CDC operations of section 5)

-- ======================================================================================================================
-- 5. CDC OPERATIONS: insert three duplicate events of one key
-- ======================================================================================================================
-- duplicate event 1 (event time 1)
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'First', 'ff',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- duplicate event 2 = the NEWEST event (event time 2)
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Second', 'ss',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- duplicate event 3 is inserted LAST physically but is the OLDEST event (event time 0): physical order must not matter
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Stale', 'st',
       DATEADD(MINUTE, 0, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 0, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- exactly one target row for the key
-- COUNTRY_NAME = Second and COUNTRY_CODE = SS (the newest event)
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC07', 1, 'latest of the duplicate events selected',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(COUNTRY_NAME) = 'Second'
           AND MAX(COUNTRY_CODE) = 'SS'
           AND MAX(SNF_CDC_STATUS) = 'UPDATE', FALSE),
       '1 row carrying the event with the newest event timestamp: Second / SS (not First, not Stale, regardless of physical insert order)',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 1 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC07', 'DT_COUNTRIES',
       IFF(COUNT(*) = 1 AND COUNT_IF(PASSED) = 1, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC07';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC07';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC07';

-- ######################################################################################################################
-- SCENARIO TC08
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC08
--    Name ............. Duplicate parent
--    Category ......... Deduplication
--    Catalog result ... One parent selected
--    Applies when ..... LOOKUP
--    Bound target ..... DT_CUSTOMERS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A parent (lookup) key delivered twice yields one parent row, the child is enriched from the latest parent event only.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 8000;   -- fixture keys of TC08 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC08';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC08';

-- 4c. baseline fixture rows
-- parent event 1 (older)
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 51, 'Old Name', 'oo',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- parent event 2 (newer) of the SAME key
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 51, 'New Name', 'nn',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- child referencing the duplicated parent
INSERT INTO IDENTIFIER($SRC_CUSTOMERS)
    ("customer_id", "customer_name", "country_id", "customer_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'cust one', $SC_KEY + 51, 'c-1',
       DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS: refresh lookup table and target
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- DT_COUNTRIES holds one row for the parent (New Name)
-- the child shows COUNTRY_NAME = New Name, COUNTRY_CODE = NN, one row, active
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC08', 1, 'one parent row selected in the lookup table',
       COALESCE(COUNT(*) = 1
           AND MAX(COUNTRY_NAME) = 'New Name', FALSE),
       '1 DT_COUNTRIES row for the duplicated parent, carrying New Name',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC08', 2, 'child enriched from the latest parent event',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(COUNTRY_NAME) = 'New Name'
           AND MAX(COUNTRY_CODE) = 'NN', FALSE),
       '1 active child row, COUNTRY_NAME = New Name, COUNTRY_CODE = NN (never Old Name / OO)',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC08', 'DT_CUSTOMERS',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC08';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC08';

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
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC08';

-- ######################################################################################################################
-- SCENARIO TC09
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC09
--    Name ............. Parent UPDATE
--    Category ......... Relationships
--    Catalog result ... Affected children refreshed
--    Applies when ..... LOOKUP
--    Bound target ..... DT_CUSTOMERS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    An update of a parent (lookup) row refreshes the enrichment of its children although the child rows themselves did not change.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 9000;   -- fixture keys of TC09 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC09';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC09';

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
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC09', 1, 'child enriched from the parent',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(COUNTRY_NAME) = 'Alpha'
           AND MAX(COUNTRY_CODE) = 'AA'
           AND MAX(CUSTOMER_NAME) = 'CUST ONE', FALSE),
       '1 row, COUNTRY_NAME = Alpha, COUNTRY_CODE = AA, CUSTOMER_NAME = CUST ONE (UPPER(TRIM))',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: update the parent only
-- ======================================================================================================================
-- update the PARENT (lookup) row only - the child row is not touched
UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET "country_name" = 'Beta',
       "country_code" = 'bb',
       _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ)
 WHERE "country_id" = $SC_KEY + 51;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- baseline: child enriched with Alpha / AA
-- after the parent update: Beta / BB on the child, SNF_CDC_STATUS = UPDATE
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC09', 2, 'affected child refreshed after the parent update',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(COUNTRY_NAME) = 'Beta'
           AND MAX(COUNTRY_CODE) = 'BB'
           AND MAX(CUSTOMER_NAME) = 'CUST ONE'
           AND MAX(SNF_CDC_STATUS) = 'UPDATE', FALSE),
       '1 active row, COUNTRY_NAME = Beta, COUNTRY_CODE = BB, own attributes unchanged, SNF_CDC_STATUS = UPDATE',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC09', 'DT_CUSTOMERS',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC09';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC09';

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
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC09';

-- ######################################################################################################################
-- SCENARIO TC10
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC10
--    Name ............. Parent DELETE - propagate
--    Category ......... Relationships
--    Catalog result ... Children marked deleted
--    Applies when ..... POLICY_PROPAGATE
--    Bound target ..... DT_CUSTOMERS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    With PARENT_DELETE_POLICY = PROPAGATE_DELETE, deleting a parent marks its children as deleted.
--    NOT_APPLICABLE (never PASS) when the Dynamic Tables were deployed with another policy. The shipped config uses KEEP_LIVE_BLANK_ENRICHMENT, see TC11.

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
--    Policy switch: this scenario only applies to a deployment with PARENT_DELETE_POLICY = PROPAGATE_DELETE.
--    To run it: set PARENT_DELETE_POLICY to PROPAGATE_DELETE in config/cdc_config.csv, BUILD and DEPLOY again, then set the session variable
--    PARENT_DELETE_POLICY below to the same value. With the shipped value (KEEP_LIVE_BLANK_ENRICHMENT) the result is NOT_APPLICABLE.


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 10000;   -- fixture keys of TC10 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC10';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC10';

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
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC10', 1, 'child enriched before the parent delete',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(COUNTRY_NAME) = 'Alpha', FALSE),
       '1 active row enriched with Alpha',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: delete the parent only
-- ======================================================================================================================
-- delete (flag) the PARENT only
UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = TRUE
 WHERE "country_id" = $SC_KEY + 51;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- PROPAGATE_DELETE deployed: the child row is a deleted row (SNF_DELETED_FLAG = TRUE, status DELETE)
-- otherwise the scenario result is NOT_APPLICABLE (the fixture statements still run and are cleaned up)
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC10', 2, 'PROPAGATE_DELETE: the child is marked deleted',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 1
           AND MAX(SNF_CDC_STATUS) = 'DELETE', FALSE),
       '1 row, SNF_DELETED_FLAG = TRUE, SNF_CDC_STATUS = DELETE (child marked deleted because its parent is deleted)',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC10', 'DT_CUSTOMERS',
       CASE WHEN $PARENT_DELETE_POLICY NOT IN ('KEEP_LIVE_BLANK_ENRICHMENT', 'PROPAGATE_DELETE') THEN 'FAIL'
            WHEN $PARENT_DELETE_POLICY <> 'PROPAGATE_DELETE' THEN 'NOT_APPLICABLE'
            ELSE IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL') END,
       CASE WHEN $PARENT_DELETE_POLICY NOT IN ('KEEP_LIVE_BLANK_ENRICHMENT', 'PROPAGATE_DELETE') THEN 'PARENT_DELETE_POLICY must be KEEP_LIVE_BLANK_ENRICHMENT or PROPAGATE_DELETE'
            WHEN $PARENT_DELETE_POLICY <> 'PROPAGATE_DELETE' THEN 'Applies only to a deployment with PARENT_DELETE_POLICY = PROPAGATE_DELETE'
            ELSE COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)') END,
       CASE WHEN $PARENT_DELETE_POLICY NOT IN ('KEEP_LIVE_BLANK_ENRICHMENT', 'PROPAGATE_DELETE') THEN 'configured policy = ' || $PARENT_DELETE_POLICY
            WHEN $PARENT_DELETE_POLICY <> 'PROPAGATE_DELETE' THEN 'NOT_APPLICABLE: PARENT_DELETE_POLICY = ' || $PARENT_DELETE_POLICY || ' (set it in cdc_config.csv, redeploy, set the same value above)'
            ELSE COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)') END
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC10';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC10';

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
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC10';

-- ######################################################################################################################
-- SCENARIO TC11
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC11
--    Name ............. Parent DELETE - keep live
--    Category ......... Relationships
--    Catalog result ... Enrichment cleared
--    Applies when ..... POLICY_KEEP
--    Bound target ..... DT_CUSTOMERS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    With PARENT_DELETE_POLICY = KEEP_LIVE_BLANK_ENRICHMENT (shipped), a deleted parent clears the enrichment of its children but the children stay live.
--    A deleted lookup never substitutes an older row of the same key.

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
--    Policy switch: this scenario only applies to a deployment with PARENT_DELETE_POLICY = KEEP_LIVE_BLANK_ENRICHMENT (the shipped value).
--    With PROPAGATE_DELETE deployed (and the variable below set accordingly) the result is NOT_APPLICABLE - TC10 covers that policy.


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 11000;   -- fixture keys of TC11 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC11';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC11';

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
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC11', 1, 'child enriched before the parent delete',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(COUNTRY_NAME) = 'Alpha', FALSE),
       '1 active row enriched with Alpha',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: delete the parent (newer delete event)
-- ======================================================================================================================
-- the parent is deleted by a NEWER delete event row while the older ACTIVE row stays in the raw table: a deleted lookup must never fall back to the older row
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 51, 'Alpha', 'aa',
       DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), TRUE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- the child row stays active, SNF_DELETED_FLAG = FALSE, SNF_CDC_STATUS is not DELETE
-- COUNTRY_NAME and COUNTRY_CODE are NULL (enrichment blanked, no fallback to the older Alpha row)
-- the parent row in DT_COUNTRIES is retained with SNF_DELETED_FLAG = TRUE
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC11', 2, 'child stays live, enrichment cleared',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(SNF_CDC_STATUS) <> 'DELETE'
           AND COUNT(COUNTRY_NAME) = 0
           AND COUNT(COUNTRY_CODE) = 0
           AND MAX(CUSTOMER_NAME) = 'CUST ONE', FALSE),
       '1 active row (not deleted), COUNTRY_NAME and COUNTRY_CODE are NULL - the older parent row (Alpha) is NOT used, own attributes kept',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC11', 3, 'the deleted parent is retained flagged in the lookup table',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 1, FALSE),
       '1 row in DT_COUNTRIES, SNF_DELETED_FLAG = TRUE',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 3 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC11', 'DT_CUSTOMERS',
       CASE WHEN $PARENT_DELETE_POLICY NOT IN ('KEEP_LIVE_BLANK_ENRICHMENT', 'PROPAGATE_DELETE') THEN 'FAIL'
            WHEN $PARENT_DELETE_POLICY <> 'KEEP_LIVE_BLANK_ENRICHMENT' THEN 'NOT_APPLICABLE'
            ELSE IFF(COUNT(*) = 3 AND COUNT_IF(PASSED) = 3, 'PASS', 'FAIL') END,
       CASE WHEN $PARENT_DELETE_POLICY NOT IN ('KEEP_LIVE_BLANK_ENRICHMENT', 'PROPAGATE_DELETE') THEN 'PARENT_DELETE_POLICY must be KEEP_LIVE_BLANK_ENRICHMENT or PROPAGATE_DELETE'
            WHEN $PARENT_DELETE_POLICY <> 'KEEP_LIVE_BLANK_ENRICHMENT' THEN 'Applies only to a deployment with PARENT_DELETE_POLICY = KEEP_LIVE_BLANK_ENRICHMENT'
            ELSE COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)') END,
       CASE WHEN $PARENT_DELETE_POLICY NOT IN ('KEEP_LIVE_BLANK_ENRICHMENT', 'PROPAGATE_DELETE') THEN 'configured policy = ' || $PARENT_DELETE_POLICY
            WHEN $PARENT_DELETE_POLICY <> 'KEEP_LIVE_BLANK_ENRICHMENT' THEN 'NOT_APPLICABLE: PARENT_DELETE_POLICY = ' || $PARENT_DELETE_POLICY || ' (set it in cdc_config.csv, redeploy, set the same value above)'
            ELSE COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)') END
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC11';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC11';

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
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC11';

-- ######################################################################################################################
-- SCENARIO TC12
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC12
--    Name ............. Parent restore
--    Category ......... Relationships
--    Catalog result ... Eligible children refreshed
--    Applies when ..... LOOKUP
--    Bound target ..... DT_CUSTOMERS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A deleted parent that is restored repopulates the enrichment of its eligible children (and un-deletes children only if they were deleted because of the parent).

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 12000;   -- fixture keys of TC12 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC12';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC12';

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
-- 5. CDC OPERATIONS - step 1 of 2: delete the parent
-- ======================================================================================================================
-- delete the parent
UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = TRUE
 WHERE "country_id" = $SC_KEY + 51;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC12', 1, 'parent is deleted in the lookup table',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 1, FALSE),
       '1 row, deleted',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: restore the parent
-- ======================================================================================================================
-- restore the parent (flag cleared) with new attribute values
UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET "country_name" = 'Gamma',
       "country_code" = 'gg',
       _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 40, $TS0::TIMESTAMP_NTZ),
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
-- child active with COUNTRY_NAME = Gamma and COUNTRY_CODE = GG after the restore
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC12', 2, 'restored parent repopulates the child',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(COUNTRY_NAME) = 'Gamma'
           AND MAX(COUNTRY_CODE) = 'GG', FALSE),
       '1 ACTIVE child row enriched with the restored parent values Gamma / GG (valid under either PARENT_DELETE_POLICY)',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC12', 'DT_CUSTOMERS',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC12';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC12';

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
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC12';

-- ######################################################################################################################
-- SCENARIO TC13
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC13
--    Name ............. Missing parent
--    Category ......... Relationships
--    Catalog result ... Child remains live
--    Applies when ..... LOOKUP
--    Bound target ..... DT_CUSTOMERS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A child whose parent does not exist (yet) is not dropped: it stays live with empty enrichment (MISSING_PARENT_POLICY = KEEP_CHILD).

-- ======================================================================================================================
-- 3. REQUIRED ENVIRONMENT AND TARGET OBJECTS
-- ======================================================================================================================
--    NON-PRODUCTION ONLY: this script INSERTs, UPDATEs and DELETEs rows of the raw source tables (fixture rows only: keys SC_KEY+1 .. SC_KEY+999).
--    Nothing is created except two session-scoped TEMPORARY harness tables (RGR_CHECK, RGR_RESULT) in the current schema. No schema is created, no table is cloned.
--    Raw source tables in <SRC_DB>.<SRC_SCHEMA> (only the columns listed here are written, plus the audit columns
--    _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED):
--        CUSTOMERS              (customer_id, customer_name, country_id, customer_code)
--    Dynamic Tables in <TGT_DB>.<TGT_SCHEMA>, deployed from the shipped definition, initialised and not suspended:
--        DT_COUNTRIES, DT_CUSTOMERS
--    Role: INSERT / UPDATE / DELETE on the source tables, SELECT and OPERATE (ALTER ... REFRESH) on the Dynamic Tables, a current database + schema (USE SCHEMA) that
--    allows CREATE TEMPORARY TABLE.


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 13000;   -- fixture keys of TC13 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC13';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC13';

-- 4c. baseline fixture rows
-- child referencing a parent key that has NO source row
INSERT INTO IDENTIFIER($SRC_CUSTOMERS)
    ("customer_id", "customer_name", "country_id", "customer_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'cust one', $SC_KEY + 51, 'c-1',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS: refresh lookup table and target
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- one active child row with NULL enrichment
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC13', 1, 'child remains live with empty enrichment',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(SNF_CDC_STATUS) = 'INSERT'
           AND COUNT(COUNTRY_NAME) = 0
           AND COUNT(COUNTRY_CODE) = 0
           AND MAX(CUSTOMER_NAME) = 'CUST ONE'
           AND MAX(COUNTRY_ID) = $SC_KEY + 51, FALSE),
       '1 active row, INSERT, COUNTRY_NAME / COUNTRY_CODE NULL (parent does not exist), own attributes loaded, COUNTRY_ID = parent key',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 1 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC13', 'DT_CUSTOMERS',
       IFF(COUNT(*) = 1 AND COUNT_IF(PASSED) = 1, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC13';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC13';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC13';

-- ######################################################################################################################
-- SCENARIO TC14
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC14
--    Name ............. Late parent arrival
--    Category ......... Relationships
--    Catalog result ... Enrichment populated
--    Applies when ..... LOOKUP
--    Bound target ..... DT_CUSTOMERS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A parent that arrives after its child populates the enrichment of the existing child row.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 14000;   -- fixture keys of TC14 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC14';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC14';

-- 4c. baseline fixture rows
-- child first
INSERT INTO IDENTIFIER($SRC_CUSTOMERS)
    ("customer_id", "customer_name", "country_id", "customer_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'cust one', $SC_KEY + 51, 'c-1',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: refresh: child without parent
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC14', 1, 'child live without parent',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND COUNT(COUNTRY_NAME) = 0, FALSE),
       '1 active row, enrichment NULL',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: the parent arrives late
-- ======================================================================================================================
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 51, 'Alpha', 'aa',
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- first NULL enrichment, after the late parent Alpha / AA, still one row
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC14', 2, 'late parent populates the enrichment',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(COUNTRY_NAME) = 'Alpha'
           AND MAX(COUNTRY_CODE) = 'AA', FALSE),
       'the SAME single active row now enriched with Alpha / AA',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC14', 'DT_CUSTOMERS',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC14';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC14';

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
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC14';

-- ######################################################################################################################
-- SCENARIO TC15
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC15
--    Name ............. Composite key change
--    Category ......... Key integrity
--    Catalog result ... Old key deleted, new key processed
--    Applies when ..... COMPOSITE_PK
--    Bound target ..... DT_ORDER_ITEMS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A change of a composite key is delivered as a delete of the old key and an insert of the new key: both are processed correctly.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 15000;   -- fixture keys of TC15 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_ORDER_ITEMS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC15';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC15';

-- 4c. baseline fixture rows
-- baseline item: order = SC_KEY+1, line 1, quantity 2, unit price 10.00
INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 1, $SC_KEY + 501, 2, 10.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC15', 1, 'baseline key active',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(SNF_KEY) = TO_VARCHAR($SC_KEY + 1) || '-1', FALSE),
       '1 active row, SNF_KEY = <order>-1',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'snf_key=' || COALESCE((MAX(SNF_KEY))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_ORDER_ITEMS)
WHERE ORDER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: old key deleted, new key inserted
-- ======================================================================================================================
-- the composite key changes (line 1 -> line 2): the OLD key is deleted ...
UPDATE IDENTIFIER($SRC_ORDER_ITEMS)
   SET _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = TRUE
 WHERE "order_id" = $SC_KEY + 1 AND "line_id" = 1;

-- ... and the NEW key is inserted with the same attributes
INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 2, $SC_KEY + 501, 2, 10.00,
       DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- old key (line 1): deleted, new key (line 2): active INSERT, LINE_AMOUNT 20.00, SNF_KEY = <order>-2
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC15', 2, 'old key deleted, new key processed',
       COALESCE(COUNT(*) = 2
           AND COUNT_IF(SNF_DELETED_FLAG) = 1
           AND COUNT_IF(SNF_KEY = TO_VARCHAR($SC_KEY + 1) || '-1' AND SNF_DELETED_FLAG AND SNF_CDC_STATUS = 'DELETE') = 1
           AND COUNT_IF(SNF_KEY = TO_VARCHAR($SC_KEY + 1) || '-2' AND NOT SNF_DELETED_FLAG AND SNF_CDC_STATUS = 'INSERT' AND LINE_ID = 2) = 1
           AND MAX(IFF(LINE_ID = 2, LINE_AMOUNT, NULL)) = 20.00, FALSE),
       '2 rows: key <order>-1 deleted (DELETE) and key <order>-2 active (INSERT, LINE_AMOUNT = 2 x 10.00 = 20.00)',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'keys=' || COALESCE((LISTAGG(SNF_KEY, ',') WITHIN GROUP (ORDER BY LINE_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_ORDER_ITEMS)
WHERE ORDER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC15', 'DT_ORDER_ITEMS',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC15';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC15';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_ORDER_ITEMS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC15';

-- ######################################################################################################################
-- SCENARIO TC16
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC16
--    Name ............. Child and parent change together
--    Category ......... Relationships
--    Catalog result ... Correct single target row
--    Applies when ..... LOOKUP
--    Bound target ..... DT_CUSTOMERS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A child and its parent change together: the target has one correct row (no duplicate, no mix of old and new values).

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 16000;   -- fixture keys of TC16 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC16';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC16';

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
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC16', 1, 'baseline',
       COALESCE(COUNT(*) = 1
           AND MAX(CUSTOMER_NAME) = 'CUST ONE'
           AND MAX(COUNTRY_NAME) = 'Alpha', FALSE),
       'CUST ONE / Alpha',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: change child and parent together
-- ======================================================================================================================
-- child and parent change with the SAME event time, before one common refresh
UPDATE IDENTIFIER($SRC_CUSTOMERS)
   SET "customer_name" = 'cust two',
       _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 40, $TS0::TIMESTAMP_NTZ)
 WHERE "customer_id" = $SC_KEY + 1;

UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET "country_name" = 'Beta',
       "country_code" = 'bb',
       _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 40, $TS0::TIMESTAMP_NTZ)
 WHERE "country_id" = $SC_KEY + 51;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- one row: CUSTOMER_NAME = CUST TWO, COUNTRY_NAME = Beta, COUNTRY_CODE = BB
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC16', 2, 'one consistent row after the simultaneous change',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(CUSTOMER_NAME) = 'CUST TWO'
           AND MAX(COUNTRY_NAME) = 'Beta'
           AND MAX(COUNTRY_CODE) = 'BB'
           AND MAX(SNF_CDC_STATUS) = 'UPDATE', FALSE),
       'exactly 1 active row with the new child name CUST TWO AND the new parent values Beta / BB',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL') || ' | ' ||
              'customer_name=' || COALESCE((MAX(CUSTOMER_NAME))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC16', 'DT_CUSTOMERS',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC16';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC16';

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
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC16';

-- ######################################################################################################################
-- SCENARIO TC17
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC17
--    Name ............. Same timestamp
--    Category ......... Deduplication
--    Catalog result ... Documented tie policy
--    Applies when ..... ALWAYS
--    Bound target ..... DT_COUNTRIES

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    Two events of one key with exactly the same event timestamp: the documented tie policy is DELETE WINS, independent of the physical row order.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 17000;   -- fixture keys of TC17 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC17';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC17';

-- 4c. baseline fixture rows
-- (none: the rows used by this scenario are the CDC operations of section 5)

-- ======================================================================================================================
-- 5. CDC OPERATIONS: insert tie events for two keys (both physical orders)
-- ======================================================================================================================
-- key 1: active event at time 1, then delete event at the SAME time 1
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Tie one', 't1',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Tie one', 't1',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), TRUE;

-- key 2: the delete event is inserted FIRST, the active event (same time) second
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 'Tie two', 't2',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), TRUE;

INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 'Tie two', 't2',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- both keys are deleted rows in the target (tie policy: delete wins)
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC17', 1, 'with equal timestamps the delete wins',
       COALESCE(COUNT(*) = 2
           AND COUNT_IF(SNF_DELETED_FLAG) = 2
           AND COUNT_IF(SNF_CDC_STATUS = 'DELETE') = 2, FALSE),
       '2 rows (one per key), both SNF_DELETED_FLAG = TRUE, SNF_CDC_STATUS = DELETE: tie policy = the delete event wins whatever the physical order',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'delete_status=' || COALESCE((COUNT_IF(SNF_CDC_STATUS = 'DELETE'))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 1 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC17', 'DT_COUNTRIES',
       IFF(COUNT(*) = 1 AND COUNT_IF(PASSED) = 1, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC17';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC17';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC17';

-- ######################################################################################################################
-- SCENARIO TC18
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC18
--    Name ............. Newer DELETE vs. older active row
--    Category ......... Event ordering
--    Catalog result ... DELETE wins
--    Applies when ..... ALWAYS
--    Bound target ..... DT_COUNTRIES

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A delete event that is newer than an active event of the same key wins.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 18000;   -- fixture keys of TC18 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC18';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC18';

-- 4c. baseline fixture rows
-- (none: the rows used by this scenario are the CDC operations of section 5)

-- ======================================================================================================================
-- 5. CDC OPERATIONS: insert an older active event and a newer delete event
-- ======================================================================================================================
-- older active event (time 1)
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- newer delete event (time 2)
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), TRUE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- one target row, SNF_DELETED_FLAG = TRUE, SNF_CDC_STATUS = DELETE
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC18', 1, 'newer delete wins over older active row',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 1
           AND MAX(SNF_CDC_STATUS) = 'DELETE', FALSE),
       '1 row, deleted (the delete event is newer than the active event)',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 1 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC18', 'DT_COUNTRIES',
       IFF(COUNT(*) = 1 AND COUNT_IF(PASSED) = 1, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC18';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC18';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC18';

-- ######################################################################################################################
-- SCENARIO TC19
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC19
--    Name ............. Late UPDATE after DELETE
--    Category ......... Event ordering
--    Catalog result ... Stale update rejected
--    Applies when ..... ALWAYS
--    Bound target ..... DT_COUNTRIES

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    An update that arrives after a delete but is older than the delete is rejected: the row stays deleted.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 19000;   -- fixture keys of TC19 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC19';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC19';

-- 4c. baseline fixture rows
-- (none: the rows used by this scenario are the CDC operations of section 5)

-- ======================================================================================================================
-- 5. CDC OPERATIONS: insert active (t1), delete (t3) and the late stale update (t2)
-- ======================================================================================================================
-- active event (time 1)
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- delete event (time 3)
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ), TRUE;

-- LATE update: arrives (is inserted) after the delete but carries the OLDER event time 2
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Stale update', 'su',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- one target row, SNF_DELETED_FLAG = TRUE (the stale update did not revive it)
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC19', 1, 'stale update after the delete is rejected',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 1
           AND MAX(SNF_CDC_STATUS) = 'DELETE', FALSE),
       '1 row, still deleted: the late-arriving update (event time 2) is older than the delete (event time 3) and must not revive the row',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 1 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC19', 'DT_COUNTRIES',
       IFF(COUNT(*) = 1 AND COUNT_IF(PASSED) = 1, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC19';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC19';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC19';

-- ######################################################################################################################
-- SCENARIO TC20
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC20
--    Name ............. Repeated refresh
--    Category ......... Deduplication
--    Catalog result ... No duplicate rows
--    Applies when ..... ALWAYS   (smoke scenario)
--    Bound target ..... DT_COUNTRIES

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    Refreshing again without any source change does not duplicate rows.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 20000;   -- fixture keys of TC20 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC20';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC20';

-- 4c. baseline fixture rows
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa1',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 'Beta', 'bb2',
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: first refresh
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC20', 1, 'after the first refresh',
       COALESCE(COUNT(*) = 2
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND COUNT(DISTINCT COUNTRY_ID) = 2, FALSE),
       '2 rows, 2 distinct keys',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'distinct_keys=' || COALESCE((COUNT(DISTINCT COUNTRY_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: second refresh without any source change
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- 2 rows after each refresh, no duplicate key
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC20', 2, 'after the repeated refresh: no duplicates',
       COALESCE(COUNT(*) = 2
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND COUNT(DISTINCT COUNTRY_ID) = 2
           AND MAX(IFF(COUNTRY_ID = $SC_KEY + 1, COUNTRY_NAME, NULL)) = 'Alpha'
           AND MAX(IFF(COUNTRY_ID = $SC_KEY + 2, COUNTRY_NAME, NULL)) = 'Beta'
           AND (SELECT COUNT(COUNTRY_ID) - COUNT(DISTINCT COUNTRY_ID) FROM IDENTIFIER($TGT_DT_COUNTRIES)) = 0, FALSE),
       'still exactly 2 rows with 2 distinct keys, values unchanged, no duplicate key in the whole table',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'distinct_keys=' || COALESCE((COUNT(DISTINCT COUNTRY_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC20', 'DT_COUNTRIES',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC20';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC20';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC20';

-- ######################################################################################################################
-- SCENARIO TC21
-- ######################################################################################################################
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

-- ######################################################################################################################
-- SCENARIO TC22
-- ######################################################################################################################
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

-- ######################################################################################################################
-- SCENARIO TC23
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC23
--    Name ............. Self-join manager update
--    Category ......... Complex relationships
--    Catalog result ... Affected employees refreshed
--    Applies when ..... SELF_JOIN
--    Bound target ..... DT_EMPLOYEE_HIERARCHY

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    The same employee table is joined twice (manager, senior manager): a manager update refreshes exactly the employees that refer to that manager.

-- ======================================================================================================================
-- 3. REQUIRED ENVIRONMENT AND TARGET OBJECTS
-- ======================================================================================================================
--    NON-PRODUCTION ONLY: this script INSERTs, UPDATEs and DELETEs rows of the raw source tables (fixture rows only: keys SC_KEY+1 .. SC_KEY+999).
--    Nothing is created except two session-scoped TEMPORARY harness tables (RGR_CHECK, RGR_RESULT) in the current schema. No schema is created, no table is cloned.
--    Raw source tables in <SRC_DB>.<SRC_SCHEMA> (only the columns listed here are written, plus the audit columns
--    _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED):
--        EMPLOYEES              (employee_id, employee_name, manager_id)
--    Dynamic Tables in <TGT_DB>.<TGT_SCHEMA>, deployed from the shipped definition, initialised and not suspended:
--        DT_EMPLOYEES, DT_EMPLOYEE_HIERARCHY
--    Role: INSERT / UPDATE / DELETE on the source tables, SELECT and OPERATE (ALTER ... REFRESH) on the Dynamic Tables, a current database + schema (USE SCHEMA) that
--    allows CREATE TEMPORARY TABLE.


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 23000;   -- fixture keys of TC23 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_EMPLOYEES) WHERE "employee_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC23';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC23';

-- 4c. baseline fixture rows
INSERT INTO IDENTIFIER($SRC_EMPLOYEES)
    ("employee_id", "employee_name", "manager_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Ceo One', NULL,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_EMPLOYEES)
    ("employee_id", "employee_name", "manager_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 'Mgr Two', $SC_KEY + 1,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_EMPLOYEES)
    ("employee_id", "employee_name", "manager_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 3, 'Emp Three', $SC_KEY + 2,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_EMPLOYEES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_EMPLOYEE_HIERARCHY) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC23', 1, 'initial hierarchy',
       COALESCE(COUNT(*) = 3
           AND MAX(IFF(EMPLOYEE_ID = $SC_KEY + 3, MANAGER_NAME, NULL)) = 'Mgr Two'
           AND MAX(IFF(EMPLOYEE_ID = $SC_KEY + 3, SENIOR_MANAGER_NAME, NULL)) = 'Ceo One'
           AND MAX(IFF(EMPLOYEE_ID = $SC_KEY + 2, MANAGER_NAME, NULL)) = 'Ceo One'
           AND (COUNT_IF(EMPLOYEE_ID = $SC_KEY + 2) = 1 AND COUNT_IF((EMPLOYEE_ID = $SC_KEY + 2) AND SENIOR_MANAGER_NAME IS NOT NULL) = 0)
           AND (COUNT_IF(EMPLOYEE_ID = $SC_KEY + 1) = 1 AND COUNT_IF((EMPLOYEE_ID = $SC_KEY + 1) AND MANAGER_NAME IS NOT NULL) = 0)
           AND (COUNT_IF(EMPLOYEE_ID = $SC_KEY + 1) = 1 AND COUNT_IF((EMPLOYEE_ID = $SC_KEY + 1) AND SENIOR_MANAGER_NAME IS NOT NULL) = 0), FALSE),
       'employee 3: manager Mgr Two / senior Ceo One, employee 2: manager Ceo One / no senior, employee 1: no manager',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'managers=' || COALESCE((LISTAGG(COALESCE(MANAGER_NAME, '-'), ',') WITHIN GROUP (ORDER BY EMPLOYEE_ID))::VARCHAR, 'NULL') || ' | ' ||
              'seniors=' || COALESCE((LISTAGG(COALESCE(SENIOR_MANAGER_NAME, '-'), ',') WITHIN GROUP (ORDER BY EMPLOYEE_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_EMPLOYEE_HIERARCHY)
WHERE EMPLOYEE_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: rename the top manager
-- ======================================================================================================================
-- rename the top manager (employee 1)
UPDATE IDENTIFIER($SRC_EMPLOYEES)
   SET "employee_name" = 'Ceo Renamed',
       _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ)
 WHERE "employee_id" = $SC_KEY + 1;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_EMPLOYEES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_EMPLOYEE_HIERARCHY) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- initial: employee 3 -> Mgr Two -> Ceo One
-- after the rename: employee 2 manager and employee 3 senior manager = Ceo Renamed, employee 3 direct manager unchanged
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC23', 2, 'manager rename refreshes the affected employees only',
       COALESCE(COUNT(*) = 3
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(IFF(EMPLOYEE_ID = $SC_KEY + 1, EMPLOYEE_NAME, NULL)) = 'Ceo Renamed'
           AND MAX(IFF(EMPLOYEE_ID = $SC_KEY + 2, MANAGER_NAME, NULL)) = 'Ceo Renamed'
           AND MAX(IFF(EMPLOYEE_ID = $SC_KEY + 3, SENIOR_MANAGER_NAME, NULL)) = 'Ceo Renamed'
           AND MAX(IFF(EMPLOYEE_ID = $SC_KEY + 3, MANAGER_NAME, NULL)) = 'Mgr Two'
           AND MAX(IFF(EMPLOYEE_ID = $SC_KEY + 2, EMPLOYEE_NAME, NULL)) = 'Mgr Two', FALSE),
       'employee 2 manager and employee 3 senior manager = Ceo Renamed, employee 3 direct manager still Mgr Two',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'managers=' || COALESCE((LISTAGG(COALESCE(MANAGER_NAME, '-'), ',') WITHIN GROUP (ORDER BY EMPLOYEE_ID))::VARCHAR, 'NULL') || ' | ' ||
              'seniors=' || COALESCE((LISTAGG(COALESCE(SENIOR_MANAGER_NAME, '-'), ',') WITHIN GROUP (ORDER BY EMPLOYEE_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_EMPLOYEE_HIERARCHY)
WHERE EMPLOYEE_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC23', 'DT_EMPLOYEE_HIERARCHY',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC23';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC23';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_EMPLOYEES) WHERE "employee_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_EMPLOYEES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_EMPLOYEE_HIERARCHY) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC23';

-- ######################################################################################################################
-- SCENARIO TC24
-- ######################################################################################################################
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

-- ######################################################################################################################
-- SCENARIO TC25
-- ######################################################################################################################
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

-- ######################################################################################################################
-- SCENARIO TC26
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC26
--    Name ............. Many-to-many relationship
--    Category ......... Complex relationships
--    Catalog result ... Correct configured target grain
--    Applies when ..... BRIDGE
--    Bound target ..... DT_PRODUCT_TAGS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A many-to-many relationship through a bridge table gives exactly one target row per bridge row (the configured grain), with both lookups resolved.

-- ======================================================================================================================
-- 3. REQUIRED ENVIRONMENT AND TARGET OBJECTS
-- ======================================================================================================================
--    NON-PRODUCTION ONLY: this script INSERTs, UPDATEs and DELETEs rows of the raw source tables (fixture rows only: keys SC_KEY+1 .. SC_KEY+999).
--    Nothing is created except two session-scoped TEMPORARY harness tables (RGR_CHECK, RGR_RESULT) in the current schema. No schema is created, no table is cloned.
--    Raw source tables in <SRC_DB>.<SRC_SCHEMA> (only the columns listed here are written, plus the audit columns
--    _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED):
--        PRODUCTS               (product_id, product_name)
--        PRODUCT_TAGS           (product_id, tag_id)
--        TAGS                   (tag_id, tag_name)
--    Dynamic Tables in <TGT_DB>.<TGT_SCHEMA>, deployed from the shipped definition, initialised and not suspended:
--        DT_PRODUCTS, DT_PRODUCT_TAGS, DT_TAGS
--    Role: INSERT / UPDATE / DELETE on the source tables, SELECT and OPERATE (ALTER ... REFRESH) on the Dynamic Tables, a current database + schema (USE SCHEMA) that
--    allows CREATE TEMPORARY TABLE.


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 26000;   -- fixture keys of TC26 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_PRODUCTS) WHERE "product_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_PRODUCT_TAGS) WHERE "product_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_TAGS) WHERE "tag_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC26';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC26';

-- 4c. baseline fixture rows
INSERT INTO IDENTIFIER($SRC_PRODUCTS)
    ("product_id", "product_name", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Widget',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_PRODUCTS)
    ("product_id", "product_name", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 'Gadget',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_TAGS)
    ("tag_id", "tag_name", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 11, 'red',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_TAGS)
    ("tag_id", "tag_name", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 12, 'blue',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS: insert the bridge rows, refresh lookups and the bridge target
-- ======================================================================================================================
-- bridge rows: Widget/red, Widget/blue, Gadget/red (NOT Gadget/blue)
INSERT INTO IDENTIFIER($SRC_PRODUCT_TAGS)
    ("product_id", "tag_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, $SC_KEY + 11,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_PRODUCT_TAGS)
    ("product_id", "tag_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, $SC_KEY + 12,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_PRODUCT_TAGS)
    ("product_id", "tag_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, $SC_KEY + 11,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_TAGS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCT_TAGS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- 3 rows: Widget/red, Widget/blue, Gadget/red, no Gadget/blue row, unique SNF_KEY
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC26', 1, 'one target row per configured (product, tag) pair',
       COALESCE(COUNT(*) = 3
           AND COUNT(DISTINCT SNF_KEY) = 3
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND COUNT_IF(PRODUCT_ID = $SC_KEY + 2 AND TAG_ID = $SC_KEY + 12) = 0
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND TAG_ID = $SC_KEY + 11, PRODUCT_NAME, NULL)) = 'Widget'
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND TAG_ID = $SC_KEY + 11, TAG_NAME, NULL)) = 'red'
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND TAG_ID = $SC_KEY + 12, PRODUCT_NAME, NULL)) = 'Widget'
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND TAG_ID = $SC_KEY + 12, TAG_NAME, NULL)) = 'blue'
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 2 AND TAG_ID = $SC_KEY + 11, PRODUCT_NAME, NULL)) = 'Gadget'
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 2 AND TAG_ID = $SC_KEY + 11, TAG_NAME, NULL)) = 'red'
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND TAG_ID = $SC_KEY + 12, SNF_KEY, NULL)) = TO_VARCHAR($SC_KEY + 1) || '-' || TO_VARCHAR($SC_KEY + 12), FALSE),
       'exactly 3 rows (grain = product x tag, no cross product: no row for Gadget/blue), names resolved per row, SNF_KEY = <product>-<tag>',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'distinct_keys=' || COALESCE((COUNT(DISTINCT SNF_KEY))::VARCHAR, 'NULL') || ' | ' ||
              'pairs=' || COALESCE((LISTAGG(PRODUCT_NAME || '/' || TAG_NAME, ',') WITHIN GROUP (ORDER BY SNF_KEY))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_PRODUCT_TAGS)
WHERE PRODUCT_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 1 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC26', 'DT_PRODUCT_TAGS',
       IFF(COUNT(*) = 1 AND COUNT_IF(PASSED) = 1, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC26';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC26';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_PRODUCTS) WHERE "product_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_PRODUCT_TAGS) WHERE "product_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_TAGS) WHERE "tag_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_TAGS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCT_TAGS) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC26';

-- ######################################################################################################################
-- SCENARIO TC27
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC27
--    Name ............. New product price
--    Category ......... Transformations
--    Catalog result ... Previous price end date recalculated
--    Applies when ..... CTE
--    Bound target ..... DT_PRODUCT_PRICE_HISTORY

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    Inserting a new product price recalculates PRICE_END_DATE / PRICE_DURATION_DAYS / PRICE_STATUS of the previous price (CTE partition insertion).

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 27000;   -- fixture keys of TC27 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_PRODUCT_PRICES) WHERE "product_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC27';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC27';

-- 4c. baseline fixture rows
-- price 1 of product SC_KEY+1
INSERT INTO IDENTIFIER($SRC_PRODUCT_PRICES)
    ("product_id", "effective_date", "price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, DATE '2021-01-01', 10.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- price 2 of the same product
INSERT INTO IDENTIFIER($SRC_PRODUCT_PRICES)
    ("product_id", "effective_date", "price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, DATE '2021-06-01', 12.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC27', 1, 'two prices: first is historical, second is current',
       COALESCE(COUNT(*) = 2
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_END_DATE, NULL)) = DATEADD(DAY, -1, DATE '2021-06-01')
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_DURATION_DAYS, NULL)) = DATEDIFF(DAY, DATE '2021-01-01', DATE '2021-06-01')
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-01-01', PRICE_STATUS, NULL)) = 'HISTORICAL'
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') AND PRICE_END_DATE IS NOT NULL) = 0)
           AND (COUNT_IF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') = 1 AND COUNT_IF((PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01') AND PRICE_DURATION_DAYS IS NOT NULL) = 0)
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01', PRICE_STATUS, NULL)) = 'CURRENT', FALSE),
       'price 2021-01-01: END 2021-05-31, 151 days, HISTORICAL (next price 2021-06-01) - price 2021-06-01: CURRENT, END NULL, DURATION NULL',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'end_dates=' || COALESCE((LISTAGG(COALESCE(TO_VARCHAR(PRICE_END_DATE), '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL') || ' | ' ||
              'durations=' || COALESCE((LISTAGG(COALESCE(TO_VARCHAR(PRICE_DURATION_DAYS), '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL') || ' | ' ||
              'statuses=' || COALESCE((LISTAGG(COALESCE(PRICE_STATUS, '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY)
WHERE PRODUCT_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: insert the new price
-- ======================================================================================================================
-- a NEW, later price of the same product arrives
INSERT INTO IDENTIFIER($SRC_PRODUCT_PRICES)
    ("product_id", "effective_date", "price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, DATE '2021-09-01', 15.00,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- baseline: 2021-01-01 -> END 2021-05-31 / 151 days / HISTORICAL, 2021-06-01 -> CURRENT
-- after the new price 2021-09-01: 2021-06-01 -> END 2021-08-31 / 92 days / HISTORICAL, 2021-09-01 -> CURRENT, 2021-01-01 unchanged
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC27', 2, 'new price recalculates the previous price',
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
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01', PRICE_STATUS, NULL)) = 'CURRENT'
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-09-01', PRICE, NULL)) = 15.00
           AND MAX(IFF(PRODUCT_ID = $SC_KEY + 1 AND EFFECTIVE_DATE = DATE '2021-06-01', PRICE, NULL)) = 12.00, FALSE),
       'price 2021-06-01 is recalculated: END 2021-08-31, 92 days, HISTORICAL - first price unchanged - new price 2021-09-01 (15.00): CURRENT, END NULL, DURATION NULL',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'end_dates=' || COALESCE((LISTAGG(COALESCE(TO_VARCHAR(PRICE_END_DATE), '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL') || ' | ' ||
              'durations=' || COALESCE((LISTAGG(COALESCE(TO_VARCHAR(PRICE_DURATION_DAYS), '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL') || ' | ' ||
              'statuses=' || COALESCE((LISTAGG(COALESCE(PRICE_STATUS, '-'), ',') WITHIN GROUP (ORDER BY EFFECTIVE_DATE))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY)
WHERE PRODUCT_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 2 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC27', 'DT_PRODUCT_PRICE_HISTORY',
       IFF(COUNT(*) = 2 AND COUNT_IF(PASSED) = 2, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC27';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC27';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_PRODUCT_PRICES) WHERE "product_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC27';

-- ######################################################################################################################
-- SCENARIO TC28
-- ######################################################################################################################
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

-- ######################################################################################################################
-- SCENARIO TC30
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC30
--    Name ............. Unrelated source change
--    Category ......... Isolation
--    Catalog result ... Unaffected target rows unchanged
--    Applies when ..... ALWAYS   (smoke scenario)
--    Bound target ..... DT_COUNTRIES

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A source change of one key leaves the target row of another key completely unchanged.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 30000;   -- fixture keys of TC30 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC30';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC30';

-- 4c. baseline fixture rows
-- row 1 (will stay untouched)
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'Alpha', 'aa1',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- row 2 (will change)
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 'Beta', 'bb2',
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 2: refresh the baseline and snapshot row 1
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- harness step (not an assertion)
-- snapshot of the row that must stay untouched (session-scoped TEMPORARY table, dropped in section 9)
CREATE OR REPLACE TEMPORARY TABLE RGR_SNAP_TC30 AS
SELECT * FROM IDENTIFIER($TGT_DT_COUNTRIES) WHERE COUNTRY_ID = $SC_KEY + 1;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 2: change only row 2 (logical delete)
-- ======================================================================================================================
UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ),
       _SNOWFLAKE_DELETED = TRUE
 WHERE "country_id" = $SC_KEY + 2;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 2 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- row 1 of the target is identical to the snapshot taken before the change, in every column including the metadata timestamps
-- row 2 is deleted, proving that the change was processed
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC30', 1, 'unaffected row identical, changed row processed',
       COALESCE(COUNT(*) = 2
           AND (SELECT COUNT(*) FROM RGR_SNAP_TC30) = 1
           AND (SELECT COUNT(*) FROM (SELECT * FROM IDENTIFIER($TGT_DT_COUNTRIES) WHERE COUNTRY_ID = $SC_KEY + 1 EXCEPT SELECT * FROM RGR_SNAP_TC30)) = 0
           AND (SELECT COUNT(*) FROM (SELECT * FROM RGR_SNAP_TC30 EXCEPT SELECT * FROM IDENTIFIER($TGT_DT_COUNTRIES) WHERE COUNTRY_ID = $SC_KEY + 1)) = 0
           AND COUNT_IF(COUNTRY_ID = $SC_KEY + 2 AND SNF_DELETED_FLAG) = 1
           AND COUNT_IF(COUNTRY_ID = $SC_KEY + 1 AND NOT SNF_DELETED_FLAG) = 1, FALSE),
       'row 1 is column-for-column identical to its snapshot taken before the change (no difference in either direction), row 2 (the changed row) is deleted',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'snapshot_rows=' || COALESCE(((SELECT COUNT(*) FROM RGR_SNAP_TC30))::VARCHAR, 'NULL') || ' | ' ||
              'row1_changed_columns=' || COALESCE(((SELECT COUNT(*) FROM (SELECT * FROM IDENTIFIER($TGT_DT_COUNTRIES) WHERE COUNTRY_ID = $SC_KEY + 1 EXCEPT SELECT * FROM RGR_SNAP_TC30)))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_COUNTRIES)
WHERE COUNTRY_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 1 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC30', 'DT_COUNTRIES',
       IFF(COUNT(*) = 1 AND COUNT_IF(PASSED) = 1, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC30';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC30';

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- 9a. delete the fixture rows by their key range (nothing else is touched)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 9b. let the targets drop the fixture rows (refresh the same Dynamic Tables, upstream first)
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;

-- 9c. drop temporary objects created by this script (RGR_CHECK / RGR_RESULT stay for the session summary)
DROP TABLE IF EXISTS RGR_SNAP_TC30;
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC30';

-- ######################################################################################################################
-- SCENARIO TC31
-- ######################################################################################################################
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

-- ######################################################################################################################
-- SCENARIO TC32
-- ######################################################################################################################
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

-- ######################################################################################################################
-- SCENARIO TC33
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC33
--    Name ............. Relationship key changes
--    Category ......... Key integrity
--    Catalog result ... Old and new affected keys resolved
--    Applies when ..... RELATIONSHIP
--    Bound target ..... DT_CUSTOMERS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    When the relationship key of a child changes, the child is resolved against the NEW parent, and the OLD parent no longer affects it.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 33000;   -- fixture keys of TC33 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_COUNTRIES) WHERE "country_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_CUSTOMERS) WHERE "customer_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC33';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC33';

-- 4c. baseline fixture rows
-- old parent
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 51, 'Alpha', 'aa',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- new parent
INSERT INTO IDENTIFIER($SRC_COUNTRIES)
    ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 52, 'Beta', 'bb',
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- child referencing the OLD parent
INSERT INTO IDENTIFIER($SRC_CUSTOMERS)
    ("customer_id", "customer_name", "country_id", "customer_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 'cust one', $SC_KEY + 51, 'c-1',
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 1 of 3: refresh the baseline
-- ======================================================================================================================
-- (no source change in this step)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 1 of 3 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC33', 1, 'child resolved to the old parent',
       COALESCE(COUNT(*) = 1
           AND MAX(COUNTRY_ID) = $SC_KEY + 51
           AND MAX(COUNTRY_NAME) = 'Alpha', FALSE),
       'COUNTRY_ID = old parent key, Alpha',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL') || ' | ' ||
              'country_id=' || COALESCE((MAX(COUNTRY_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 2 of 3: change the child's relationship key
-- ======================================================================================================================
-- the child's relationship key changes from the old to the new parent
UPDATE IDENTIFIER($SRC_CUSTOMERS)
   SET "country_id" = $SC_KEY + 52,
       _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 30, $TS0::TIMESTAMP_NTZ)
 WHERE "customer_id" = $SC_KEY + 1;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 2 of 3 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- checkpoint assertion: evaluated now (the state is overwritten by the next step), collected in RGR_CHECK and summarised in section 8
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC33', 2, 'relationship key changed: new parent resolved',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(COUNTRY_ID) = $SC_KEY + 52
           AND MAX(COUNTRY_NAME) = 'Beta'
           AND MAX(COUNTRY_CODE) = 'BB', FALSE),
       'COUNTRY_ID = new parent key, COUNTRY_NAME = Beta, COUNTRY_CODE = BB',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL') || ' | ' ||
              'country_id=' || COALESCE((MAX(COUNTRY_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- ======================================================================================================================
-- 5. CDC OPERATIONS - step 3 of 3: change old and new parent
-- ======================================================================================================================
-- now BOTH parents change
UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET "country_name" = 'Alpha Changed',
       _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 40, $TS0::TIMESTAMP_NTZ)
 WHERE "country_id" = $SC_KEY + 51;

UPDATE IDENTIFIER($SRC_COUNTRIES)
   SET "country_name" = 'Beta Changed',
       _SNOWFLAKE_UPDATED_AT = DATEADD(MINUTE, 40, $TS0::TIMESTAMP_NTZ)
 WHERE "country_id" = $SC_KEY + 52;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH - step 3 of 3 (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_COUNTRIES) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_CUSTOMERS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- baseline Alpha, after the key change Beta / BB, after changing both parents Beta Changed
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC33', 3, 'old parent no longer affects the child, new parent does',
       COALESCE(COUNT(*) = 1
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(COUNTRY_ID) = $SC_KEY + 52
           AND MAX(COUNTRY_NAME) = 'Beta Changed', FALSE),
       'after changing BOTH parents: the child follows only the NEW parent (Beta Changed), not Alpha Changed',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'deleted=' || COALESCE((COUNT_IF(SNF_DELETED_FLAG))::VARCHAR, 'NULL') || ' | ' ||
              'status=' || COALESCE((MAX(SNF_CDC_STATUS))::VARCHAR, 'NULL') || ' | ' ||
              'country_name=' || COALESCE((MAX(COUNTRY_NAME))::VARCHAR, 'NULL') || ' | ' ||
              'country_code=' || COALESCE((MAX(COUNTRY_CODE))::VARCHAR, 'NULL') || ' | ' ||
              'country_id=' || COALESCE((MAX(COUNTRY_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_CUSTOMERS)
WHERE CUSTOMER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 3 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC33', 'DT_CUSTOMERS',
       IFF(COUNT(*) = 3 AND COUNT_IF(PASSED) = 3, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC33';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC33';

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
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC33';

-- ######################################################################################################################
-- SCENARIO TC34
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC34
--    Name ............. Composite join
--    Category ......... Key integrity
--    Catalog result ... Correct multi-column matching
--    Applies when ..... COMPOSITE_JOIN
--    Bound target ..... DT_ORDER_ITEM_DETAILS

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    A composite (two-column) join matches on every join column, not on the first column only.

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


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
SET SC_KEY = $KEY_BASE + 34000;   -- fixture keys of TC34 are SC_KEY + 1 .. SC_KEY + 999 (cleanup deletes exactly this range)

-- 4a. remove leftovers of an earlier aborted run of this scenario (fixture key range only)
DELETE FROM IDENTIFIER($SRC_ORDER_ITEMS) WHERE "order_id" BETWEEN $SC_KEY AND $SC_KEY + 999;
DELETE FROM IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS) WHERE "discount_id" BETWEEN $SC_KEY AND $SC_KEY + 999;

-- 4b. reset the harness rows of this scenario
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC34';
DELETE FROM RGR_RESULT WHERE SCENARIO_ID = 'TC34';

-- 4c. baseline fixture rows
-- four items: (order 1, line 1) (order 1, line 2) (order 2, line 1) (order 2, line 2)
INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 1, $SC_KEY + 501, 1, 50.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, 2, $SC_KEY + 501, 1, 20.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 1, $SC_KEY + 501, 1, 30.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDER_ITEMS)
    ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, 2, $SC_KEY + 501, 1, 40.00,
       DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 10, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 5. CDC OPERATIONS: insert the discounts, refresh the chain
-- ======================================================================================================================
-- discounts: only the FULL (order_id, line_id) pair identifies the item
INSERT INTO IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS)
    ("discount_id", "order_id", "line_id", "discount_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 1, $SC_KEY + 1, 1, 5.00,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS)
    ("discount_id", "order_id", "line_id", "discount_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 2, $SC_KEY + 1, 2, 7.00,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS)
    ("discount_id", "order_id", "line_id", "discount_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 3, $SC_KEY + 1, 2, 3.00,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

INSERT INTO IDENTIFIER($SRC_ORDER_ITEM_DISCOUNTS)
    ("discount_id", "order_id", "line_id", "discount_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT $SC_KEY + 4, $SC_KEY + 2, 1, 100.00,
       DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), DATEADD(MINUTE, 20, $TS0::TIMESTAMP_NTZ), FALSE;

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH (upstream first)
-- ======================================================================================================================
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEMS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEM_DISCOUNTS) REFRESH;
ALTER DYNAMIC TABLE IDENTIFIER($TGT_DT_ORDER_ITEM_DETAILS) REFRESH;

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- (1,1) 5.00, (1,2) 10.00, (2,1) 100.00, (2,2) NULL
-- Expected values are written from the fixture literals above, never read from the object under test.

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- Every assertion is one INSERT into RGR_CHECK that returns exactly ONE row (an aggregate), so a missing row can never be a PASS.
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC34', 1, 'discounts matched on BOTH join columns',
       COALESCE(COUNT(*) = 4
           AND COUNT_IF(SNF_DELETED_FLAG) = 0
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1 AND LINE_ID = 1, TOTAL_DISCOUNT, NULL)) = 5.00
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1 AND LINE_ID = 2, TOTAL_DISCOUNT, NULL)) = 10.00
           AND MAX(IFF(ORDER_ID = $SC_KEY + 2 AND LINE_ID = 1, TOTAL_DISCOUNT, NULL)) = 100.00
           AND (COUNT_IF(ORDER_ID = $SC_KEY + 2 AND LINE_ID = 2) = 1 AND COUNT_IF((ORDER_ID = $SC_KEY + 2 AND LINE_ID = 2) AND TOTAL_DISCOUNT IS NOT NULL) = 0)
           AND MAX(IFF(ORDER_ID = $SC_KEY + 1 AND LINE_ID = 2, SNF_KEY, NULL)) = TO_VARCHAR($SC_KEY + 1) || '-2', FALSE),
       '(order 1, line 1) = 5.00, (order 1, line 2) = 7.00 + 3.00 = 10.00, (order 2, line 1) = 100.00, (order 2, line 2) = NULL (matching on order_id alone would give 22.00 / 22.00 / 100.00 / 100.00, on line_id alone would mix orders)',
       'rows=' || COALESCE((COUNT(*))::VARCHAR, 'NULL') || ' | ' ||
              'totals=' || COALESCE((LISTAGG(COALESCE(TOTAL_DISCOUNT::VARCHAR, '-'), ',') WITHIN GROUP (ORDER BY ORDER_ID, LINE_ID))::VARCHAR, 'NULL')
FROM IDENTIFIER($TGT_DT_ORDER_ITEM_DETAILS)
WHERE ORDER_ID BETWEEN $SC_KEY AND $SC_KEY + 999;

-- Result row: PASS only if exactly 1 assertion rows exist and all of them passed (an assertion that could not be evaluated is FAIL).
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC34', 'DT_ORDER_ITEM_DETAILS',
       IFF(COUNT(*) = 1 AND COUNT_IF(PASSED) = 1, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC34';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC34';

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
DELETE FROM RGR_CHECK WHERE SCENARIO_ID = 'TC34';

-- ######################################################################################################################
-- SCENARIO TC35
-- ######################################################################################################################
-- ======================================================================================================================
-- 1. SCENARIO ID AND DESCRIPTION
-- ======================================================================================================================
--    ID ............... TC35
--    Name ............. Duplicate target key
--    Category ......... Key integrity
--    Catalog result ... Validation fails
--    Applies when ..... ALWAYS   (smoke scenario)
--    Bound target ..... (configuration)

-- ======================================================================================================================
-- 2. TEST OBJECTIVE
-- ======================================================================================================================
--    Duplicate target key / duplicated target attribute: the engine must reject such a definition. Validated by BUILD (Python configuration validation), not by SQL.
--    This file keeps the scenario slot, reports NOT_RUN, and adds a clearly separate supplementary check that no deployed Dynamic Table holds a duplicated target key.

-- ======================================================================================================================
-- 3. REQUIRED ENVIRONMENT AND TARGET OBJECTS
-- ======================================================================================================================
--    NON-PRODUCTION ONLY: this script INSERTs, UPDATEs and DELETEs rows of the raw source tables (fixture rows only: keys SC_KEY+1 .. SC_KEY+999).
--    Nothing is created except two session-scoped TEMPORARY harness tables (RGR_CHECK, RGR_RESULT) in the current schema. No schema is created, no table is cloned.
--    Raw source tables in <SRC_DB>.<SRC_SCHEMA> (only the columns listed here are written, plus the audit columns
--    _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED):
--    Dynamic Tables in <TGT_DB>.<TGT_SCHEMA>, deployed from the shipped definition, initialised and not suspended:
--        DT_CHAIN_COUNTRIES, DT_CHAIN_CUSTOMERS, DT_CHAIN_CUSTOMER_PROFILE, DT_CHAIN_CUSTOMER_REPORT, DT_COUNTRIES, DT_CUSTOMERS, DT_CUSTOMER_TRANSACTIONS, DT_EMPLOYEES, DT_EMPLOYEE_HIERARCHY, DT_ORDERS, DT_ORDER_ITEMS, DT_ORDER_ITEM_DETAILS, DT_ORDER_ITEM_DISCOUNTS, DT_ORDER_SUMMARY, DT_PAYMENTS, DT_PRODUCTS, DT_PRODUCT_PRICE_HISTORY, DT_PRODUCT_TAGS, DT_REGIONS, DT_SHIPMENTS, DT_STORES, DT_TAGS
--    Role: INSERT / UPDATE / DELETE on the source tables, SELECT and OPERATE (ALTER ... REFRESH) on the Dynamic Tables, a current database + schema (USE SCHEMA) that
--    allows CREATE TEMPORARY TABLE.
--    LIMITATION: the catalog result is 'Validation fails'. A duplicated target attribute / target key in cdc_definition.csv is rejected by the engine's CONFIGURATION VALIDATION
--    (BUILD), which a SQL worksheet cannot exercise. This script therefore reports TC35 as NOT_RUN and never as PASS.
--    SUPPLEMENTARY (reported as TC35_SUPPLEMENTARY with its own PASS / FAIL, not the TC35 result): the target key is unique in EVERY deployed Dynamic Table.
--    All 22 Dynamic Tables of the shipped definition must be deployed for the supplementary check (a missing table makes the statement fail with an error).


-- ======================================================================================================================
-- 4. TEST DATA PREPARATION
-- ======================================================================================================================
-- No fixture rows: this scenario writes nothing to any source table.
DELETE FROM RGR_CHECK WHERE SCENARIO_ID IN ('TC35', 'TC35_SUPPLEMENTARY');
DELETE FROM RGR_RESULT WHERE SCENARIO_ID IN ('TC35', 'TC35_SUPPLEMENTARY');

-- ======================================================================================================================
-- 5. CDC OPERATIONS
-- ======================================================================================================================
-- (none: no source change)

-- ======================================================================================================================
-- 6. DYNAMIC TABLE REFRESH
-- ======================================================================================================================
-- (none: the supplementary check reads the deployed Dynamic Tables as they are)

-- ======================================================================================================================
-- 7. EXPECTED RESULT
-- ======================================================================================================================
-- TC35: NOT_RUN (cannot be evaluated in SQL: the validation happens in BUILD)
-- TC35_SUPPLEMENTARY: PASS when COUNT(key) = COUNT(DISTINCT key) in all 22 Dynamic Tables and at least one table holds data, FAIL otherwise

-- ======================================================================================================================
-- 8. SQL ASSERTIONS (PASS / FAIL)
-- ======================================================================================================================
-- 8a. TC35 itself: NOT_RUN by design. It is never PASS and RUN_ALL counts it separately.
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC35', '(configuration)', 'NOT_RUN',
       'Validation fails: a duplicated target attribute / target key in the definition is rejected',
       'Not executable in SQL: duplicated-attribute rejection is validated by BUILD (the engine configuration validation), not in a worksheet';

-- 8b. SUPPLEMENTARY: key uniqueness in every deployed Dynamic Table (a different statement from the TC35 result)
INSERT INTO RGR_CHECK (SCENARIO_ID, CHECK_NO, CHECK_NAME, PASSED, EXPECTED, ACTUAL)
SELECT 'TC35_SUPPLEMENTARY', 1, 'target key unique in every deployed Dynamic Table',
       COALESCE(COUNT(*) = 22 AND SUM(DUPLICATES) = 0 AND SUM(ROW_COUNT) > 0, FALSE),
       '22 tables checked, 0 duplicated keys in total, at least one row in total (an empty set of tables cannot pass)',
       COUNT(*)::VARCHAR || ' tables checked, duplicated keys = ' || COALESCE(SUM(DUPLICATES)::VARCHAR, 'NULL') || ', rows = ' || COALESCE(SUM(ROW_COUNT)::VARCHAR, 'NULL') ||
       ', tables with duplicates: ' || COALESCE(LISTAGG(IFF(DUPLICATES <> 0, DT, NULL), ',') WITHIN GROUP (ORDER BY DT), 'none')
FROM (
  SELECT 'DT_COUNTRIES' AS DT, COUNT(COUNTRY_ID) - COUNT(DISTINCT COUNTRY_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_COUNTRIES)
  UNION ALL
  SELECT 'DT_ORDER_ITEMS' AS DT, COUNT(SNF_KEY) - COUNT(DISTINCT SNF_KEY) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_ORDER_ITEMS)
  UNION ALL
  SELECT 'DT_PRODUCT_PRICE_HISTORY' AS DT, COUNT(SNF_KEY) - COUNT(DISTINCT SNF_KEY) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_PRODUCT_PRICE_HISTORY)
  UNION ALL
  SELECT 'DT_CHAIN_COUNTRIES' AS DT, COUNT(COUNTRY_ID) - COUNT(DISTINCT COUNTRY_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_CHAIN_COUNTRIES)
  UNION ALL
  SELECT 'DT_CHAIN_CUSTOMERS' AS DT, COUNT(CUSTOMER_ID) - COUNT(DISTINCT CUSTOMER_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_CHAIN_CUSTOMERS)
  UNION ALL
  SELECT 'DT_REGIONS' AS DT, COUNT(REGION_ID) - COUNT(DISTINCT REGION_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_REGIONS)
  UNION ALL
  SELECT 'DT_EMPLOYEES' AS DT, COUNT(EMPLOYEE_ID) - COUNT(DISTINCT EMPLOYEE_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_EMPLOYEES)
  UNION ALL
  SELECT 'DT_PRODUCTS' AS DT, COUNT(PRODUCT_ID) - COUNT(DISTINCT PRODUCT_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_PRODUCTS)
  UNION ALL
  SELECT 'DT_TAGS' AS DT, COUNT(TAG_ID) - COUNT(DISTINCT TAG_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_TAGS)
  UNION ALL
  SELECT 'DT_PAYMENTS' AS DT, COUNT(PAYMENT_ID) - COUNT(DISTINCT PAYMENT_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_PAYMENTS)
  UNION ALL
  SELECT 'DT_SHIPMENTS' AS DT, COUNT(SHIPMENT_ID) - COUNT(DISTINCT SHIPMENT_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_SHIPMENTS)
  UNION ALL
  SELECT 'DT_ORDER_ITEM_DISCOUNTS' AS DT, COUNT(DISCOUNT_ID) - COUNT(DISTINCT DISCOUNT_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_ORDER_ITEM_DISCOUNTS)
  UNION ALL
  SELECT 'DT_CUSTOMERS' AS DT, COUNT(CUSTOMER_ID) - COUNT(DISTINCT CUSTOMER_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_CUSTOMERS)
  UNION ALL
  SELECT 'DT_ORDER_ITEM_DETAILS' AS DT, COUNT(SNF_KEY) - COUNT(DISTINCT SNF_KEY) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_ORDER_ITEM_DETAILS)
  UNION ALL
  SELECT 'DT_EMPLOYEE_HIERARCHY' AS DT, COUNT(EMPLOYEE_ID) - COUNT(DISTINCT EMPLOYEE_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_EMPLOYEE_HIERARCHY)
  UNION ALL
  SELECT 'DT_PRODUCT_TAGS' AS DT, COUNT(SNF_KEY) - COUNT(DISTINCT SNF_KEY) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_PRODUCT_TAGS)
  UNION ALL
  SELECT 'DT_CHAIN_CUSTOMER_PROFILE' AS DT, COUNT(CUSTOMER_ID) - COUNT(DISTINCT CUSTOMER_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_CHAIN_CUSTOMER_PROFILE)
  UNION ALL
  SELECT 'DT_STORES' AS DT, COUNT(STORE_ID) - COUNT(DISTINCT STORE_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_STORES)
  UNION ALL
  SELECT 'DT_ORDERS' AS DT, COUNT(ORDER_ID) - COUNT(DISTINCT ORDER_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_ORDERS)
  UNION ALL
  SELECT 'DT_CUSTOMER_TRANSACTIONS' AS DT, COUNT(SNF_KEY) - COUNT(DISTINCT SNF_KEY) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_CUSTOMER_TRANSACTIONS)
  UNION ALL
  SELECT 'DT_CHAIN_CUSTOMER_REPORT' AS DT, COUNT(CUSTOMER_ID) - COUNT(DISTINCT CUSTOMER_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_CHAIN_CUSTOMER_REPORT)
  UNION ALL
  SELECT 'DT_ORDER_SUMMARY' AS DT, COUNT(ORDER_ID) - COUNT(DISTINCT ORDER_ID) AS DUPLICATES, COUNT(*) AS ROW_COUNT FROM IDENTIFIER($TGT_DT_ORDER_SUMMARY)
);

INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'TC35_SUPPLEMENTARY', 'ALL Dynamic Tables',
       IFF(COUNT(*) = 1 AND COUNT_IF(PASSED) = 1, 'PASS', 'FAIL'),
       COALESCE(LISTAGG(EXPECTED, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)'),
       COALESCE(LISTAGG(ACTUAL, ' | ') WITHIN GROUP (ORDER BY CHECK_NO), '(no checks recorded)')
FROM RGR_CHECK
WHERE SCENARIO_ID = 'TC35_SUPPLEMENTARY';

SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID IN ('TC35', 'TC35_SUPPLEMENTARY') ORDER BY SCENARIO_ID;

-- ======================================================================================================================
-- 9. CLEANUP OF ALL TEST FIXTURES
-- ======================================================================================================================
-- No fixtures and no temporary objects of this scenario exist: only its harness rows are removed.
DELETE FROM RGR_CHECK WHERE SCENARIO_ID IN ('TC35', 'TC35_SUPPLEMENTARY');

-- ######################################################################################################################
-- SCENARIO TC36
-- ######################################################################################################################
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

-- ======================================================================================================================
-- SUMMARY
-- ======================================================================================================================
-- ZZ_SUMMARY row: counts per result value over all result rows (35 scenarios + the TC35 supplementary row = 36 rows expected).
-- NOT_RUN and NOT_APPLICABLE are counted separately and are never folded into PASS.
INSERT INTO RGR_RESULT (SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL)
SELECT 'ZZ_SUMMARY', '(all)',
       CASE WHEN COUNT_IF(RESULT = 'FAIL') > 0 THEN 'FAILED'
            WHEN COUNT(*) <> 36 THEN 'INCOMPLETE'
            WHEN COUNT_IF(RESULT IN ('NOT_RUN', 'NOT_APPLICABLE')) > 0 THEN 'NO_FAILURES_BUT_NOT_ALL_PASSED'
            ELSE 'ALL_PASSED' END,
       '36 result rows, no FAIL, no NOT_RUN, no NOT_APPLICABLE',
       'PASS=' || COUNT_IF(RESULT = 'PASS') || ' FAIL=' || COUNT_IF(RESULT = 'FAIL') || ' NOT_RUN=' || COUNT_IF(RESULT = 'NOT_RUN') ||
       ' NOT_APPLICABLE=' || COUNT_IF(RESULT = 'NOT_APPLICABLE') || ' OTHER=' || COUNT_IF(RESULT NOT IN ('PASS', 'FAIL', 'NOT_RUN', 'NOT_APPLICABLE')) ||
       ' ROWS=' || COUNT(*)
FROM RGR_RESULT
WHERE SCENARIO_ID <> 'ZZ_SUMMARY';

SELECT COUNT_IF(RESULT = 'PASS') AS PASS_COUNT, COUNT_IF(RESULT = 'FAIL') AS FAIL_COUNT, COUNT_IF(RESULT = 'NOT_RUN') AS NOT_RUN_COUNT,
       COUNT_IF(RESULT = 'NOT_APPLICABLE') AS NOT_APPLICABLE_COUNT, COUNT(*) AS RESULT_ROWS
FROM RGR_RESULT
WHERE SCENARIO_ID <> 'ZZ_SUMMARY';

SELECT * FROM RGR_RESULT ORDER BY SCENARIO_ID;
