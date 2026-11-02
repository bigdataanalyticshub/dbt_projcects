-- =============================================================================
-- PROVISION_BU_READ_ACCESS_ALL_SCHEMAS
-- Wrapper: calls PROVISION_BU_READ_ACCESS for every schema in P_DATABASE.
-- Excludes INFORMATION_SCHEMA only. Requires PROVISION_BU_READ_ACCESS in ANALYTICS.
-- =============================================================================

CREATE OR REPLACE PROCEDURE ANALYTICS.PROVISION_BU_READ_ACCESS_ALL_SCHEMAS(
    P_ENV      STRING,   -- DEV | QA | UAT | PROD
    P_BU       STRING,   -- e.g. STRATEGY_AND_PLANNING
    P_DATABASE STRING    -- e.g. STRATEGY_AND_PLANNING_ODS
)
RETURNS STRING
LANGUAGE SQL
EXECUTE AS CALLER
AS
DECLARE
    v_db      STRING;
    v_query   STRING;
    v_schema_rs RESULTSET;
    v_schema  STRING;
    v_msg     STRING;
    v_count   NUMBER DEFAULT 0;
    v_summary STRING DEFAULT '';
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

    v_db := UPPER(TRIM(P_DATABASE));

    v_query := 'SELECT SCHEMA_NAME '
            || 'FROM ' || v_db || '.INFORMATION_SCHEMA.SCHEMATA '
            || 'WHERE CATALOG_NAME = ''' || v_db || ''' '
            || 'AND SCHEMA_NAME <> ''INFORMATION_SCHEMA'' '
            || 'ORDER BY SCHEMA_NAME';

    v_schema_rs := (EXECUTE IMMEDIATE :v_query);

    -- Iterate RESULTSET directly; do not declare CURSOR FOR an uninitialized RESULTSET
    FOR schema_row IN v_schema_rs DO
        v_schema := schema_row.SCHEMA_NAME;

        CALL PROVISION_BU_READ_ACCESS(:P_ENV, :P_BU, :v_db, :v_schema) INTO :v_msg;

        v_count := v_count + 1;
        v_summary := v_summary || v_schema || ': ' || v_msg || CHAR(10);
    END FOR;

    IF (v_count = 0) THEN
        RETURN 'WARNING: No schemas found in ' || v_db || ' (excluding INFORMATION_SCHEMA).';
    END IF;

    RETURN 'PROCESSED ' || v_count || ' schema(s) in ' || v_db || ' (env=' || UPPER(TRIM(P_ENV)) || ').'
        || CHAR(10) || v_summary;
END;
