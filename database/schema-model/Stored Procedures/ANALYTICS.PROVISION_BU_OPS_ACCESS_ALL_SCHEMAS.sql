-- =============================================================================
-- PROVISION_BU_OPS_ACCESS_ALL_SCHEMAS
-- Always migrates <BU>_OPS onto the SCIM SSO role:
--   GRANT ROLE <BU>_OPS TO ROLE "<BU>-<ENV>-SNOWFLAKE-DB-SSO"
-- Object grants run only when P_DATABASE is passed, and only for schemas named
-- in P_ADDITIONAL_SCHEMAS. The procedure does not scan the database.
-- CONFID_DATA is confidential. When P_DATABASE is passed, existing OPS grants
-- on that schema are removed and it is never granted again.
--
-- The previous 4-argument overload granted every schema. Drop it so an old
-- call cannot keep matching that overload.
-- =============================================================================

DROP PROCEDURE IF EXISTS ANALYTICS.PROVISION_BU_OPS_ACCESS_ALL_SCHEMAS(STRING, STRING, STRING, STRING);

CREATE OR REPLACE PROCEDURE ANALYTICS.PROVISION_BU_OPS_ACCESS_ALL_SCHEMAS(
    P_ENV                 STRING,                 -- DEV | QA | UAT | PROD
    P_BU                  STRING,                 -- e.g. STRATEGY_AND_PLANNING
    P_DATABASE            STRING DEFAULT NULL,    -- omit to migrate the role only
    P_WAREHOUSE           STRING DEFAULT NULL,    -- optional; used only with schema grants
    P_ADDITIONAL_SCHEMAS  STRING DEFAULT NULL     -- comma-separated schemas, e.g. 'DBO,STAGING'
)
RETURNS STRING
LANGUAGE SQL
EXECUTE AS CALLER
AS
DECLARE
    v_env          STRING;
    v_bu           STRING;
    v_ops_role     STRING;
    v_db_sso       STRING;
    v_db           STRING;
    v_warehouse    STRING;
    v_schema_list  STRING;
    v_schema       STRING;
    v_idx          NUMBER;
    v_parts        NUMBER;
    v_sql          STRING;
    v_query        STRING;
    v_rs           RESULTSET;
    v_conf_count   NUMBER;
    v_msg          STRING;
    v_summary      STRING DEFAULT '';
    v_grant_count  NUMBER DEFAULT 0;
    v_skip_count   NUMBER DEFAULT 0;
BEGIN
    IF (P_ENV IS NULL OR TRIM(P_ENV) = '') THEN
        RETURN 'ERROR: P_ENV is required (DEV, QA, UAT, or PROD).';
    END IF;

    IF (P_BU IS NULL OR TRIM(P_BU) = '') THEN
        RETURN 'ERROR: P_BU is required (e.g. STRATEGY_AND_PLANNING).';
    END IF;

    v_env := UPPER(TRIM(P_ENV));
    v_bu  := UPPER(TRIM(P_BU));

    IF (v_env NOT IN ('DEV', 'QA', 'UAT', 'PROD')) THEN
        RETURN 'ERROR: P_ENV must be DEV, QA, UAT, or PROD.';
    END IF;

    IF (NOT REGEXP_LIKE(v_bu, '^[A-Z][A-Z0-9_]*$')) THEN
        RETURN 'ERROR: P_BU must contain only letters, numbers, and underscores.';
    END IF;

    v_ops_role := v_bu || '_OPS';
    v_db_sso   := REPLACE(v_bu, '_', '-') || '-' || v_env || '-SNOWFLAKE-DB-SSO';
    v_db       := IFF(P_DATABASE IS NULL OR TRIM(P_DATABASE) = '', NULL, UPPER(TRIM(P_DATABASE)));
    v_warehouse := IFF(P_WAREHOUSE IS NULL OR TRIM(P_WAREHOUSE) = '', NULL, UPPER(TRIM(P_WAREHOUSE)));
    v_schema_list := IFF(P_ADDITIONAL_SCHEMAS IS NULL OR TRIM(P_ADDITIONAL_SCHEMAS) = '', NULL, P_ADDITIONAL_SCHEMAS);

    IF (v_db IS NOT NULL AND NOT REGEXP_LIKE(v_db, '^[A-Z][A-Z0-9_]*$')) THEN
        RETURN 'ERROR: P_DATABASE must contain only letters, numbers, and underscores.';
    END IF;

    IF (v_warehouse IS NOT NULL AND NOT REGEXP_LIKE(v_warehouse, '^[A-Z][A-Z0-9_]*$')) THEN
        RETURN 'ERROR: P_WAREHOUSE must contain only letters, numbers, and underscores.';
    END IF;

    -- Role migration. Users in the Azure AD group inherit <BU>_OPS through this grant.
    v_sql := 'CREATE ROLE IF NOT EXISTS ' || v_ops_role;
    EXECUTE IMMEDIATE :v_sql;

    v_sql := 'GRANT ROLE ' || v_ops_role || ' TO ROLE "' || v_db_sso || '"';
    EXECUTE IMMEDIATE :v_sql;

    v_summary := 'MIGRATED: Granted ' || v_ops_role || ' to SSO role "' || v_db_sso || '".' || CHAR(10);

    IF (v_db IS NULL) THEN
        IF (v_schema_list IS NOT NULL) THEN
            RETURN v_summary
                || 'ERROR: P_ADDITIONAL_SCHEMAS was passed without P_DATABASE. No schema grants were applied.';
        END IF;

        RETURN v_summary
            || 'OBJECT GRANTS: skipped because no database was passed.';
    END IF;

    -- Remove confidential access even when no replacement schemas are requested.
    v_query := 'SELECT COUNT(*) AS CNT FROM ' || v_db || '.INFORMATION_SCHEMA.SCHEMATA '
            || 'WHERE SCHEMA_NAME = ''CONFID_DATA''';
    v_rs := (EXECUTE IMMEDIATE :v_query);
    LET c_conf CURSOR FOR v_rs;
    OPEN c_conf;
    FETCH c_conf INTO v_conf_count;
    CLOSE c_conf;

    IF (v_conf_count > 0) THEN
        v_sql := 'REVOKE USAGE, CREATE TABLE, CREATE VIEW, CREATE STAGE, CREATE FILE FORMAT, '
              || 'CREATE SEQUENCE, CREATE FUNCTION, CREATE PROCEDURE '
              || 'ON SCHEMA ' || v_db || '.CONFID_DATA FROM ROLE ' || v_ops_role;
        BEGIN
            EXECUTE IMMEDIATE :v_sql;
        EXCEPTION
            WHEN OTHER THEN
                v_msg := 'schema privileges already absent';
        END;

        v_sql := 'REVOKE SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES '
              || 'ON ALL TABLES IN SCHEMA ' || v_db || '.CONFID_DATA FROM ROLE ' || v_ops_role;
        BEGIN
            EXECUTE IMMEDIATE :v_sql;
        EXCEPTION
            WHEN OTHER THEN
                v_msg := 'table privileges already absent';
        END;

        v_sql := 'REVOKE SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES '
              || 'ON FUTURE TABLES IN SCHEMA ' || v_db || '.CONFID_DATA FROM ROLE ' || v_ops_role;
        BEGIN
            EXECUTE IMMEDIATE :v_sql;
        EXCEPTION
            WHEN OTHER THEN
                v_msg := 'future table privileges already absent';
        END;

        v_sql := 'REVOKE SELECT, REFERENCES ON ALL VIEWS IN SCHEMA ' || v_db
              || '.CONFID_DATA FROM ROLE ' || v_ops_role;
        BEGIN
            EXECUTE IMMEDIATE :v_sql;
        EXCEPTION
            WHEN OTHER THEN
                v_msg := 'view privileges already absent';
        END;

        v_sql := 'REVOKE SELECT, REFERENCES ON FUTURE VIEWS IN SCHEMA ' || v_db
              || '.CONFID_DATA FROM ROLE ' || v_ops_role;
        BEGIN
            EXECUTE IMMEDIATE :v_sql;
        EXCEPTION
            WHEN OTHER THEN
                v_msg := 'future view privileges already absent';
        END;

        v_summary := v_summary
            || 'CONFID_DATA: removed ' || v_ops_role || ' grants on ' || v_db || '.CONFID_DATA.' || CHAR(10);
    END IF;

    IF (v_schema_list IS NULL) THEN
        RETURN v_summary
            || 'OBJECT GRANTS: database ' || v_db
            || ' was passed without P_ADDITIONAL_SCHEMAS. No schema was granted.';
    END IF;

    v_parts := REGEXP_COUNT(v_schema_list, ',') + 1;
    v_idx := 1;

    WHILE (v_idx <= v_parts) DO
        v_schema := UPPER(TRIM(SPLIT_PART(v_schema_list, ',', v_idx)));

        IF (v_schema = '') THEN
            v_skip_count := v_skip_count + 1;
            v_summary := v_summary || 'SKIPPED blank schema entry.' || CHAR(10);
        ELSEIF (v_schema IN ('CONFID_DATA', 'INFORMATION_SCHEMA')) THEN
            v_skip_count := v_skip_count + 1;
            v_summary := v_summary || 'SKIPPED ' || v_schema || ': excluded from ' || v_ops_role || '.' || CHAR(10);
        ELSEIF (NOT REGEXP_LIKE(v_schema, '^[A-Z][A-Z0-9_]*$')) THEN
            v_skip_count := v_skip_count + 1;
            v_summary := v_summary || 'SKIPPED ' || v_schema || ': invalid schema name.' || CHAR(10);
        ELSE
            CALL PROVISION_BU_OPS_ACCESS(:P_ENV, :P_BU, :v_db, :v_schema, :v_warehouse) INTO :v_msg;
            v_grant_count := v_grant_count + 1;
            v_summary := v_summary || v_schema || ': ' || v_msg || CHAR(10);
        END IF;

        v_idx := v_idx + 1;
    END WHILE;

    RETURN v_summary
        || 'GRANTED ' || v_grant_count || ' schema(s); skipped ' || v_skip_count
        || ' in ' || v_db || ' (env=' || v_env || ').';
END;
