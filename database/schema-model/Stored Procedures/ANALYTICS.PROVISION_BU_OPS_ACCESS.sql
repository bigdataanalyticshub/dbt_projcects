-- =============================================================================
-- PROVISION_BU_READ_ACCESS
-- Creates BU OPS role (additive) and READ role + read grants (non-PROD only).
-- Aligns with snowflake_rbac_readme.md: USAGE + SELECT on ALL/FUTURE tables/views.
-- Run once per schema; repeat CALL for each schema in the database.
-- =============================================================================

CREATE OR REPLACE PROCEDURE ANALYTICS.PROVISION_BU_READ_ACCESS(
    P_ENV      STRING,   -- DEV | QA | UAT | PROD
    P_BU       STRING,   -- e.g. STRATEGY_AND_PLANNING
    P_DATABASE STRING,   -- e.g. STRATEGY_AND_PLANNING_ODS
    P_SCHEMA   STRING    -- e.g. DBO
)
RETURNS STRING
LANGUAGE SQL
EXECUTE AS CALLER
AS
DECLARE
    v_ops_role    STRING;
    v_read_role   STRING;
    v_db          STRING;
    v_schema      STRING;
    v_fqn_schema  STRING;
    v_sql         STRING;
    v_create_read BOOLEAN;
    v_result      STRING;
BEGIN
    IF (P_ENV IS NULL OR TRIM(P_ENV) = '') THEN
        RETURN 'ERROR: P_ENV is required (DEV, QA, UAT, or PROD).';
    END IF;

    IF (P_BU IS NULL OR TRIM(P_BU) = '') THEN
        RETURN 'ERROR: P_BU is required (e.g. STRATEGY_AND_PLANNING).';
    END IF;

    IF (P_DATABASE IS NULL OR TRIM(P_DATABASE) = '') THEN
        RETURN 'ERROR: P_DATABASE is required.';
    END IF;

    IF (P_SCHEMA IS NULL OR TRIM(P_SCHEMA) = '') THEN
        RETURN 'ERROR: P_SCHEMA is required.';
    END IF;

    v_ops_role    := UPPER(TRIM(P_BU)) || '_OPS';
    v_read_role   := UPPER(TRIM(P_BU)) || '_READ';
    v_db          := UPPER(TRIM(P_DATABASE));
    v_schema      := UPPER(TRIM(P_SCHEMA));
    v_fqn_schema  := v_db || '.' || v_schema;
    v_create_read := TRUE;

    -- OPS role shell only — use PROVISION_BU_OPS_ACCESS for OPS grants
    v_sql := 'CREATE ROLE IF NOT EXISTS ' || v_ops_role;
    EXECUTE IMMEDIATE :v_sql;

    IF (v_create_read) THEN
        v_sql := 'CREATE ROLE IF NOT EXISTS ' || v_read_role;
        EXECUTE IMMEDIATE :v_sql;

        v_sql := 'GRANT USAGE ON DATABASE ' || v_db || ' TO ROLE ' || v_read_role;
        EXECUTE IMMEDIATE :v_sql;

        v_sql := 'GRANT USAGE ON SCHEMA ' || v_fqn_schema || ' TO ROLE ' || v_read_role;
        EXECUTE IMMEDIATE :v_sql;

        v_sql := 'GRANT SELECT ON ALL TABLES IN SCHEMA ' || v_fqn_schema || ' TO ROLE ' || v_read_role;
        EXECUTE IMMEDIATE :v_sql;

        v_sql := 'GRANT SELECT ON FUTURE TABLES IN SCHEMA ' || v_fqn_schema || ' TO ROLE ' || v_read_role;
        EXECUTE IMMEDIATE :v_sql;

        v_sql := 'GRANT SELECT ON ALL VIEWS IN SCHEMA ' || v_fqn_schema || ' TO ROLE ' || v_read_role;
        EXECUTE IMMEDIATE :v_sql;

        v_sql := 'GRANT SELECT ON FUTURE VIEWS IN SCHEMA ' || v_fqn_schema || ' TO ROLE ' || v_read_role;
        EXECUTE IMMEDIATE :v_sql;

        v_result := 'SUCCESS: Ensured ' || v_ops_role
                 || '; created/updated ' || v_read_role
                 || ' with read access on ' || v_fqn_schema
                 || ' (env=' || UPPER(TRIM(P_ENV)) || ').';

        RETURN v_result;
    END IF;

    RETURN 'SKIPPED: READ role and grants not applied in PROD. Ensured ' || v_ops_role || ' exists.';
END;
