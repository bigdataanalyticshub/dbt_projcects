# Snowflake RBAC Implementation Developer Guide

## Overview

This implementation introduces a standardized **Role-Based Access Control (RBAC)** model in Snowflake using **Azure AD SCIM-provisioned groups**. The objective is to eliminate direct user-to-role assignments and manage access through Azure AD groups synchronized to Snowflake via SCIM.

### Migration Goals

- Identify users assigned directly to `*_OPS` and `*_READ` roles.
- Remove direct role assignments.
- Add users to corresponding Azure AD groups.
- Enable SCIM-provisioned SSO roles to inherit functional Snowflake roles.

### Benefits

- Centralized access management
- Azure AD auditability
- Reduced operational overhead
- Consistent access provisioning across environments

---

## RBAC Architecture

```text
User
 │
 ▼
Azure AD Group
 │
 ▼
SCIM-Provisioned SSO Role
 │
 ▼
Functional Snowflake Role
 │
 ▼
Database Objects
```

## Migration Validation

```sql
SELECT
    gr.name AS granted_role,
    gr.granted_on AS grantee_type,
    gr.grantee_name,
    gr.privilege,
    gr.grant_option,
    gr.granted_by,
    gr.created_on
FROM snowflake.account_usage.grants_to_roles gr
WHERE gr.name = '<ROLE_NAME>'
  AND gr.deleted_on IS NULL
ORDER BY gr.granted_on, gr.grantee_name;
```

## Stored Procedures

### ANALYTICS.PROVISION_BU_OPS_ACCESS
Creates a Business Unit OPS role and grants deployment, DML, object creation, and management privileges on a schema.

### ANALYTICS.PROVISION_BU_OPS_ACCESS_ALL_SCHEMAS
Creates OPS access across all schemas within a database.

### ANALYTICS.PROVISION_BU_READ_ACCESS
Creates a READ role and grants SELECT access on a schema.

### ANALYTICS.PROVISION_BU_READ_ACCESS_ALL_SCHEMAS
Creates READ access across all schemas within a database.

### ANALYTICS.MAP_BU_SCIM_ROLES
Maps Snowflake functional roles to SCIM-provisioned Azure AD SSO roles.

### ANALYTICS.CLEANUP_REDUNDANT_BU_ROLE_GRANTS
Removes redundant direct role assignments after migration.

## Migration Workflow

```sql
-- Step 1
CALL ANALYTICS.PROVISION_BU_OPS_ACCESS_ALL_SCHEMAS(
    'DEV',
    '<BU>',
    '<DATABASE>',
    '<WAREHOUSE>'
);

-- Step 2
CALL ANALYTICS.PROVISION_BU_READ_ACCESS_ALL_SCHEMAS(
    'DEV',
    '<BU>',
    '<DATABASE>'
);

-- Step 3
CALL ANALYTICS.MAP_BU_SCIM_ROLES(
    'DEV',
    '<BU>',
    'BOTH'
);

-- Step 4
CALL ANALYTICS.CLEANUP_REDUNDANT_BU_ROLE_GRANTS(
    'DEV',
    '<BU>',
    'BOTH',
    TRUE
);

-- Step 5
CALL ANALYTICS.CLEANUP_REDUNDANT_BU_ROLE_GRANTS(
    'DEV',
    '<BU>',
    'BOTH',
    FALSE
);
```

## Validation Commands

```sql
SHOW GRANTS TO ROLE <BU>_OPS;
SHOW GRANTS TO ROLE <BU>_READ;

SHOW GRANTS OF ROLE <BU>_OPS;
SHOW GRANTS OF ROLE <BU>_READ;
```

## Benefits

- Azure AD-driven access management
- Reduced direct role assignments
- Standardized RBAC implementation
- Automated onboarding process
- Simplified audits and compliance reviews
- Centralized entitlement governance
