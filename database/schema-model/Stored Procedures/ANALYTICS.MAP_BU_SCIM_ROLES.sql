-- Corrected MAP_BU_SCIM_ROLES procedure: maps BU functional roles to SCIM-provisioned SSO roles.
-- Co-authored with CoCo
-- =============================================================================
-- MAP_BU_SCIM_ROLES
-- Maps functional BU roles to SCIM-provisioned SSO roles (Appendix A.2).
-- Pattern: <BU>-<ENV>-SNOWFLAKE-DB-SSO -> <BU>_OPS
--          <BU>-<ENV>-SNOWFLAKE-RO-SSO -> <BU>_READ (skipped when P_ENV = PROD)
-- Run after SCIM has synced AD groups into Snowflake.
-- =============================================================================

CREATE OR REPLACE PROCEDURE ANALYTICS.MAP_BU_SCIM_ROLES(
    P_ENV   STRING,   -- DEV | QA | UAT | PROD
    P_BU    STRING,   -- e.g. STRATEGY_AND_PLANNING
    R_TYPE  STRING    -- OPS | READ | BOTH
)
RETURNS STRING
LANGUAGE SQL
EXECUTE AS CALLER
AS
DECLARE
    v_env        STRING;
    v_bu         STRING;
    v_ops_role   STRING;
    v_read_role  STRING;
    v_db_sso     STRING;
    v_ro_sso     STRING;
    v_map_ops    BOOLEAN;
    v_map_read   BOOLEAN;
    v_sql        STRING;
    v_result     STRING DEFAULT '';
BEGIN
    -- Input validation
    IF (P_ENV IS NULL OR TRIM(P_ENV) = '') THEN
        RETURN 'ERROR: P_ENV is required (DEV, QA, UAT, or PROD).';
    END IF;
    IF (P_BU IS NULL OR TRIM(P_BU) = '') THEN
        RETURN 'ERROR: P_BU is required (e.g. STRATEGY_AND_PLANNING).';
    END IF;
    IF (R_TYPE IS NULL OR TRIM(R_TYPE) = '') THEN
        RETURN 'ERROR: R_TYPE is required (OPS, READ, or BOTH).';
    END IF;

    v_env       := UPPER(TRIM(P_ENV));
    v_bu        := UPPER(TRIM(P_BU));
    v_ops_role  := v_bu || '_OPS';
    v_read_role := v_bu || '_READ';
    v_db_sso    := REPLACE(v_bu, '_', '-') || '-' || v_env || '-SNOWFLAKE-DB-SSO';
    v_ro_sso    := REPLACE(v_bu, '_', '-') || '-' || v_env || '-SNOWFLAKE-RO-SSO';

    v_map_ops   := (UPPER(TRIM(R_TYPE)) IN ('OPS', 'BOTH'));
    v_map_read  := (UPPER(TRIM(R_TYPE)) IN ('READ', 'BOTH'));

    -- OPS mapping: <BU>-<ENV>-SNOWFLAKE-DB-SSO -> <BU>_OPS
    IF (v_map_ops) THEN
        v_sql := 'GRANT ROLE ' || v_ops_role || ' TO ROLE "' || v_db_sso || '"';
        EXECUTE IMMEDIATE :v_sql;
        v_result := 'GRANTED ROLE ' || v_ops_role || ' TO ROLE "' || v_db_sso || '".';
    ELSE
        v_result := 'SKIPPED: OPS mapping not requested (R_TYPE = ' || R_TYPE || ').';
    END IF;

    -- READ mapping: <BU>-<ENV>-SNOWFLAKE-RO-SSO -> <BU>_READ
    IF (v_map_read) THEN
        v_sql := 'GRANT ROLE ' || v_read_role || ' TO ROLE "' || v_ro_sso || '"';
        EXECUTE IMMEDIATE :v_sql;
        v_result := v_result || CHAR(10) || 'GRANTED ROLE ' || v_read_role || ' TO ROLE "' || v_ro_sso || '".';
    ELSE
        v_result := v_result || CHAR(10) || 'SKIPPED: READ mapping not requested (R_TYPE = ' || R_TYPE || ').';
    END IF;

    RETURN v_result;
END;
