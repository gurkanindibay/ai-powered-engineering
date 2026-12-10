@EPIC-07 @STORY-07-16
Feature: Accountant role, multi-site access, and KVKK contact grants
  An external accountant closes periods and years across assigned sites with redacted resident contacts unless granted per collection case.

  @SC-07-16-01 @layer:backend @linked @role_manager
  Scenario: RL-1 an accountant accesses only assigned sites
    Given an accountant is assigned to three sites
    When the accountant switches between assigned sites
    Then finance access is available at each assigned site
    And finance access to an unassigned site is refused

  @SC-07-16-02 @layer:backend @linked @role_manager
  Scenario: RL-4 contact data requires a current case-specific grant
    Given an accountant has finance access to a site
    When the accountant reads resident information without a case grant
    Then names and units are visible and contact data is hidden
    And a current audited case grant permits contact data only for that case

  @SC-07-16-03 @layer:backend @linked @role_manager
  Scenario: CL-3 the accountant closes periods and managers are fallback
    Given a site has an assigned accountant
    When a monthly close is requested
    Then the accountant can close the month
    And the manager can close only when no accountant is assigned

  @SC-07-16-04 @layer:backend @linked @role_manager
  Scenario: PM-1 accountant period and permission boundaries follow the table
    Given an accountant is assigned to a site
    When the accountant closes a month or invokes the close-authority gate
    Then close authorization succeeds for the accountant
    And site setup, fiscal-year start, and payment reversal remain forbidden
