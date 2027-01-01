@EPIC-07 @STORY-07-26
Feature: Fiscal year assembly decision capture (Y4, Y6, T7, FY-5)
  As a site manager
  I want to record the assembly's approval or rejection of an audited fiscal year from the decisions book
  So that approved years lock with their billing months and rejected years stay audited and flagged

  @SC-07-26-01 @layer:backend @linked
  Scenario: Y4 assembly approval locks an audited fiscal year and links the decisions book entry
    Given a site has an AUDITED fiscal year 2026 with all 12 billing months CLOSED
    When the site manager records an APPROVED assembly decision for 2026 from the decisions book
    Then the fiscal year transitions from AUDITED to LOCKED
    And the fiscal year assembly decision is linked to an ACCEPTED entry in the decisions book
    And the site's owners, accountant, auditor, and manager receive FISCAL_YEAR_LOCKED notifications

  @SC-07-26-02 @layer:backend @linked
  Scenario: T7 year lock cascades LOCKED status to all closed billing months of the year
    Given a site has an AUDITED fiscal year 2026 with 12 CLOSED billing months
    When the site manager records an APPROVED assembly decision for 2026
    Then every billing month in fiscal year 2026 transitions from CLOSED to LOCKED

  @SC-07-26-03 @layer:backend @linked
  Scenario: FY-5 locked fiscal year refuses every month reopen with RC-8
    Given fiscal year 2026 is LOCKED after Y4 assembly approval
    When any authorized user requests to reopen a billing month in 2026
    Then the backend refuses the reopen request with conflict code RC-8

  @SC-07-26-04 @layer:flutter @linked
  Scenario: Y6 assembly rejection keeps the year AUDITED with rejection flag and leaves months CLOSED
    Given a site has an AUDITED fiscal year 2026 with all 12 billing months CLOSED
    When the site manager records a REJECTED assembly decision for 2026
    Then fiscal year 2026 remains AUDITED with rejection_flag enabled
    And all billing months in 2026 remain CLOSED
    And the Fiscal Year page displays the "Genel kurul onaylamadı" badge
    And the site's manager, accountant, and auditor receive FISCAL_YEAR_ASSEMBLY_REJECTED notifications

  @SC-07-26-05 @layer:backend @linked
  Scenario: Y5 reopen after Y6 rejection returns the year to OPEN and clears rejection_flag
    Given fiscal year 2026 is AUDITED with rejection_flag enabled
    When a billing month in 2026 is reopened and approved under Y5
    Then fiscal year 2026 returns to OPEN with rejection_flag cleared

  @SC-07-26-06 @layer:backend @linked
  Scenario: Y4 and Y6 refuse non-manager actors and non-AUDITED fiscal years
    Given a site has a fiscal year 2026 in CLOSED state
    When an accountant or manager attempts to record an assembly decision
    Then the accountant is refused with Forbidden
    And the manager is refused with Conflict because the year is not AUDITED

  @SC-07-26-07 @layer:backend @linked
  Scenario: TM-5 assembly record captures each manager's release and the elected officers and budget
    Given an audited fiscal year has more than one accountable manager
    When the manager records an assembly decision with each manager's ibra result, elected officers and term dates, and the adopted budget and dues
    Then the same assembly record retains each ibra result, election, term date, budget and dues decision

  @SC-07-26-08 @layer:backend @linked
  Scenario: TM-9 rejection keeps the year audited while the elected management takes over
    Given an audited fiscal year has an outgoing manager
    When the assembly rejects the accounts and refuses that manager's ibra while electing new management
    Then the outgoing manager is not released
    And the year remains audited and flagged with its pack and findings available
    And the elected management takes over operations on its recorded term date

  @SC-07-26-09 @layer:backend @linked
  Scenario: TM-11 provisional dues respect the revaluation cap and decision deadline
    Given a current budget and an official revaluation rate are recorded
    When the manager issues a provisional budget above the permitted cap
    Then the provisional budget is refused
    And a permitted provisional budget shows the three-month assembly decision deadline

  @SC-07-26-10 @layer:backend @linked
  Scenario: TM-11 adopted dues take effect in the decision's named month
    Given provisional dues have accrued before the assembly decision
    When the assembly adopts a budget effective in a named month without retrospective correction
    Then the adopted dues apply from that month
    And earlier months remain unchanged

  @SC-07-26-11 @layer:backend @linked
  Scenario: TM-11 retrospective correction uses adjustments in the open month
    Given provisional dues have accrued before the assembly decision
    When the assembly explicitly orders correction of earlier months
    Then the corrections are posted as adjustments in the open month
    And closed months remain unchanged

  @SC-07-26-12 @layer:backend @linked
  Scenario: TM-13 assembly deadline follows the legal default until a cited plan override
    Given a fiscal year has ended and no management plan override is recorded
    Then the assembly deadline follows the applicable legal default for the site
    When the manager records a different plan month and cites the plan article
    Then the assembly deadline and escalation warnings use the recorded plan month

  @SC-07-26-13 @layer:backend @linked
  Scenario: TM-5 a site without recorded management terms releases the managers in office
    Given a site has an AUDITED fiscal year and no recorded management term
    When the assembly decision is recorded without a release result for a manager in office
    Then the decision is refused
    And the decision is recorded once every manager in office has a release result

  @SC-07-26-14 @layer:backend @linked
  Scenario: TM-11 lower adopted dues are credited and a paid excess becomes an advance
    Given provisional dues of the corrected month are partly paid
    When the assembly adopts lower dues and orders the correction
    Then each corrected month is reduced by a credit note
    And an amount already paid above the new dues becomes the unit's advance

  @SC-07-26-15 @layer:backend @linked
  Scenario: TM-11 a refused budget adoption records nothing
    Given an audited fiscal year awaits the assembly decision
    When the decision names a budget that cannot be adopted or a month outside its period
    Then the decision is refused with the reason
    And the fiscal year and the dues are unchanged

  @SC-07-26-16 @layer:flutter @linked
  Scenario: Recorded release votes display historical names
    Given a recorded assembly decision includes former officers and a missing person
    When the fiscal year page displays the decision
    Then the former officers are shown by name and the missing person by identifier

  @SC-07-26-17 @layer:backend @linked
  Scenario: A person record does not duplicate the manager to release
    Given a site without recorded terms whose manager also has a person record
    When the manager records the assembly decision
    Then exactly one release decision is required for that manager

  @SC-07-26-18 @layer:backend @linked
  Scenario: Assembly approval makes the year statements final
    Given an audited fiscal year with a draft year snapshot
    When the assembly approval is recorded
    Then the snapshot and unit statements are FINAL

  @SC-07-26-19 @layer:flutter @linked @edge @role_auditor
  Scenario: A reader sees the management term settings as text
    Given an auditor opens the management term screen
    Then the term length is shown as text without selection controls
    And the general assembly heading shows the deadline or says none is set

  @SC-07-26-20 @layer:flutter @linked @role_manager
  Scenario: A meeting date is typed as in the rest of the app
    When the manager enters a meeting time as day.month.year
    Then the meeting is saved for that day and time

  @SC-07-26-21 @layer:flutter @linked @role_manager
  Scenario: The decision date is typed as in the rest of the app
    When the manager enters the decision date as day.month.year
    Then the decision is recorded on that day

  @SC-07-26-91 @layer:flutter @linked @edge @role_manager
  Scenario: Re-electing the current manager in management terms gives no authority warning
    Given the signed-in manager is a candidate
    When she records an election naming herself
    Then no authority warning is shown

  @SC-07-26-92 @layer:flutter @linked @edge @role_manager
  Scenario: Re-electing the current manager in the fiscal year gives no authority warning
    Given the signed-in manager is a candidate
    When she records the assembly decision naming herself
    Then no authority warning is shown

  @SC-07-26-90 @layer:flutter @linked @core @role_manager
  Scenario: The recorded decision shows its date as dd.MM.yyyy
    Given a recorded assembly decision
    When the manager opens the fiscal year
    Then the decision line shows the date as dd.MM.yyyy

@SC-07-26-93 @layer:flutter @linked @core @role_manager
  Scenario: Assembly decision labels use plain Turkish without state codes
    Given an audited fiscal year with the assembly decision form
    When the manager reads the decision actions
    Then the labels are Onayla ve kilitle and Reddet without internal state codes
