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

  @SC-06-08-03 @layer:flutter @linked @edge @role_manager
  Scenario: A failed audit load is an error state, an empty result is an empty list
    Given a site manager with audit read permission opens the "Denetim kayıtları" screen
    When the audit events request is refused, then a later request returns no events
    Then the refusal shows a retryable error without the empty text or paging
    And the empty result shows an empty list without an error or paging

  @SC-06-08-04 @layer:flutter @linked @core @role_manager
  Scenario: Older audit events are loaded page by page with the last event id as cursor
    Given the first page of audit events holds a full page
    When the manager loads older events
    Then the request carries the last event id as its before cursor
    And the older rows are appended and a short page ends the list
    And a matching period trigger is hidden while an unmatched trigger remains visible

  @SC-06-08-05 @layer:flutter @linked @core @role_manager
  Scenario: Audit export is offered by permission and handles step-up and failures
    Given a site manager without the audit export permission
    Then the screen shows no export action
    When a manager with the export permission exports and the server asks for a recent password check
    Then the password prompt appears and a verified password retries the export and saves the file
    And a refused export or a cancelled password check saves no file

  @SC-06-08-06 @layer:flutter @linked @core @role_manager
  Scenario: Opening an audit row shows its detail sheet
    Given the audit list shows an event
    When the manager taps the row
    Then a detail sheet opens with the change diff, actor, role and request id
    And field labels and values are readable in Turkish and internal identifiers are hidden

  @SC-06-08-07 @layer:backend @linked @core @role_manager
  Scenario: Audit access events are hidden by default and shown on request
    Given audit reads are themselves recorded as access events
    When the manager lists audit events with and without the access events toggle
    Then access events appear only when requested and the toggle reloads from the first page

  @SC-06-08-08 @layer:backend @linked @core @role_manager
  Scenario: Audit filters are applied server side and stay active while paging
    Given audit events of several actors, outcomes and categories
    When the manager filters by period, category, outcome, actor or resource type, also while paging
    Then only matching tenant events are returned and an invalid window is rejected

  @SC-06-08-09 @layer:backend @linked @edge @role_manager
  Scenario: Audit export requires a recent step-up and masks sensitive data
    Given a site manager with the audit export permission
    When the manager exports without a recent password check
    Then the server answers STEP_UP_REQUIRED
    And after step-up the CSV file is escaped, masked and itself audited

  @SC-06-08-10 @layer:gui @linked @core @role_manager
  Scenario: In the browser, audit filters and paging show the site's stored events
    Given the site holds more than one page of audit events with several actors, outcomes and categories
    When the manager filters by outcome, category, actor, resource type and period and loads older events
    Then the rows on screen are exactly the stored events that match, newest first

  @SC-06-08-11 @layer:gui @linked @core @role_manager
  Scenario: In the browser, a verified manager exports the filtered audit events
    Given a site manager with a recent password check opens the Security and audit screen with a filter applied
    When the manager exports the audit events
    Then a CSV with exactly the filtered rows is downloaded, the screen confirms it and the export is audited with the filter

  @SC-06-08-90 @layer:backend @linked @core
  Scenario: One audit row per action on a dues period
    Given a period action recorded both an explicit event and a table change
    When the audit records are listed
    Then only the explicit event is shown

  @SC-06-08-12 @layer:backend @layer:flutter @linked @core @role_saas @role_manager
  Scenario: The platform admin sees the manager e-mail change with actor and distinct masked values
    Given a platform admin changes a site manager's e-mail address
    When the audit list is read by the platform admin and the site manager
    Then the change event appears with the actor name and Turkish action label
    And the old and new masked e-mail addresses can be told apart
