-- =============================================================================
-- PROVISION_BU_OPS_ACCESS
-- Grants deployment / DML privileges on one schema to <BU>_OPS.
-- CONFID_DATA is confidential and is never granted.
-- Call once per schema. PROVISION_BU_OPS_ACCESS_ALL_SCHEMAS accepts an
-- optional schema list; it does not discover schemas on its own.
-- =============================================================================

CREATE OR REPLACE PROCEDURE ANALYTICS.PROVISION_BU_OPS_ACCESS(
    P_ENV       STRING,   -- DEV | QA | UAT | PROD (informational; OPS runs in all envs)
    P_BU        STRING,   -- e.g. STRATEGY_AND_PLANNING
    P_DATABASE  STRING,   -- e.g. STRATEGY_AND_PLANNING_ODS
    P_SCHEMA    STRING,   -- e.g. DBO
    P_WAREHOUSE STRING DEFAULT NULL  -- e.g. WH_TAG_S; skip warehouse grant when NULL
)
RETURNS STRING
LANGUAGE SQL
EXECUTE AS CALLER
AS
DECLARE
    v_ops_role    STRING;
    v_db          STRING;
    v_schema      STRING;
    v_fqn_schema  STRING;
    v_warehouse   STRING;
    v_sql         STRING;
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
    v_db          := UPPER(TRIM(P_DATABASE));
    v_schema      := UPPER(TRIM(P_SCHEMA));
    v_fqn_schema  := v_db || '.' || v_schema;
    v_warehouse   := IFF(P_WAREHOUSE IS NULL OR TRIM(P_WAREHOUSE) = '', NULL, UPPER(TRIM(P_WAREHOUSE)));

    IF (NOT REGEXP_LIKE(v_ops_role, '^[A-Z][A-Z0-9_]*$')
        OR NOT REGEXP_LIKE(v_db, '^[A-Z][A-Z0-9_]*$')
        OR NOT REGEXP_LIKE(v_schema, '^[A-Z][A-Z0-9_]*$')
        OR (v_warehouse IS NOT NULL AND NOT REGEXP_LIKE(v_warehouse, '^[A-Z][A-Z0-9_]*$'))) THEN
        RETURN 'ERROR: P_BU, P_DATABASE, P_SCHEMA, and P_WAREHOUSE must contain only letters, numbers, and underscores.';
    END IF;

    IF (v_schema IN ('CONFID_DATA', 'INFORMATION_SCHEMA')) THEN
        RETURN 'SKIPPED: ' || v_fqn_schema || ' is excluded. ' || v_ops_role || ' was not granted access.';
    END IF;

    v_sql := 'CREATE ROLE IF NOT EXISTS ' || v_ops_role;
    EXECUTE IMMEDIATE :v_sql;

    v_sql := 'GRANT USAGE ON DATABASE ' || v_db || ' TO ROLE ' || v_ops_role;
    EXECUTE IMMEDIATE :v_sql;

    IF (v_warehouse IS NOT NULL) THEN
        v_sql := 'GRANT USAGE ON WAREHOUSE ' || v_warehouse || ' TO ROLE ' || v_ops_role;
        EXECUTE IMMEDIATE :v_sql;
    END IF;

    v_sql := 'GRANT USAGE, CREATE TABLE, CREATE VIEW, CREATE STAGE, CREATE FILE FORMAT, '
          || 'CREATE SEQUENCE, CREATE FUNCTION, CREATE PROCEDURE '
          || 'ON SCHEMA ' || v_fqn_schema || ' TO ROLE ' || v_ops_role;
    EXECUTE IMMEDIATE :v_sql;

    v_sql := 'GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES '
          || 'ON ALL TABLES IN SCHEMA ' || v_fqn_schema || ' TO ROLE ' || v_ops_role;
    EXECUTE IMMEDIATE :v_sql;

    v_sql := 'GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES '
          || 'ON FUTURE TABLES IN SCHEMA ' || v_fqn_schema || ' TO ROLE ' || v_ops_role;
    EXECUTE IMMEDIATE :v_sql;

    v_sql := 'GRANT SELECT, REFERENCES ON ALL VIEWS IN SCHEMA ' || v_fqn_schema || ' TO ROLE ' || v_ops_role;
    EXECUTE IMMEDIATE :v_sql;

    v_sql := 'GRANT SELECT, REFERENCES ON FUTURE VIEWS IN SCHEMA ' || v_fqn_schema || ' TO ROLE ' || v_ops_role;
    EXECUTE IMMEDIATE :v_sql;

    v_sql := 'GRANT MANAGE GRANTS ON ACCOUNT TO ROLE ' || v_ops_role;
    EXECUTE IMMEDIATE :v_sql;

    RETURN 'SUCCESS: Ensured ' || v_ops_role
        || ' with OPS access on ' || v_fqn_schema
        || IFF(v_warehouse IS NOT NULL, '; warehouse=' || v_warehouse, '')
        || ' (env=' || UPPER(TRIM(P_ENV)) || ').';
END;
