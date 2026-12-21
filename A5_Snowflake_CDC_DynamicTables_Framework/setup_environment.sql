-- Environment setup aligned with config/cdc_config.csv:
--   SOURCE_DATABASE / TARGET_DATABASE = IX01_DEV
--   SOURCE_SCHEMA = "00_ELT_OPF"  (raw tables; also the framework schema: stage, control table, procedure)
--   TARGET_SCHEMA = "01_BRONZE_RAW2"  (generated Dynamic Tables)
--   WAREHOUSE = WH_DEVELOPER_XS
USE ROLE SYSADMIN;

CREATE WAREHOUSE IF NOT EXISTS WH_DEVELOPER_XS
    WAREHOUSE_SIZE = 'XSMALL'
    AUTO_SUSPEND   = 60
    AUTO_RESUME    = TRUE;

-- 2. Database and schemas
CREATE DATABASE IF NOT EXISTS IX01_DEV;
CREATE SCHEMA   IF NOT EXISTS IX01_DEV."00_ELT_OPF";        -- raw tables + stage + procedure
CREATE SCHEMA   IF NOT EXISTS IX01_DEV."01_BRONZE_RAW2";    -- generated Dynamic Tables
USE SCHEMA IX01_DEV."00_ELT_OPF";

-- 3. Internal stage for configuration, CTE and engine files
CREATE STAGE IF NOT EXISTS CDC_STAGE
    ENCRYPTION = (TYPE = 'SNOWFLAKE_SSE');

-- 4. Upload the package, keeping its folders: cdc_engine.py at the top, then config/ and custom_ctes/
--    (run from SnowSQL or the Snowflake CLI, with the working directory set to the cdc_framework_v4 folder)
PUT file://cdc_engine.py              @IX01_DEV."00_ELT_OPF".CDC_STAGE/             AUTO_COMPRESS=FALSE OVERWRITE=TRUE;
PUT file://config/cdc_config.csv      @IX01_DEV."00_ELT_OPF".CDC_STAGE/config/      AUTO_COMPRESS=FALSE OVERWRITE=TRUE;
PUT file://config/cdc_definition.csv  @IX01_DEV."00_ELT_OPF".CDC_STAGE/config/      AUTO_COMPRESS=FALSE OVERWRITE=TRUE;
PUT file://custom_ctes/*.sql          @IX01_DEV."00_ELT_OPF".CDC_STAGE/custom_ctes/ AUTO_COMPRESS=FALSE OVERWRITE=TRUE;
LIST @IX01_DEV."00_ELT_OPF".CDC_STAGE;

-- 5. The one stored procedure that runs BUILD and DEPLOY
CREATE OR REPLACE PROCEDURE RUN_CDC_ENGINE(ACTION VARCHAR, TARGET VARCHAR)
    RETURNS VARCHAR
    LANGUAGE PYTHON
    RUNTIME_VERSION = '3.11'
    PACKAGES = ('snowflake-snowpark-python')
    IMPORTS  = ('@IX01_DEV."00_ELT_OPF".CDC_STAGE/cdc_engine.py')
    HANDLER  = 'cdc_engine.run'
    EXECUTE AS CALLER;

-- 6. Grants for the framework role
GRANT USAGE ON WAREHOUSE WH_DEVELOPER_XS                       TO ROLE CDC_FRAMEWORK_ROLE;
GRANT USAGE ON DATABASE IX01_DEV                               TO ROLE CDC_FRAMEWORK_ROLE;
GRANT USAGE ON SCHEMA IX01_DEV."00_ELT_OPF"                    TO ROLE CDC_FRAMEWORK_ROLE;
GRANT READ, WRITE ON STAGE IX01_DEV."00_ELT_OPF".CDC_STAGE     TO ROLE CDC_FRAMEWORK_ROLE;
GRANT USAGE ON PROCEDURE IX01_DEV."00_ELT_OPF".RUN_CDC_ENGINE(VARCHAR, VARCHAR)
                                                               TO ROLE CDC_FRAMEWORK_ROLE;

-- Read the raw tables, create Dynamic Tables in the target schema
GRANT SELECT ON ALL TABLES IN SCHEMA IX01_DEV."00_ELT_OPF"     TO ROLE CDC_FRAMEWORK_ROLE;
GRANT USAGE  ON SCHEMA IX01_DEV."01_BRONZE_RAW2"               TO ROLE CDC_FRAMEWORK_ROLE;
GRANT CREATE DYNAMIC TABLE ON SCHEMA IX01_DEV."01_BRONZE_RAW2" TO ROLE CDC_FRAMEWORK_ROLE;

-- 7. Give the role to the developers or the release service user
GRANT ROLE CDC_FRAMEWORK_ROLE TO USER <release_user>;
