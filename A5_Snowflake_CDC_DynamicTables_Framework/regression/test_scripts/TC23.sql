-- Regression script TC23 - see sections 1-9 below. NON-PRODUCTION ONLY. Static SQL, not executed by the author.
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
SET SRC_EMPLOYEES = $SRC_FQN || '.EMPLOYEES';
SET TGT_DT_EMPLOYEES = $TGT_FQN || '.DT_EMPLOYEES';
SET TGT_DT_EMPLOYEE_HIERARCHY = $TGT_FQN || '.DT_EMPLOYEE_HIERARCHY';

-- Session-scoped harness tables (TEMPORARY: they vanish with the session and are created in the current schema).
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_CHECK (
    SCENARIO_ID VARCHAR, CHECK_NO NUMBER, CHECK_NAME VARCHAR, PASSED BOOLEAN, EXPECTED VARCHAR, ACTUAL VARCHAR);
CREATE TEMPORARY TABLE IF NOT EXISTS RGR_RESULT (
    SCENARIO_ID VARCHAR, TARGET_TABLE VARCHAR, RESULT VARCHAR, EXPECTED VARCHAR, ACTUAL VARCHAR, RUN_AT TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP());
-- <<< COMMON-END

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

-- >>> DISPLAY-BEGIN (stripped in RUN_ALL.sql: it prints one summary at the end)
-- result of TC23 (captured in section 8 before the cleanup)
SELECT SCENARIO_ID, TARGET_TABLE, RESULT, EXPECTED, ACTUAL FROM RGR_RESULT WHERE SCENARIO_ID = 'TC23';
-- <<< DISPLAY-END
