-- CDC test changes for the sample raw tables: inserts, updates and deletes.
-- Run once, after the data load and DEPLOY. Every change mimics Openflow:
--   insert: new row, both audit timestamps = now, _SNOWFLAKE_DELETED = FALSE
--   update: row changed in place, _SNOWFLAKE_UPDATED_AT = now
--   delete: row KEPT, _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = now  (never a physical DELETE)

USE ROLE SYSADMIN;
USE WAREHOUSE WH_DEVELOPER_XS;
USE SCHEMA ABC01_FIN_DEV."00_ELT_OPF";

SET ts = CURRENT_TIMESTAMP()::TIMESTAMP_NTZ;

-- ================================================================================================ INSERTS
-- late-arriving parent: customer 4 already points at country 99
INSERT INTO COUNTRIES ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
    SELECT 99, 'Germany', 'de', $ts, $ts, FALSE;

INSERT INTO CUSTOMERS ("customer_id", "customer_name", "customer_code", "country_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
    SELECT 5, 'erin green', 'C005', 1, $ts, $ts, FALSE;

-- a new order with two lines, one discount, a part payment and a shipment
INSERT INTO ORDERS ("order_id", "customer_id", "store_id", "employee_id", "order_timestamp", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
    SELECT 1005, 5, 1, 4, $ts, $ts, $ts, FALSE;

INSERT INTO ORDER_ITEMS ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
    SELECT 1005, 1, 1, 3, 10.00, $ts, $ts, FALSE
    UNION ALL SELECT 1005, 2, 3, 1, 99.99, $ts, $ts, FALSE;

INSERT INTO ORDER_ITEM_DISCOUNTS ("discount_id", "order_id", "line_id", "discount_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
    SELECT 4, 1005, 2, 9.99, $ts, $ts, FALSE;

INSERT INTO PAYMENTS ("payment_id", "order_id", "payment_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
    SELECT 3, 1005, 50.00, $ts, $ts, FALSE
    UNION ALL SELECT 4, 1001, 25.00, $ts, $ts, FALSE;      -- pays off order 1001

INSERT INTO SHIPMENTS ("shipment_id", "order_id", "shipment_date", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
    SELECT 4, 1005, $ts::DATE, $ts, $ts, FALSE;

INSERT INTO ONLINE_ORDERS ("order_id", "customer_id", "order_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
    SELECT 5003, 5, 65.00, $ts, $ts, FALSE;

INSERT INTO PRODUCT_PRICES ("product_id", "effective_date", "price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED)
    SELECT 1, '2026-10-01'::DATE, 13.99, $ts, $ts, FALSE;

-- ================================================================================================ UPDATES
UPDATE CUSTOMERS SET "customer_name" = 'Robert Jones', _SNOWFLAKE_UPDATED_AT = $ts WHERE "customer_id" = 2;
UPDATE REGIONS SET "region_name" = 'EMEA', _SNOWFLAKE_UPDATED_AT = $ts WHERE "region_id" = 2;
UPDATE EMPLOYEES SET "employee_name" = 'Benjamin Ortiz', _SNOWFLAKE_UPDATED_AT = $ts WHERE "employee_id" = 2;
UPDATE ORDER_ITEMS SET "quantity" = 4, _SNOWFLAKE_UPDATED_AT = $ts WHERE "order_id" = 1004 AND "line_id" = 1;

-- ================================================================================================ DELETES (flag only)
UPDATE CUSTOMERS SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = $ts WHERE "customer_id" = 3;
UPDATE ORDER_ITEM_DISCOUNTS SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = $ts WHERE "discount_id" = 2;
UPDATE SHIPMENTS SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = $ts WHERE "shipment_id" = 2;
UPDATE STORE_ORDERS SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = $ts WHERE "order_id" = 5002;
UPDATE PRODUCT_TAGS SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = $ts WHERE "product_id" = 1 AND "tag_id" = 2;
UPDATE TAGS SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = $ts WHERE "tag_id" = 3;
UPDATE PRODUCT_PRICES SET _SNOWFLAKE_DELETED = TRUE, _SNOWFLAKE_UPDATED_AT = $ts WHERE "product_id" = 2 AND "effective_date" = '2026-06-01';

-- ================================================================================================ REFRESH
-- each statement also refreshes the dynamic tables that table reads; together they cover all 22
USE SCHEMA ABC01_FIN_DEV."01_BRONZE_RAW2";
ALTER DYNAMIC TABLE DT_CHAIN_CUSTOMER_REPORT REFRESH;
ALTER DYNAMIC TABLE DT_ORDER_SUMMARY REFRESH;
ALTER DYNAMIC TABLE DT_ORDER_ITEM_DETAILS REFRESH;
ALTER DYNAMIC TABLE DT_CUSTOMER_TRANSACTIONS REFRESH;
ALTER DYNAMIC TABLE DT_PRODUCT_TAGS REFRESH;
ALTER DYNAMIC TABLE DT_PRODUCT_PRICE_HISTORY REFRESH;
ALTER DYNAMIC TABLE DT_EMPLOYEE_HIERARCHY REFRESH;

-- ================================================================================================ VERIFY
-- customer 4: COUNTRY_NAME Germany, code DE; customer 2: ROBERT JONES; customer 5 new; customer 3 SNF_DELETED_FLAG = TRUE
SELECT CUSTOMER_ID, CUSTOMER_NAME, COUNTRY_NAME, COUNTRY_CODE, SNF_CDC_STATUS, SNF_DELETED_FLAG FROM DT_CUSTOMERS ORDER BY CUSTOMER_ID;

-- 1001: paid 45, balance 0, PAID, 1 shipment. 1003: still live, customer columns blank.
-- 1004: quantity 4, total 100, UNPAID. 1005: total 129.99, paid 50, balance 79.99, PARTIALLY_PAID
SELECT ORDER_ID, CUSTOMER_NAME, TOTAL_QUANTITY, TOTAL_ORDER_AMOUNT, TOTAL_PAID, BALANCE_DUE, PAYMENT_STATUS, SHIPMENT_COUNT, LAST_SHIPMENT_DATE, ORDER_REFERENCE, SNF_DELETED_FLAG
FROM DT_ORDER_SUMMARY ORDER BY ORDER_ID;

-- order 1003: REGION_NAME EMEA
SELECT ORDER_ID, STORE_NAME, REGION_NAME, EMPLOYEE_NAME, SNF_CDC_STATUS FROM DT_ORDERS ORDER BY ORDER_ID;

-- 1001 line 1: TOTAL_DISCOUNT 2.00; 1005 line 2: 9.99
SELECT ORDER_ID, LINE_ID, QUANTITY, TOTAL_DISCOUNT FROM DT_ORDER_ITEM_DETAILS ORDER BY ORDER_ID, LINE_ID;

-- employees 3 and 4: MANAGER_NAME Benjamin Ortiz
SELECT EMPLOYEE_ID, EMPLOYEE_NAME, MANAGER_NAME, SENIOR_MANAGER_NAME FROM DT_EMPLOYEE_HIERARCHY ORDER BY EMPLOYEE_ID;

-- ONLINE 5003 new; STORE 5002 SNF_DELETED_FLAG = TRUE
SELECT SNF_KEY, CUSTOMER_NAME, STORE_NAME, ORDER_AMOUNT, SNF_CDC_STATUS, SNF_DELETED_FLAG FROM DT_CUSTOMER_TRANSACTIONS ORDER BY SNF_KEY;

-- product 1 / tag 2 flagged deleted; product 3 / tag 3 live with TAG_NAME blank
SELECT SNF_KEY, PRODUCT_NAME, TAG_NAME, SNF_DELETED_FLAG FROM DT_PRODUCT_TAGS ORDER BY SNF_KEY;

-- product 1: 2026-07-01 ends 2026-09-30 (HISTORICAL), 2026-10-01 is CURRENT; product 2: 2026-01-01 is CURRENT again
SELECT PRODUCT_ID, EFFECTIVE_DATE, PRICE, PRICE_END_DATE, PRICE_STATUS, SNF_DELETED_FLAG FROM DT_PRODUCT_PRICE_HISTORY ORDER BY PRODUCT_ID, EFFECTIVE_DATE;
