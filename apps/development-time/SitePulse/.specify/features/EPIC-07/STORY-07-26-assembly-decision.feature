@EPIC-07 @STORY-07-26
Feature: Fiscal year assembly decision capture (Y4, Y6, T7, FY-5)
  As a site manager
  I want to record the assembly's approval or rejection of an audited fiscal year from the decisions book
  So that approved years lock with their billing months and rejected years stay audited and flagged

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in fiscal_year_assembly_tests.rs.
  @SC-07-26-01 @layer:backend @pending
  Scenario: Y4 assembly approval locks an audited fiscal year and links the decisions book entry
    Given a site has an AUDITED fiscal year 2026 with all 12 billing months CLOSED
    When the site manager records an APPROVED assembly decision for 2026 from the decisions book
    Then the fiscal year transitions from AUDITED to LOCKED
    And the fiscal year assembly decision is linked to an ACCEPTED entry in the decisions book
    And the site's owners, accountant, auditor, and manager receive FISCAL_YEAR_LOCKED notifications

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in fiscal_year_assembly_tests.rs.
  @SC-07-26-02 @layer:backend @pending
  Scenario: T7 year lock cascades LOCKED status to all closed billing months of the year
    Given a site has an AUDITED fiscal year 2026 with 12 CLOSED billing months
    When the site manager records an APPROVED assembly decision for 2026
    Then every billing month in fiscal year 2026 transitions from CLOSED to LOCKED

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in fiscal_year_assembly_tests.rs.
  @SC-07-26-03 @layer:backend @pending
  Scenario: FY-5 locked fiscal year refuses every month reopen with RC-8
    Given fiscal year 2026 is LOCKED after Y4 assembly approval
    When any authorized user requests to reopen a billing month in 2026
    Then the backend refuses the reopen request with conflict code RC-8

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); widget tested in fiscal_year_assembly_test.dart.
  @SC-07-26-04 @layer:flutter @pending
  Scenario: Y6 assembly rejection keeps the year AUDITED with rejection flag and leaves months CLOSED
    Given a site has an AUDITED fiscal year 2026 with all 12 billing months CLOSED
    When the site manager records a REJECTED assembly decision for 2026
    Then fiscal year 2026 remains AUDITED with rejection_flag enabled
    And all billing months in 2026 remain CLOSED
    And the Fiscal Year page displays the "Genel kurul onaylamadı" badge
    And the site's manager, accountant, and auditor receive FISCAL_YEAR_ASSEMBLY_REJECTED notifications

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in fiscal_year_assembly_tests.rs.
  @SC-07-26-05 @layer:backend @pending
  Scenario: Y5 reopen after Y6 rejection returns the year to OPEN and clears rejection_flag
    Given fiscal year 2026 is AUDITED with rejection_flag enabled
    When a billing month in 2026 is reopened and approved under Y5
    Then fiscal year 2026 returns to OPEN with rejection_flag cleared

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in fiscal_year_assembly_tests.rs.
  @SC-07-26-06 @layer:backend @pending
  Scenario: Y4 and Y6 refuse non-manager actors and non-AUDITED fiscal years
    Given a site has a fiscal year 2026 in CLOSED state
    When an accountant or manager attempts to record an assembly decision
    Then the accountant is refused with Forbidden
    And the manager is refused with Conflict because the year is not AUDITED

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in fiscal_year_assembly_tests.rs and assembly_budget_tests.rs.
  @SC-07-26-07 @layer:backend @pending
  Scenario: TM-5 assembly record captures each manager's release and the elected officers and budget
    Given an audited fiscal year has more than one accountable manager
    When the manager records an assembly decision with each manager's ibra result, elected officers and term dates, and the adopted budget and dues
    Then the same assembly record retains each ibra result, election, term date, budget and dues decision

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in fiscal_year_assembly_tests.rs.
  @SC-07-26-08 @layer:backend @pending
  Scenario: TM-9 rejection keeps the year audited while the elected management takes over
    Given an audited fiscal year has an outgoing manager
    When the assembly rejects the accounts and refuses that manager's ibra while electing new management
    Then the outgoing manager is not released
    And the year remains audited and flagged with its pack and findings available
    And the elected management takes over operations on its recorded term date

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in payments_phase2_tests.rs.
  @SC-07-26-09 @layer:backend @pending
  Scenario: TM-11 provisional dues respect the revaluation cap and decision deadline
    Given a current budget and an official revaluation rate are recorded
    When the manager issues a provisional budget above the permitted cap
    Then the provisional budget is refused
    And a permitted provisional budget shows the three-month assembly decision deadline

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in assembly_budget_tests.rs.
  @SC-07-26-10 @layer:backend @pending
  Scenario: TM-11 adopted dues take effect in the decision's named month
    Given provisional dues have accrued before the assembly decision
    When the assembly adopts a budget effective in a named month without retrospective correction
    Then the adopted dues apply from that month
    And earlier months remain unchanged

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in assembly_budget_tests.rs.
  @SC-07-26-11 @layer:backend @pending
  Scenario: TM-11 retrospective correction uses adjustments in the open month
    Given provisional dues have accrued before the assembly decision
    When the assembly explicitly orders correction of earlier months
    Then the corrections are posted as adjustments in the open month
    And closed months remain unchanged

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in assembly_budget_tests.rs and management_term_tests.rs.
  @SC-07-26-12 @layer:backend @pending
  Scenario: TM-13 assembly deadline follows the legal default until a cited plan override
    Given a fiscal year has ended and no management plan override is recorded
    Then the assembly deadline follows the applicable legal default for the site
    When the manager records a different plan month and cites the plan article
    Then the assembly deadline and escalation warnings use the recorded plan month

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in fiscal_year_assembly_tests.rs.
  @SC-07-26-13 @layer:backend @pending
  Scenario: TM-5 a site without recorded management terms releases the managers in office
    Given a site has an AUDITED fiscal year and no recorded management term
    When the assembly decision is recorded without a release result for a manager in office
    Then the decision is refused
    And the decision is recorded once every manager in office has a release result

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in assembly_budget_tests.rs.
  @SC-07-26-14 @layer:backend @pending
  Scenario: TM-11 lower adopted dues are credited and a paid excess becomes an advance
    Given provisional dues of the corrected month are partly paid
    When the assembly adopts lower dues and orders the correction
    Then each corrected month is reduced by a credit note
    And an amount already paid above the new dues becomes the unit's advance

  # Pending: End-to-end browser coverage planned in UT-3 (#1009); backend integration tested in assembly_budget_tests.rs.
  @SC-07-26-15 @layer:backend @pending
  Scenario: TM-11 a refused budget adoption records nothing
    Given an audited fiscal year awaits the assembly decision
    When the decision names a budget that cannot be adopted or a month outside its period
    Then the decision is refused with the reason
    And the fiscal year and the dues are unchanged
