-- ====================================================================================================
-- 05 - CDC scenarios with expected results
-- Run the whole script in one worksheet (or statement by statement). It changes the RAW tables, refreshes the affected dynamic tables
-- and records an expected-vs-actual check per step in a session-scoped temporary table; the last query shows PASS / FAIL.
-- Event times are CURRENT_TIMESTAMP, so the checks compare values and statuses, not timestamps (except where noted).
-- Expected values are derived from the framework rules and have never been run: a FAIL is a finding to investigate, not proof of a bug in either side.
-- ====================================================================================================

-- SAFETY CHECK: stop unless all 16 raw tables below are the ones created by 02_raw_tables.sql (marker comment CDC_SAMPLE_KIT).
-- It protects real tables of the same name: nothing after this point runs if the check fails.
EXECUTE IMMEDIATE $$
DECLARE
  kit_tables NUMBER;
  not_kit EXCEPTION (-20002, 'STOP: a table in the source schema has a sample-kit name but was not created by 02_raw_tables.sql (marker comment missing). Nothing was changed.');
BEGIN
  kit_tables := (SELECT COUNT(*) FROM IX01_DEV.INFORMATION_SCHEMA.TABLES
                 WHERE TABLE_SCHEMA = '00_ELT_OPF' AND COMMENT = 'CDC_SAMPLE_KIT'
                   AND TABLE_NAME IN ('COUNTRIES', 'CUSTOMERS', 'REGIONS', 'STORES', 'EMPLOYEES', 'ORDERS', 'ORDER_ITEMS', 'ORDER_ITEM_DISCOUNTS', 'PAYMENTS', 'SHIPMENTS', 'PRODUCTS', 'TAGS', 'PRODUCT_TAGS', 'ONLINE_ORDERS', 'STORE_ORDERS', 'PRODUCT_PRICES'));
  IF (kit_tables <> 16) THEN
    RAISE not_kit;
  END IF;
  RETURN 'OK: all 16 raw tables are sample-kit tables';
END;
$$;

CREATE OR REPLACE TEMPORARY TABLE sample_results (
    seq NUMBER AUTOINCREMENT, scenario VARCHAR, step VARCHAR, expected VARCHAR, actual VARCHAR, result VARCHAR);


-- ------------------------------------------------------------------------------------------------
-- S0  Initial load: the first refresh must reproduce the raw tables. If a NATIVE table is empty, check refresh_mode / the create error; if only DT_010 (CUSTOM_INCREMENTAL) is empty, the first refresh does not backfill (open item 1 in cdc_framework.md section 9); stop and report it.
-- ------------------------------------------------------------------------------------------------
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEMS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEM_DETAILS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_EMPLOYEE_HIERARCHY REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_TAGS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMER_TRANSACTIONS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_PRICE_HISTORY REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_COUNTRIES REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_PROFILE REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_001 row count after the first refresh', '3', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_002 row count after the first refresh', '4', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMERS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_003 row count after the first refresh', '4', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDERS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_004 row count after the first refresh', '4', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_005 row count after the first refresh', '5', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEMS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_006 row count after the first refresh', '5', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEM_DETAILS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_007 row count after the first refresh', '4', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_EMPLOYEE_HIERARCHY), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_008 row count after the first refresh', '4', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_TAGS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_009 row count after the first refresh', '4', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMER_TRANSACTIONS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_010 row count after the first refresh', '5', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_PRICE_HISTORY), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_011 row count after the first refresh', '3', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_COUNTRIES), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_012 row count after the first refresh', '4', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMERS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_013 row count after the first refresh', '4', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_PROFILE), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_014 row count after the first refresh', '4', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_002 customer 1: name normalised, parent joined', 'ALICE SMITH|United States', COALESCE((SELECT COALESCE(CUSTOMER_NAME::VARCHAR, '<null>') || '|' || COALESCE(COUNTRY_NAME::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMERS WHERE CUSTOMER_ID = 1), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_002 customer 4: missing parent keeps the row live, enrichment empty', '<null>|FALSE', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMERS WHERE CUSTOMER_ID = 4), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_003 order 1001: chained lookups (customer->country, store->region, employee)', 'United States|Downtown|North America|Cara Lee', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(STORE_NAME::VARCHAR, '<null>') || '|' || COALESCE(REGION_NAME::VARCHAR, '<null>') || '|' || COALESCE(EMPLOYEE_NAME::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDERS WHERE ORDER_ID = 1001), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_004 order 1001: qty|amount|paid|balance|status|shipments|reference', '3|45.00|20.00|25.00|PARTIALLY_PAID|2|C001-1001', COALESCE((SELECT COALESCE(TOTAL_QUANTITY::VARCHAR, '<null>') || '|' || COALESCE(TOTAL_ORDER_AMOUNT::VARCHAR, '<null>') || '|' || COALESCE(TOTAL_PAID::VARCHAR, '<null>') || '|' || COALESCE(BALANCE_DUE::VARCHAR, '<null>') || '|' || COALESCE(PAYMENT_STATUS::VARCHAR, '<null>') || '|' || COALESCE(SHIPMENT_COUNT::VARCHAR, '<null>') || '|' || COALESCE(ORDER_REFERENCE::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY WHERE ORDER_ID = 1001), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_004 order 1003: no payment, no shipment', '99.99|<null>|UNPAID|<null>', COALESCE((SELECT COALESCE(TOTAL_ORDER_AMOUNT::VARCHAR, '<null>') || '|' || COALESCE(TOTAL_PAID::VARCHAR, '<null>') || '|' || COALESCE(PAYMENT_STATUS::VARCHAR, '<null>') || '|' || COALESCE(SHIPMENT_COUNT::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY WHERE ORDER_ID = 1003), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_005 composite key', '1001-1|20.00', COALESCE((SELECT COALESCE(SNF_KEY::VARCHAR, '<null>') || '|' || COALESCE(LINE_AMOUNT::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEMS WHERE ORDER_ID = 1001 AND LINE_ID = 1), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_006 discounts aggregated per order line (composite join)', '3.00', COALESCE((SELECT COALESCE(TOTAL_DISCOUNT::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEM_DETAILS WHERE ORDER_ID = 1001 AND LINE_ID = 1), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_007 employee 3: manager and senior manager (self-join)', 'Ben Ortiz|Ava Chen', COALESCE((SELECT COALESCE(MANAGER_NAME::VARCHAR, '<null>') || '|' || COALESCE(SENIOR_MANAGER_NAME::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_EMPLOYEE_HIERARCHY WHERE EMPLOYEE_ID = 3), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_007 employee 2: no senior manager', 'Ava Chen|<null>', COALESCE((SELECT COALESCE(MANAGER_NAME::VARCHAR, '<null>') || '|' || COALESCE(SENIOR_MANAGER_NAME::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_EMPLOYEE_HIERARCHY WHERE EMPLOYEE_ID = 2), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_008 many-to-many through the bridge', '1-1|Widget|new', COALESCE((SELECT COALESCE(SNF_KEY::VARCHAR, '<null>') || '|' || COALESCE(PRODUCT_NAME::VARCHAR, '<null>') || '|' || COALESCE(TAG_NAME::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_TAGS WHERE PRODUCT_ID = 1 AND TAG_ID = 1), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_009 two drivers, same order id, different keys', 'ONLINE-5001,ONLINE-5002,STORE-5001,STORE-5002', COALESCE((SELECT LISTAGG(SNF_KEY, ',') WITHIN GROUP (ORDER BY SNF_KEY) FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMER_TRANSACTIONS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_009 store order 5001 enriched from stores', 'Downtown', COALESCE((SELECT COALESCE(STORE_NAME::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMER_TRANSACTIONS WHERE SNF_KEY = 'STORE-5001'), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S0', 'DT_010 product 1: custom CTE end dates and durations', '2026-01-01>2026-03-31:89 ; 2026-04-01>2026-06-30:90 ; 2026-07-01>open:-', COALESCE((SELECT LISTAGG(EFFECTIVE_DATE::VARCHAR || '>' || COALESCE(PRICE_END_DATE::VARCHAR, 'open') || ':' || COALESCE(PRICE_DURATION_DAYS::VARCHAR, '-'), ' ; ') WITHIN GROUP (ORDER BY EFFECTIVE_DATE) FROM IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_PRICE_HISTORY WHERE PRODUCT_ID = 1 AND NOT SNF_DELETED_FLAG), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S1  Basic CDC on a single table (DT_001): insert, update, logical delete, restore
-- ------------------------------------------------------------------------------------------------
INSERT INTO IX01_DEV."00_ELT_OPF".countries ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT 4, 'Germany', 'de', CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, FALSE;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S1', 'a: INSERT (code upper-cased)', 'DE|INSERT|FALSE', COALESCE((SELECT COALESCE(COUNTRY_CODE::VARCHAR, '<null>') || '|' || COALESCE(SNF_CDC_STATUS::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES WHERE COUNTRY_ID = 4), '<no row>');
UPDATE IX01_DEV."00_ELT_OPF".countries SET "country_name" = 'Deutschland', _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "country_id" = 4;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S1', 'b: UPDATE applies the latest attributes', 'Deutschland|UPDATE|FALSE', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(SNF_CDC_STATUS::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES WHERE COUNTRY_ID = 4), '<no row>');
UPDATE IX01_DEV."00_ELT_OPF".countries SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "country_id" = 4;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S1', 'c: logical DELETE keeps the row and its attributes', 'Deutschland|DELETE|TRUE', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(SNF_CDC_STATUS::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES WHERE COUNTRY_ID = 4), '<no row>');
UPDATE IX01_DEV."00_ELT_OPF".countries SET _SNOWFLAKE_DELETED = FALSE, "country_name" = 'Germany', _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "country_id" = 4;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S1', 'd: restore makes the row active again', 'Germany|UPDATE|FALSE', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(SNF_CDC_STATUS::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES WHERE COUNTRY_ID = 4), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S2  Parent UPDATE refreshes the children, through a chain (country -> customer -> order); unrelated rows stay untouched
-- ------------------------------------------------------------------------------------------------
UPDATE IX01_DEV."00_ELT_OPF".countries SET "country_name" = 'United States of America', _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "country_id" = 1;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDERS REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S2', 'DT_002 customer 1 sees the new country name', 'United States of America|UPDATE', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(SNF_CDC_STATUS::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMERS WHERE CUSTOMER_ID = 1), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S2', 'DT_003 order 1001 sees it through the customer', 'United States of America', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDERS WHERE ORDER_ID = 1001), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S2', 'DT_002 customer 2 (Canada) was not rewritten: version still the initial load', '2026-01-01 08:00:00', COALESCE((SELECT TO_CHAR(SF_UPDATE_TIMESTAMP, 'YYYY-MM-DD HH24:MI:SS') FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMERS WHERE CUSTOMER_ID = 2), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S3  Late parent arrival: customer 4 pointed at country 99, which now arrives
-- ------------------------------------------------------------------------------------------------
INSERT INTO IX01_DEV."00_ELT_OPF".countries ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT 99, 'Atlantis', 'at', CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, FALSE;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMERS REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S3', 'enrichment populated, row stays live', 'Atlantis|UPDATE|FALSE', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(SNF_CDC_STATUS::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMERS WHERE CUSTOMER_ID = 4), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S4  Parent logical DELETE (policy KEEP_LIVE_BLANK_ENRICHMENT) and restore: region 2 -> store 3 -> order 1003
-- ------------------------------------------------------------------------------------------------
UPDATE IX01_DEV."00_ELT_OPF".regions SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "region_id" = 2;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDERS REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S4', 'a: enrichment cleared, order stays live', '<null>|FALSE', COALESCE((SELECT COALESCE(REGION_NAME::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDERS WHERE ORDER_ID = 1003), '<no row>');
UPDATE IX01_DEV."00_ELT_OPF".regions SET _SNOWFLAKE_DELETED = FALSE, _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "region_id" = 2;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDERS REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S4', 'b: parent restore refreshes the order', 'Europe|FALSE', COALESCE((SELECT COALESCE(REGION_NAME::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDERS WHERE ORDER_ID = 1003), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S5  Hard delete of a parent at the source: Openflow delivers it as _SNOWFLAKE_DELETED = TRUE on a row it keeps (store 2; two targets read it)
-- ------------------------------------------------------------------------------------------------
UPDATE IX01_DEV."00_ELT_OPF".stores SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "store_id" = 2;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMER_TRANSACTIONS REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S5', 'DT_003 order 1002: store name cleared, order live', '<null>|FALSE', COALESCE((SELECT COALESCE(STORE_NAME::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDERS WHERE ORDER_ID = 1002), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S5', 'DT_009 store order 5002: store name cleared', '<null>', COALESCE((SELECT COALESCE(STORE_NAME::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMER_TRANSACTIONS WHERE SNF_KEY = 'STORE-5002'), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S6  Hard delete of a child at the source (flagged): order line (1004, 1) is deleted; the row stays, flagged, with its attributes
-- ------------------------------------------------------------------------------------------------
UPDATE IX01_DEV."00_ELT_OPF".order_items SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "order_id" = 1004 AND "line_id" = 1;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEMS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S6', 'DT_005: the row is retained as deleted with its attributes', 'DELETE|TRUE|2', COALESCE((SELECT COALESCE(SNF_CDC_STATUS::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') || '|' || COALESCE(QUANTITY::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEMS WHERE SNF_KEY = '1004-1'), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S6', 'DT_004 order 1004: totals recalculated (no live line left), order not deleted', '<null>|FALSE', COALESCE((SELECT COALESCE(TOTAL_ORDER_AMOUNT::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY WHERE ORDER_ID = 1004), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S7  One-to-many aggregation: payments change an order's totals, never multiply it, never delete it
-- ------------------------------------------------------------------------------------------------
INSERT INTO IX01_DEV."00_ELT_OPF".payments ("payment_id", "order_id", "payment_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT 3, 1001, 25.00, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, FALSE;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S7', 'a: new payment -> PAID (status|balance|paid)', 'PAID|0.00|45.00', COALESCE((SELECT COALESCE(PAYMENT_STATUS::VARCHAR, '<null>') || '|' || COALESCE(BALANCE_DUE::VARCHAR, '<null>') || '|' || COALESCE(TOTAL_PAID::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY WHERE ORDER_ID = 1001), '<no row>');
UPDATE IX01_DEV."00_ELT_OPF".payments SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "payment_id" = 3;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S7', 'b: payment deleted -> total recalculated, order live', 'PARTIALLY_PAID|25.00|20.00|FALSE', COALESCE((SELECT COALESCE(PAYMENT_STATUS::VARCHAR, '<null>') || '|' || COALESCE(BALANCE_DUE::VARCHAR, '<null>') || '|' || COALESCE(TOTAL_PAID::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY WHERE ORDER_ID = 1001), '<no row>');
-- a duplicate raw row for payment 1 with a newer time (a replayed / re-sent CDC event): the latest record per key wins
INSERT INTO IX01_DEV."00_ELT_OPF".payments ("payment_id", "order_id", "payment_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT 1, 1001, 21.00, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, FALSE;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S7', 'c: duplicate source rows are deduplicated before the join (21.00, not 41.00)', 'PARTIALLY_PAID|24.00|21.00', COALESCE((SELECT COALESCE(PAYMENT_STATUS::VARCHAR, '<null>') || '|' || COALESCE(BALANCE_DUE::VARCHAR, '<null>') || '|' || COALESCE(TOTAL_PAID::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY WHERE ORDER_ID = 1001), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S8  Composite key change: order line (1001, 2) becomes (1001, 9). Openflow delivers the old row flagged deleted and a new row for the new key
-- ------------------------------------------------------------------------------------------------
UPDATE IX01_DEV."00_ELT_OPF".order_items SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "order_id" = 1001 AND "line_id" = 2;
INSERT INTO IX01_DEV."00_ELT_OPF".order_items ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT 1001, 9, 2, 1, 25.00, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, FALSE;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEMS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S8', 'DT_005 old key is marked deleted', 'DELETE|TRUE', COALESCE((SELECT COALESCE(SNF_CDC_STATUS::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEMS WHERE SNF_KEY = '1001-2'), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S8', 'DT_005 new key is active', 'FALSE|25.00', COALESCE((SELECT COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') || '|' || COALESCE(LINE_AMOUNT::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEMS WHERE SNF_KEY = '1001-9'), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S8', 'DT_004 order total is not double counted', '45.00', COALESCE((SELECT COALESCE(TOTAL_ORDER_AMOUNT::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY WHERE ORDER_ID = 1001), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S9  Self-join: a manager's name changes and refreshes every employee below
-- ------------------------------------------------------------------------------------------------
UPDATE IX01_DEV."00_ELT_OPF".employees SET "employee_name" = 'Benjamin Ortiz', _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "employee_id" = 2;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_EMPLOYEE_HIERARCHY REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S9', 'employee 3', 'Benjamin Ortiz|Ava Chen', COALESCE((SELECT COALESCE(MANAGER_NAME::VARCHAR, '<null>') || '|' || COALESCE(SENIOR_MANAGER_NAME::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_EMPLOYEE_HIERARCHY WHERE EMPLOYEE_ID = 3), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S9', 'employee 4', 'Benjamin Ortiz|Ava Chen', COALESCE((SELECT COALESCE(MANAGER_NAME::VARCHAR, '<null>') || '|' || COALESCE(SENIOR_MANAGER_NAME::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_EMPLOYEE_HIERARCHY WHERE EMPLOYEE_ID = 4), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S10  Many-to-many: a new product/tag link, then a tag renamed
-- ------------------------------------------------------------------------------------------------
INSERT INTO IX01_DEV."00_ELT_OPF".product_tags ("product_id", "tag_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT 2, 3, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, FALSE;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_TAGS REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S10', 'a: new link row at the product+tag grain', '2-3|Gadget|popular', COALESCE((SELECT COALESCE(SNF_KEY::VARCHAR, '<null>') || '|' || COALESCE(PRODUCT_NAME::VARCHAR, '<null>') || '|' || COALESCE(TAG_NAME::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_TAGS WHERE PRODUCT_ID = 2 AND TAG_ID = 3), '<no row>');
UPDATE IX01_DEV."00_ELT_OPF".tags SET "tag_name" = 'trending', _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "tag_id" = 3;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_TAGS REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S10', 'b: every link to that tag is refreshed', '2', COALESCE((SELECT COUNT(*)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_TAGS WHERE TAG_NAME = 'trending'), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S11  Independent drivers: the same order id in both sources stays two rows
-- ------------------------------------------------------------------------------------------------
INSERT INTO IX01_DEV."00_ELT_OPF".online_orders ("order_id", "customer_id", "order_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT 5003, 1, 10.00, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, FALSE;
INSERT INTO IX01_DEV."00_ELT_OPF".store_orders ("order_id", "store_id", "customer_id", "order_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT 5003, 1, 1, 20.00, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, FALSE;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMER_TRANSACTIONS REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S11', 'channel discriminator keeps the keys apart', 'ONLINE-5003,STORE-5003', COALESCE((SELECT LISTAGG(SNF_KEY, ',') WITHIN GROUP (ORDER BY SNF_KEY) FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMER_TRANSACTIONS WHERE ORDER_ID = 5003), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S12  Custom CTE with RECALCULATE_BY: a new price re-dates its neighbour; deleting it restores the old dates
-- ------------------------------------------------------------------------------------------------
INSERT INTO IX01_DEV."00_ELT_OPF".product_prices ("product_id", "effective_date", "price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT 1, '2026-05-01', 10.99, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, FALSE;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_PRICE_HISTORY REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S12', 'a: previous price now ends 2026-04-30 (29 days); new price ends 2026-06-30 (60 days)', '2026-01-01>2026-03-31:89 ; 2026-04-01>2026-04-30:29 ; 2026-05-01>2026-06-30:60 ; 2026-07-01>open:-', COALESCE((SELECT LISTAGG(EFFECTIVE_DATE::VARCHAR || '>' || COALESCE(PRICE_END_DATE::VARCHAR, 'open') || ':' || COALESCE(PRICE_DURATION_DAYS::VARCHAR, '-'), ' ; ') WITHIN GROUP (ORDER BY EFFECTIVE_DATE) FROM IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_PRICE_HISTORY WHERE PRODUCT_ID = 1 AND NOT SNF_DELETED_FLAG), '<no row>');
UPDATE IX01_DEV."00_ELT_OPF".product_prices SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "product_id" = 1 AND "effective_date" = '2026-05-01';
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_PRICE_HISTORY REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S12', 'b: price deleted -> neighbours recalculated back', '2026-01-01>2026-03-31:89 ; 2026-04-01>2026-06-30:90 ; 2026-07-01>open:-', COALESCE((SELECT LISTAGG(EFFECTIVE_DATE::VARCHAR || '>' || COALESCE(PRICE_END_DATE::VARCHAR, 'open') || ':' || COALESCE(PRICE_DURATION_DAYS::VARCHAR, '-'), ' ; ') WITHIN GROUP (ORDER BY EFFECTIVE_DATE) FROM IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_PRICE_HISTORY WHERE PRODUCT_ID = 1 AND NOT SNF_DELETED_FLAG), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S12', 'c: the deleted price is retained, flagged deleted', 'DELETE|TRUE', COALESCE((SELECT COALESCE(SNF_CDC_STATUS::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_PRICE_HISTORY WHERE SNF_KEY = '1-2026-05-01'), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S13  Stale event protection: an OLDER event for a key that is already deleted must not revive it
-- ------------------------------------------------------------------------------------------------
INSERT INTO IX01_DEV."00_ELT_OPF".countries ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT 5, 'Spain', 'es', CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ, FALSE;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES REFRESH;
UPDATE IX01_DEV."00_ELT_OPF".countries SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "country_id" = 5;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S13', 'a: deleted', 'Spain|DELETE|TRUE', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(SNF_CDC_STATUS::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES WHERE COUNTRY_ID = 5), '<no row>');
-- a replayed event with an event time ONE HOUR EARLIER than the delete (a second raw row for the same key)
INSERT INTO IX01_DEV."00_ELT_OPF".countries ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
SELECT 5, 'Spanien', 'xx', DATEADD(HOUR, -1, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ), DATEADD(HOUR, -1, CURRENT_TIMESTAMP()::TIMESTAMP_NTZ), FALSE;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S13', 'b: the late event is rejected, still deleted with the original attributes', 'Spain|DELETE|TRUE', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(SNF_CDC_STATUS::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES WHERE COUNTRY_ID = 5), '<no row>');


-- ------------------------------------------------------------------------------------------------
-- S14  Dynamic tables reading dynamic tables: DT_011/DT_012 -> DT_013 -> DT_014
-- ------------------------------------------------------------------------------------------------
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_COUNTRIES REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_PROFILE REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S14', 'a: the final table carries what the parents and the intermediate hold', 'ALICE SMITH|United States|ALICE SMITH (United States)', COALESCE((SELECT COALESCE(CUSTOMER_NAME::VARCHAR, '<null>') || '|' || COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(REPORT_LABEL::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT WHERE CUSTOMER_ID = 1), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S14', 'a: a customer whose country does not exist keeps the row, enrichment empty', 'DAN BROWN|<null>|DAN BROWN (unknown)', COALESCE((SELECT COALESCE(CUSTOMER_NAME::VARCHAR, '<null>') || '|' || COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(REPORT_LABEL::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT WHERE CUSTOMER_ID = 4), '<no row>');
UPDATE IX01_DEV."00_ELT_OPF".countries SET "country_name" = 'USA', _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "country_id" = 1;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_COUNTRIES REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_PROFILE REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S14', 'b: a change in a parent reaches the final table through the intermediate', 'USA|ALICE SMITH (USA)', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(REPORT_LABEL::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT WHERE CUSTOMER_ID = 1), '<no row>');
UPDATE IX01_DEV."00_ELT_OPF".countries SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "country_id" = 1;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_COUNTRIES REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_PROFILE REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S14', 'c: a deleted parent row blanks the enrichment down the chain, the customer stays live', '<null>|ALICE SMITH (unknown)|FALSE', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(REPORT_LABEL::VARCHAR, '<null>') || '|' || COALESCE(SNF_DELETED_FLAG::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT WHERE CUSTOMER_ID = 1), '<no row>');
UPDATE IX01_DEV."00_ELT_OPF".countries SET _SNOWFLAKE_DELETED = FALSE, "country_name" = 'United States', _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "country_id" = 1;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_COUNTRIES REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_PROFILE REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S14', 'd: restored', 'United States|ALICE SMITH (United States)', COALESCE((SELECT COALESCE(COUNTRY_NAME::VARCHAR, '<null>') || '|' || COALESCE(REPORT_LABEL::VARCHAR, '<null>') FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT WHERE CUSTOMER_ID = 1), '<no row>');
UPDATE IX01_DEV."00_ELT_OPF".customers SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "customer_id" = 3;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_COUNTRIES REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_PROFILE REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S14', 'e: a deleted customer is flagged in DT_012, DT_013 and DT_014', 'TRUE|TRUE|TRUE', COALESCE((SELECT (SELECT COALESCE(SNF_DELETED_FLAG, FALSE)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMERS WHERE CUSTOMER_ID = 3) || '|' || (SELECT COALESCE(SNF_DELETED_FLAG, FALSE)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_PROFILE WHERE CUSTOMER_ID = 3) || '|' || (SELECT COALESCE(SNF_DELETED_FLAG, FALSE)::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT WHERE CUSTOMER_ID = 3)), '<no row>');
UPDATE IX01_DEV."00_ELT_OPF".customers SET _SNOWFLAKE_DELETED = FALSE, _SNOWFLAKE_UPDATED_AT = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ
WHERE "customer_id" = 3;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_COUNTRIES REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_PROFILE REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT REFRESH;


-- ------------------------------------------------------------------------------------------------
-- S15  Repeated refresh: no duplicate rows, nothing changes
-- ------------------------------------------------------------------------------------------------
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEMS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEM_DETAILS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_EMPLOYEE_HIERARCHY REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_TAGS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMER_TRANSACTIONS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_PRICE_HISTORY REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_COUNTRIES REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_PROFILE REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEMS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEM_DETAILS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_EMPLOYEE_HIERARCHY REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_TAGS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMER_TRANSACTIONS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_PRICE_HISTORY REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_COUNTRIES REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMERS REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_PROFILE REFRESH;
ALTER DYNAMIC TABLE IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT REFRESH;
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_001: one row per COUNTRY_ID after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT COUNTRY_ID))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_COUNTRIES), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_002: one row per CUSTOMER_ID after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT CUSTOMER_ID))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMERS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_003: one row per ORDER_ID after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT ORDER_ID))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDERS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_004: one row per ORDER_ID after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT ORDER_ID))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_SUMMARY), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_005: one row per SNF_KEY after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT SNF_KEY))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEMS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_006: one row per SNF_KEY after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT SNF_KEY))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_ORDER_ITEM_DETAILS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_007: one row per EMPLOYEE_ID after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT EMPLOYEE_ID))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_EMPLOYEE_HIERARCHY), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_008: one row per SNF_KEY after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT SNF_KEY))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_TAGS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_009: one row per SNF_KEY after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT SNF_KEY))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CUSTOMER_TRANSACTIONS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_010: one row per SNF_KEY after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT SNF_KEY))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_PRODUCT_PRICE_HISTORY), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_011: one row per COUNTRY_ID after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT COUNTRY_ID))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_COUNTRIES), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_012: one row per CUSTOMER_ID after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT CUSTOMER_ID))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMERS), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_013: one row per CUSTOMER_ID after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT CUSTOMER_ID))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_PROFILE), '<no row>');
INSERT INTO sample_results (scenario, step, expected, actual)
SELECT 'S15', 'DT_014: one row per CUSTOMER_ID after repeated refreshes', 'true', COALESCE((SELECT (COUNT(*) = COUNT(DISTINCT CUSTOMER_ID))::VARCHAR FROM IX01_DEV."01_BRONZE_RAW2".DT_CHAIN_CUSTOMER_REPORT), '<no row>');


-- ----------------------------------------------------------------------------------------------------
-- Results
-- ----------------------------------------------------------------------------------------------------
UPDATE sample_results SET result = IFF(expected = actual, 'PASS', 'FAIL');
SELECT result, COUNT(*) AS checks FROM sample_results GROUP BY result ORDER BY result;
SELECT seq, scenario, step, expected, actual, result FROM sample_results ORDER BY seq;
-- Failures only:
-- SELECT * FROM sample_results WHERE result = 'FAIL' ORDER BY seq;
