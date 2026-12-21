-- ====================================================================================================
-- 03 - initial load
-- Every row: _SNOWFLAKE_INSERTED_AT = _SNOWFLAKE_UPDATED_AT = 2026-01-01 08:00:00, _SNOWFLAKE_DELETED = FALSE.
-- Deliberate edge cases: customer 4 points at country 99 (missing parent); customer 1's name has spaces / lower case;
-- employee 1 has no manager; order 1003 has no employee; order ids 5001/5002 exist in BOTH online_orders and store_orders.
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

INSERT INTO IX01_DEV."00_ELT_OPF".countries ("country_id", "country_name", "country_code", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1, 'United States', 'us', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, 'Canada', 'ca', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (3, 'United Kingdom', 'gb', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".customers ("customer_id", "customer_name", "customer_code", "country_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1, '  alice smith ', 'C001', 1, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, 'Bob Jones', 'C002', 2, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (3, 'Carol White', 'C003', 3, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (4, 'Dan Brown', 'C004', 99, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".regions ("region_id", "region_name", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1, 'North America', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, 'Europe', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".stores ("store_id", "store_name", "region_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1, 'Downtown', 1, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, 'Airport', 1, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (3, 'London Flagship', 2, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".employees ("employee_id", "employee_name", "manager_id", "store_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1, 'Ava Chen', NULL, 1, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, 'Ben Ortiz', 1, 1, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (3, 'Cara Lee', 2, 1, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (4, 'Dev Patel', 2, 2, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".orders ("order_id", "customer_id", "store_id", "employee_id", "order_timestamp", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1001, 1, 1, 3, '2026-01-05 10:15:00', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (1002, 2, 2, 4, '2026-01-06 11:30:00', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (1003, 3, 3, NULL, '2026-01-07 09:00:00', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (1004, 1, 1, 3, '2026-01-08 16:45:00', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".order_items ("order_id", "line_id", "product_id", "quantity", "unit_price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1001, 1, 1, 2, 10.00, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (1001, 2, 2, 1, 25.00, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (1002, 1, 1, 5, 10.00, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (1003, 1, 3, 1, 99.99, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (1004, 1, 2, 2, 25.00, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".order_item_discounts ("discount_id", "order_id", "line_id", "discount_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1, 1001, 1, 2.00, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, 1001, 1, 1.00, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (3, 1002, 1, 5.00, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".payments ("payment_id", "order_id", "payment_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1, 1001, 20.00, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, 1002, 50.00, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".shipments ("shipment_id", "order_id", "shipment_date", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1, 1001, '2026-01-07', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, 1001, '2026-01-08', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (3, 1002, '2026-01-09', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".products ("product_id", "product_name", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1, 'Widget', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, 'Gadget', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (3, 'Gizmo', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".tags ("tag_id", "tag_name", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1, 'new', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, 'sale', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (3, 'popular', '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".product_tags ("product_id", "tag_id", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1, 1, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (1, 2, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, 2, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (3, 3, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".online_orders ("order_id", "customer_id", "order_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (5001, 1, 120.00, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (5002, 2, 80.50, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".store_orders ("order_id", "store_id", "customer_id", "order_amount", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (5001, 1, 3, 40.00, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (5002, 2, 1, 15.25, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);

INSERT INTO IX01_DEV."00_ELT_OPF".product_prices ("product_id", "effective_date", "price", _SNOWFLAKE_INSERTED_AT, _SNOWFLAKE_UPDATED_AT, _SNOWFLAKE_DELETED) VALUES
    (1, '2026-01-01', 9.99, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (1, '2026-04-01', 11.99, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (1, '2026-07-01', 12.99, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, '2026-01-01', 24.99, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE),
    (2, '2026-06-01', 26.99, '2026-01-01 08:00:00', '2026-01-01 08:00:00', FALSE);
