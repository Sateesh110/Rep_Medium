-- ====================================================================================================
-- 01 - setup
-- The kit works in the schemas configured in config/cdc_config.csv: raw tables in IX01_DEV."00_ELT_OPF", dynamic tables in IX01_DEV."01_BRONZE_RAW2".
-- Only CREATE ... IF NOT EXISTS (a no-op for objects that exist). Scripts 02-06 are guarded so they cannot change a real table.
-- Use a development role. The warehouse must already exist (set WAREHOUSE in config/cdc_config.csv); create one first if needed.
-- ====================================================================================================

CREATE DATABASE IF NOT EXISTS IX01_DEV;
CREATE SCHEMA IF NOT EXISTS IX01_DEV."00_ELT_OPF";
CREATE SCHEMA IF NOT EXISTS IX01_DEV."01_BRONZE_RAW2";
-- CREATE WAREHOUSE IF NOT EXISTS WH_DEVELOPER_XS WAREHOUSE_SIZE = 'XSMALL' AUTO_SUSPEND = 60 AUTO_RESUME = TRUE INITIALLY_SUSPENDED = TRUE;
USE WAREHOUSE WH_DEVELOPER_XS;
