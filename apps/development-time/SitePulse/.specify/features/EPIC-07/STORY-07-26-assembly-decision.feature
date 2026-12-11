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
