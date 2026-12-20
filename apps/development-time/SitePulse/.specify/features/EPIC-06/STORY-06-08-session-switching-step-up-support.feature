@EPIC-06 @STORY-06-08
Feature: Multi-site and multi-profile switching, step-up auth, refresh cookies, and support grants
  Authenticated users switch assigned sites or profiles, rotate 7-day refresh cookies,
  obtain two-person support grants, and use SecurityCenterPage for step-up audit review.

  # Pending: Dedicated Gherkin test linkage for profile_switching site and profile endpoints.
  @SC-06-08-01 @pending
  Scenario: User switches assigned site or profile within their authorized memberships
    Given an authenticated user assigned to multiple sites or unit profiles
    When calling GET /api/v1/auth/sites or /profiles followed by POST /api/v1/auth/switch-site or /switch-profile
    Then a new access token scoped strictly to the selected site and profile is issued

  # Pending: Dedicated Gherkin test linkage for SecurityCenterPage step-up and audit export UI.
  @SC-06-08-02 @pending
  Scenario: Site manager uses SecurityCenterPage for step-up verification and audit export
    Given an authenticated site manager opens SecurityCenterPage
    When the manager enters their password for 5-minute step-up verification
    Then tenant-scoped audit events load from GET /api/v1/audit/events and can be exported via GET /api/v1/audit/export
