-- Regression script TC35 - see sections 1-9 below. NON-PRODUCTION ONLY. Static SQL, not executed by the author.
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
-- <<< COMMON-END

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

-- >>> DISPLAY-BEGIN (stripped in RUN_ALL.sql: it prints one summary at the end)
-- results of TC35 and its supplementary check (captured in section 8)
SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID IN ('TC35', 'TC35_SUPPLEMENTARY') ORDER BY SCENARIO_ID;
-- <<< DISPLAY-END
