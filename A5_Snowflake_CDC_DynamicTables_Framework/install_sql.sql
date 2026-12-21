

USE SCHEMA IX01_DEV."00_ELT_OPF";


CREATE TABLE IF NOT EXISTS CDC_RUN_HISTORY (
    RUN_ID VARCHAR, BUILD_ID VARCHAR, ACTION VARCHAR, TARGET VARCHAR, EVENT VARCHAR, STATUS VARCHAR, ENVIRONMENT VARCHAR, EXECUTOR VARCHAR,
    RECORDED_AT TIMESTAMP_NTZ, INPUT_DIGEST VARCHAR, SQL_DIGEST VARCHAR, DETAILS VARIANT);


--   CALL RUN_CDC_ENGINE('BUILD',  'ALL');            CALL RUN_CDC_ENGINE('DEPLOY', 'ALL');
--   CALL RUN_CDC_ENGINE('BUILD',  '<TARGET_NAME>');  CALL RUN_CDC_ENGINE('DEPLOY', '<TARGET_NAME>');
--   optional third argument: a BUILD_ID, to deploy a specific build instead of the latest valid PASS build covering the requested scope.




CREATE OR REPLACE PROCEDURE RUN_CDC_ENGINE(
    ACTION      VARCHAR,
    TARGET      VARCHAR DEFAULT 'ALL',
    BUILD_ID    VARCHAR DEFAULT NULL)
  RETURNS VARIANT
  LANGUAGE PYTHON
  RUNTIME_VERSION = '3.11'
  ARTIFACT_REPOSITORY = snowflake.snowpark.pypi_shared_repository
  PACKAGES = ('snowflake-snowpark-python')
  IMPORTS = ('@IX00_ELT.RUNTIME_PY_UTIL.STG_PYTHON_LIB/py2_cdc_dt_framework/v5/cdc_engine.py')
  HANDLER = 'run'
  EXECUTE AS CALLER
  AS
$$
import hashlib
import cdc_engine

STAGE_PATH = '@IX00_ELT.RUNTIME_PY_UTIL.STG_PYTHON_LIB/py2_cdc_dt_framework/v5'
FRAMEWORK_SCHEMA = 'IX01_DEV."00_ELT_OPF"'
ALLOWED_ENV = {'source': 'IX01_DEV."00_ELT_OPF"', 'target': 'IX01_DEV."01_BRONZE_RAW2"'}
ENGINE_SHA256 = 'ce25ad7a8f620d1244d1535b4917e1ef2d00fc55d0b58613b8e11'


def run(session, action, target, build_id):
    text = open(cdc_engine.__file__, encoding='utf-8').read().replace('\r\n', '\n')
    if hashlib.sha256(text.encode('utf-8')).hexdigest() != ENGINE_SHA256:
        return {'status': 'BLOCKED', 'blockers': [{'code': 'CAPABILITY', 'severity': 'BLOCKER',
                'message': 'cdc_engine.py does not match the digest pinned in this procedure; re-install the approved release'}]}
    return cdc_engine.run_cdc_engine(session, action, target, build_id, stage_path=STAGE_PATH, framework_schema=FRAMEWORK_SCHEMA, protected=True,
                                     engine_sha256=ENGINE_SHA256, allowed_env=ALLOWED_ENV)
$$;




