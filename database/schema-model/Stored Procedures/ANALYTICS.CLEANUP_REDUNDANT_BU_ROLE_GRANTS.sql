
-- =============================================================================
-- CLEANUP_REDUNDANT_BU_ROLE_GRANTS
-- Finds users who have a DIRECT grant on <BU>_OPS / <BU>_READ AND also belong
-- to the corresponding SSO role (DB-SSO / RO-SSO). Those direct grants are
-- redundant because the SSO role already inherits the functional role.
-- P_DRY_RUN = TRUE (default): audit only, no revokes.
-- P_DRY_RUN = FALSE: revokes the redundant direct grants.
-- Works for any BU — not CTS-specific.
-- =============================================================================

CREATE OR REPLACE PROCEDURE ANALYTICS.CLEANUP_REDUNDANT_BU_ROLE_GRANTS(
    P_ENV       STRING,   -- DEV | QA | UAT | PROD
    P_BU        STRING,   -- e.g. CTS, STRATEGY_AND_PLANNING
    R_TYPE      STRING,   -- OPS | READ | BOTH
    P_DRY_RUN   BOOLEAN DEFAULT TRUE  -- TRUE = audit only, FALSE = revoke
)
RETURNS STRING
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
DECLARE
    v_env         STRING;
    v_bu          STRING;
    v_ops_role    STRING;
    v_read_role   STRING;
    v_db_sso      STRING;
    v_ro_sso      STRING;
    v_do_ops      BOOLEAN;
    v_do_read     BOOLEAN;
    v_query       STRING;
    v_rs          RESULTSET;
    v_check_rs    RESULTSET;
    v_check_count NUMBER;
    v_user        STRING;
    v_sql         STRING;
    v_migrated_count   NUMBER DEFAULT 0;
    v_skipped_count    NUMBER DEFAULT 0;
    v_migrated_summary STRING DEFAULT '';
    v_skipped_summary  STRING DEFAULT '';
BEGIN
    IF (P_ENV IS NULL OR TRIM(P_ENV) = '') THEN
        RETURN 'ERROR: P_ENV is required (DEV, QA, UAT, or PROD).';
    END IF;
    IF (P_BU IS NULL OR TRIM(P_BU) = '') THEN
        RETURN 'ERROR: P_BU is required (e.g. CTS).';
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
    v_do_ops    := (UPPER(TRIM(R_TYPE)) IN ('OPS', 'BOTH'));
    v_do_read   := (UPPER(TRIM(R_TYPE)) IN ('READ', 'BOTH'));

    -- =========================================================================
    -- SAFETY CHECK: Verify SSO role actually has the functional role granted
    -- =========================================================================
    IF (v_do_ops) THEN
        v_query := 'SELECT COUNT(*) AS CNT '
                || 'FROM SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_ROLES '
                || 'WHERE GRANTEE_NAME = ''' || v_db_sso || ''' '
                || '  AND NAME = ''' || v_ops_role || ''' '
                || '  AND GRANTED_ON = ''ROLE'' '
                || '  AND PRIVILEGE = ''USAGE'' '
                || '  AND DELETED_ON IS NULL';
        v_check_rs := (EXECUTE IMMEDIATE :v_query);
        LET c1 CURSOR FOR v_check_rs;
        OPEN c1;
        FETCH c1 INTO v_check_count;
        CLOSE c1;
        IF (v_check_count = 0) THEN
            RETURN 'ERROR: ' || v_ops_role || ' is NOT granted to SSO role "' || v_db_sso
                || '". Refusing to revoke direct grants — users would lose access. '
                || 'Run MAP_BU_SCIM_ROLES first.';
        END IF;
    END IF;

    IF (v_do_read) THEN
        v_query := 'SELECT COUNT(*) AS CNT '
                || 'FROM SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_ROLES '
                || 'WHERE GRANTEE_NAME = ''' || v_ro_sso || ''' '
                || '  AND NAME = ''' || v_read_role || ''' '
                || '  AND GRANTED_ON = ''ROLE'' '
                || '  AND PRIVILEGE = ''USAGE'' '
                || '  AND DELETED_ON IS NULL';
        v_check_rs := (EXECUTE IMMEDIATE :v_query);
        LET c2 CURSOR FOR v_check_rs;
        OPEN c2;
        FETCH c2 INTO v_check_count;
        CLOSE c2;
        IF (v_check_count = 0) THEN
            RETURN 'ERROR: ' || v_read_role || ' is NOT granted to SSO role "' || v_ro_sso
                || '". Refusing to revoke direct grants — users would lose access. '
                || 'Run MAP_BU_SCIM_ROLES first.';
        END IF;
    END IF;

    -- =========================================================================
    -- OPS: migrated (in SSO) vs skipped (not in SSO)
    -- =========================================================================
    IF (v_do_ops) THEN
        -- Migrated: users with direct OPS who ARE in SSO DB role
        v_query := 'SELECT direct.GRANTEE_NAME AS USER_NAME '
                || 'FROM SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_USERS direct '
                || 'JOIN SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_USERS sso '
                || '  ON direct.GRANTEE_NAME = sso.GRANTEE_NAME '
                || 'WHERE direct.ROLE = ''' || v_ops_role || ''' '
                || '  AND direct.DELETED_ON IS NULL '
                || '  AND sso.ROLE = ''' || v_db_sso || ''' '
                || '  AND sso.DELETED_ON IS NULL '
                || 'ORDER BY direct.GRANTEE_NAME';
        v_rs := (EXECUTE IMMEDIATE :v_query);
        FOR rec IN v_rs DO
            v_user := rec.USER_NAME;
            IF (P_DRY_RUN) THEN
                v_migrated_summary := v_migrated_summary || '  [DRY RUN] Would revoke ' || v_ops_role
                    || ' from "' || v_user || '"' || CHAR(10);
            ELSE
                v_sql := 'REVOKE ROLE ' || v_ops_role || ' FROM USER "' || v_user || '"';
                EXECUTE IMMEDIATE :v_sql;
                v_migrated_summary := v_migrated_summary || '  REVOKED ' || v_ops_role
                    || ' from "' || v_user || '"' || CHAR(10);
            END IF;
            v_migrated_count := v_migrated_count + 1;
        END FOR;

        -- Skipped: users with direct OPS who are NOT in SSO DB role
        v_query := 'SELECT direct.GRANTEE_NAME AS USER_NAME '
                || 'FROM SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_USERS direct '
                || 'WHERE direct.ROLE = ''' || v_ops_role || ''' '
                || '  AND direct.DELETED_ON IS NULL '
                || '  AND direct.GRANTEE_NAME NOT IN ('
                || '    SELECT sso.GRANTEE_NAME '
                || '    FROM SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_USERS sso '
                || '    WHERE sso.ROLE = ''' || v_db_sso || ''' '
                || '      AND sso.DELETED_ON IS NULL'
                || '  ) '
                || 'ORDER BY direct.GRANTEE_NAME';
        v_rs := (EXECUTE IMMEDIATE :v_query);
        FOR rec IN v_rs DO
            v_user := rec.USER_NAME;
            v_skipped_summary := v_skipped_summary || '  KEPT ' || v_ops_role
                || ' for "' || v_user || '" (not in ' || v_db_sso || ')' || CHAR(10);
            v_skipped_count := v_skipped_count + 1;
        END FOR;
    END IF;

    -- =========================================================================
    -- READ: migrated (in SSO) vs skipped (not in SSO)
    -- =========================================================================
    IF (v_do_read) THEN
        -- Migrated: users with direct READ who ARE in SSO RO role
        v_query := 'SELECT direct.GRANTEE_NAME AS USER_NAME '
                || 'FROM SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_USERS direct '
                || 'JOIN SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_USERS sso '
                || '  ON direct.GRANTEE_NAME = sso.GRANTEE_NAME '
                || 'WHERE direct.ROLE = ''' || v_read_role || ''' '
                || '  AND direct.DELETED_ON IS NULL '
                || '  AND sso.ROLE = ''' || v_ro_sso || ''' '
                || '  AND sso.DELETED_ON IS NULL '
                || 'ORDER BY direct.GRANTEE_NAME';
        v_rs := (EXECUTE IMMEDIATE :v_query);
        FOR rec IN v_rs DO
            v_user := rec.USER_NAME;
            IF (P_DRY_RUN) THEN
                v_migrated_summary := v_migrated_summary || '  [DRY RUN] Would revoke ' || v_read_role
                    || ' from "' || v_user || '"' || CHAR(10);
            ELSE
                v_sql := 'REVOKE ROLE ' || v_read_role || ' FROM USER "' || v_user || '"';
                EXECUTE IMMEDIATE :v_sql;
                v_migrated_summary := v_migrated_summary || '  REVOKED ' || v_read_role
                    || ' from "' || v_user || '"' || CHAR(10);
            END IF;
            v_migrated_count := v_migrated_count + 1;
        END FOR;

        -- Skipped: users with direct READ who are NOT in SSO RO role
        v_query := 'SELECT direct.GRANTEE_NAME AS USER_NAME '
                || 'FROM SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_USERS direct '
                || 'WHERE direct.ROLE = ''' || v_read_role || ''' '
                || '  AND direct.DELETED_ON IS NULL '
                || '  AND direct.GRANTEE_NAME NOT IN ('
                || '    SELECT sso.GRANTEE_NAME '
                || '    FROM SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_USERS sso '
                || '    WHERE sso.ROLE = ''' || v_ro_sso || ''' '
                || '      AND sso.DELETED_ON IS NULL'
                || '  ) '
                || 'ORDER BY direct.GRANTEE_NAME';
        v_rs := (EXECUTE IMMEDIATE :v_query);
        FOR rec IN v_rs DO
            v_user := rec.USER_NAME;
            v_skipped_summary := v_skipped_summary || '  KEPT ' || v_read_role
                || ' for "' || v_user || '" (not in ' || v_ro_sso || ')' || CHAR(10);
            v_skipped_count := v_skipped_count + 1;
        END FOR;
    END IF;

    -- =========================================================================
    -- Build final report
    -- =========================================================================
    IF (v_migrated_count = 0 AND v_skipped_count = 0) THEN
        RETURN 'No users found with direct ' || v_bu || ' role grants (R_TYPE=' || R_TYPE || ', env=' || v_env || ').';
    END IF;

    RETURN IFF(P_DRY_RUN, '=== DRY RUN ===' || CHAR(10), '')
        || CHAR(10) || 'MIGRATED (' || v_migrated_count || ' user(s) — redundant direct grant '
        || IFF(P_DRY_RUN, 'will be', 'was') || ' revoked):' || CHAR(10)
        || IFF(v_migrated_count > 0, v_migrated_summary, '  (none)' || CHAR(10))
        || CHAR(10) || 'SKIPPED (' || v_skipped_count || ' user(s) — not in SSO role, direct grant kept):' || CHAR(10)
        || IFF(v_skipped_count > 0, v_skipped_summary, '  (none)' || CHAR(10));
END;
$$;
