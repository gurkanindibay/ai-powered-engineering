@EPIC-07 @STORY-07-24
Feature: Audit report signature for the year (Y3)
  Rules Y3, YC5, RL-3, RL-5:
  A closed fiscal year transitions to AUDITED when the auditor (or audit board
  majority/unanimity) signs the audit report with no open blocking findings,
  or when a site without an auditor records "no independent review".
  Any active auditor on the site may record or resolve an open blocking finding by id.

  @SC-07-24-01 @layer:backend @linked
  Scenario: Y3 single auditor signs audit report and moves year to AUDITED
    Given a closed fiscal year with an active auditor and no blocking findings
    When the auditor signs the audit report
    Then the year moves to AUDITED and the audit report PDF is produced

  @SC-07-24-02 @layer:backend @linked
  Scenario: Y3 open blocking finding prevents audit report signature
    Given a closed fiscal year with an open blocking audit finding
    When the auditor attempts to sign the audit report
    Then the signature is refused and the year remains CLOSED

  @SC-07-24-03 @layer:backend @linked
  Scenario: RL-3 no independent review is allowed only when the site has no active auditor
    Given a closed fiscal year on a site with no active auditor
    When the manager records "no independent review"
    Then the year moves to AUDITED with the no independent review flag set

  @SC-07-24-04 @layer:backend @linked
  Scenario: RL-5 three-person audit board signs by majority and prints dissent notes in the year-end pack
    Given a closed fiscal year with a three-person audit board
    When two members approve and one dissents with a written note
    Then the report becomes SIGNED, the year becomes AUDITED, and Part 6 prints the dissent note

  @SC-07-24-05 @layer:backend @linked
  Scenario: RL-5 unanimity setting requires all audit board members to approve
    Given a site configured to require audit board unanimity
    When only two of three members approve
    Then the audit report remains PENDING and the year remains CLOSED until all three approve

  @SC-07-24-06 @layer:backend @linked
  Scenario: Y3 audit report and board settings HTTP endpoints work end-to-end
    Given a closed fiscal year with an active auditor
    When callers configure board settings, sign, fetch JSON, and download the audit report PDF
    Then all endpoints succeed with HTTP 200

  @SC-07-24-07 @layer:flutter @linked
  Scenario: An auditor reviews, signs and downloads the year-end audit report
    Given a closed fiscal year with a pending audit report
    When the auditor submits an approval with an audit summary
    Then the report shows its signed status and can be downloaded as a PDF

  @SC-07-24-08 @layer:flutter @linked
  Scenario: Fiscal year actions respect the caller role and year state
    Given a fiscal year with a captured snapshot
    When an accountant views the audit report or an auditor views a year unavailable for signing
    Then the app offers no audit signature action
    And a resident has no site-wide fiscal year document actions

  @SC-07-24-09 @layer:flutter @linked
  Scenario: A manager saves the fiscal-year month and audit-board voting rule
    Given the manager opens fiscal year settings
    When the manager separately saves the new start month and selects unanimity
    Then the app submits each setting independently and displays the month effective date

  @SC-07-24-10 @layer:flutter @linked
  Scenario: UX-9 The auditor sees when the audit signature unlocks
    Given no fiscal year has been closed yet
    When the auditor opens the fiscal year page
    Then the page says the signature unlocks after the year-end close

  @SC-07-24-11 @layer:backend @linked
  Scenario: The only auditor's signature completes the report
    Given one auditor account with a person card of the same role
    When the auditor signs the audit report
    Then the report is signed

  @SC-07-24-12 @layer:backend @linked
  Scenario: Audit report carries the year-end figures and signer names
    Given a signed audit report for a closed fiscal year
    When the auditor reads the report
    Then it shows income, expense, reserve and receivables with a Turkish status and the signer by name

  @SC-07-24-13 @layer:backend @linked @core @role_auditor
  Scenario: The audit report PDF drops internal state codes and titles accepted warnings
    Given a signed audit report with accepted close warnings
    When the audit report PDF is rendered
    Then the title carries no internal state code
    And accepted warnings sit under Kabul edilen uyarılar

  @SC-07-24-14 @layer:flutter @linked @core @role_auditor
  Scenario: The audit report groups its figures and warnings in two cards
    Given a signed audit report with accepted warnings
    When the auditor reads the report
    Then the figures are in a labelled card
    And the accepted warnings are in their own card
