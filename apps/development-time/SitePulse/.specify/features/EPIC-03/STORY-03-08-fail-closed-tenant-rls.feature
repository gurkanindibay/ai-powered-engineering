@EPIC-03 @STORY-03-08
Feature: Fail-closed PostgreSQL tenant RLS, child-table isolation, and platform guard
  Tenant-scoped and child tables enforce row-level security under the runtime
  role so unbound transactions fail closed and platform reads require explicit binding.

  # Pending: Dedicated Gherkin scenario linkage for PostgreSQL RLS and TenantScope lint gates not yet mapped.
  @SC-03-08-01 @pending
  Scenario: Unbound tenant query fails closed without platform or tenant binding
    Given a PostgreSQL connection running as the non-owner runtime role
    When a query accesses a tenant-isolated table or child table without tx_bind_tenant or tx_bind_platform
    Then SELECT returns zero rows and write operations are rejected by row-level security

  # Pending: Dedicated Gherkin scenario linkage for explicit platform-bound startup audit reads not yet mapped.
  @SC-03-08-02 @pending
  Scenario: Platform startup load reads audit events only with explicit platform binding
    Given audit events stored across multiple sites
    When the startup loader runs inside begin_platform_read with app.platform set to on
    Then sp_platform() permits reading audit_events without relaxing ordinary tenant requests
