-- Regression script TC26 - see sections 1-9 below. NON-PRODUCTION ONLY. Static SQL, not executed by the author.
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
SET SRC_PRODUCTS = $SRC_FQN || '.PRODUCTS';
SET SRC_PRODUCT_TAGS = $SRC_FQN || '.PRODUCT_TAGS';
SET SRC_TAGS = $SRC_FQN || '.TAGS';
SET TGT_DT_PRODUCTS = $TGT_FQN || '.DT_PRODUCTS';
SET TGT_DT_PRODUCT_TAGS = $TGT_FQN || '.DT_PRODUCT_TAGS';
SET TGT_DT_TAGS = $TGT_FQN || '.DT_TAGS';

-- Session-scoped harness tables (TEMPORARY: they vanish with the session and are created in the current schema).
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_CHECK (
    SCENARIO_ID VARCHAR, CHECK_NO NUMBER, CHECK_NAME VARCHAR, PASSED BOOLEAN, EXPECTED VARCHAR, ACTUAL VARCHAR);
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_RESULT (
    SCENARIO_ID VARCHAR, TARGET_TABLE VARCHAR, RESULT VARCHAR, EXPECTED VARCHAR, ACTUAL VARCHAR, RUN_AT TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP());
-- <<< COMMON-END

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

-- >>> DISPLAY-BEGIN (stripped in RUN_ALL.sql: it prints one summary at the end)
-- result of TC26 (captured in section 8 before the cleanup)
SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC26';
-- <<< DISPLAY-END
