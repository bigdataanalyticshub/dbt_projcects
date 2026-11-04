-- =============================================================================
-- PROVISION_BU_READ_ACCESS
-- Grants USAGE + SELECT on one schema to <BU>_READ.
-- CONFID_DATA is confidential and is never granted.
-- Call once per schema. PROVISION_BU_READ_ACCESS_ALL_SCHEMAS accepts an
-- optional schema list; it does not discover schemas on its own.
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

    IF (NOT REGEXP_LIKE(v_read_role, '^[A-Z][A-Z0-9_]*$')
        OR NOT REGEXP_LIKE(v_db, '^[A-Z][A-Z0-9_]*$')
        OR NOT REGEXP_LIKE(v_schema, '^[A-Z][A-Z0-9_]*$')) THEN
        RETURN 'ERROR: P_BU, P_DATABASE, and P_SCHEMA must contain only letters, numbers, and underscores.';
    END IF;

    IF (v_schema IN ('CONFID_DATA', 'INFORMATION_SCHEMA')) THEN
        RETURN 'SKIPPED: ' || v_fqn_schema || ' is excluded. ' || v_read_role || ' was not granted access.';
    END IF;

    -- OPS role shell only — use PROVISION_BU_OPS_ACCESS for OPS grants
    v_sql := 'CREATE ROLE IF NOT EXISTS ' || v_ops_role;
    EXECUTE IMMEDIATE :v_sql;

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
END;
