@EPIC-07 @STORY-07-17
Feature: Fiscal year close
  A site closes all open months and the fiscal year in one session; the year's figures are frozen.

  @SC-07-17-01 @layer:backend @linked @core @role_manager
  Scenario: Y2 Closing a year that is closing freezes its figures
    Given every month of fiscal year 2026 is closed
    When the manager closes the year with a reason for each warning
    Then the year is closed with snapshot version 1 of income, expense, unit balances and debtors
    And later changes do not rewrite the snapshot

  @SC-07-17-02 @layer:backend @linked @edge @role_manager
  Scenario: Y2 YC1 An open month blocks the year close with RC-10
    Given one month of the year is open
    Then the year close is refused naming YC1 and the year stays closing

  @SC-07-17-03 @layer:backend @linked @edge @role_manager
  Scenario: YC5 YC6 Every year close warning needs its own written reason
    Given the year close raises warnings
    Then a missing, blank or unrelated reason refuses the close

  @SC-07-17-04 @layer:backend @linked @edge @role_manager
  Scenario: FY-7 A year that starts in July is checked over its own twelve months
    Given the fiscal year runs from July 2026 to June 2027
    Then an open month before July 2026 does not block its close

  @SC-07-17-05 @layer:backend @linked @core @role_manager
  Scenario: FY-4 An unpaid debt of an earlier year is the opening balance of the preview
    Given a debt of December 2025 is unpaid
    When the manager previews the year close
    Then the unit's opening balance and debtor ageing include that debt
    And nothing is stored

  @SC-07-17-06 @layer:backend @linked @edge @role_manager
  Scenario: Y2 Only staff close a closing year, and only once
    Given the year is closing
    Then an owner cannot close it and a second close is refused

  @SC-07-17-07 @layer:backend @linked @edge @role_manager
  Scenario: Y5 Closing again after a reopen stores the next snapshot version
    Given a closed year was reopened and is closing again
    Then its first snapshot is not offered and the new close stores version 2

  @SC-07-17-08 @layer:backend @linked @core @role_manager
  Scenario: Y2 The closed year, its snapshot and audit event are stored in the database
    Given a stored year is closing with every month closed
    When the manager closes it
    Then a restarted backend reads the closed year and its snapshot
    And one FISCAL_YEAR_CLOSED audit event exists

  @SC-07-17-09 @layer:widget @linked @core @role_manager
  Scenario: UX-9 FB-4 Remaining months and the year are closed in one wizard session
    Given the fiscal year is closing and one month is still open
    When the manager closes the month and the year from the wizard, writing a reason for each warning
    Then the year page shows the closed year and its summary

  @SC-07-17-10 @layer:gui @linked @core @role_manager
  Scenario: UX-9 Y2 A manager closes a fiscal year from the year page
    Given a fiscal year is closing with every month closed
    When the manager goes through the year close wizard
    Then the year is closed and its snapshot is stored

  @SC-07-17-11 @layer:backend @linked @edge @role_manager
  Scenario: CL-3 PM-1 The assigned accountant closes the year instead of the manager
    Given an accountant is assigned to the site
    Then the manager sees the year close checks but is refused when closing
    And the accountant closes the year

  @SC-07-17-12 @layer:backend @linked @core @role_manager
  Scenario: YC3 lists every bank account held at the year end with its year-end statement balance
    Given a closing fiscal year and two bank accounts held at the year end
    When the year-end statement balances are read
    Then each account is listed with the balance recorded on the year-end date

  @SC-07-17-13 @layer:flutter @linked @core @role_manager
  Scenario: YC3 the manager records a year-end statement balance from the fiscal year page
    Given YC3 blocks the year close for a bank account without a statement
    When the manager enters the statement balance and saves it
    Then the balance is recorded for that account and the year checks are read again

  @SC-07-17-14 @layer:backend @linked @edge @role_manager
  Scenario: YC3 checks the account held at the year end after a replacement
    Given the site replaced its bank account after the fiscal year ended
    When the accountant records the year-end statement balance of the replaced account
    Then YC3 passes without a statement for the new account

  @SC-07-17-15 @layer:backend @linked @edge @role_manager
  Scenario: YC3 asks nothing of an account first entered after the year end
    Given the site entered its first bank account after the fiscal year ended
    When the accountant evaluates the year close checks
    Then YC3 passes even though the ledger bank balance has no statement

  @SC-07-17-16 @layer:backend @linked @edge @role_manager
  Scenario: YC3 decides which account was held by the site's local date
    Given an account was replaced late on 31 December UTC, already 1 January in the site's time zone
    When the accountant evaluates the year close checks
    Then YC3 asks for the statement of the replaced account
    And a statement balance for an account replaced before that date is refused

  @SC-07-17-17 @layer:backend @linked @edge @role_manager
  Scenario: Y1 catches up a fiscal year that ended while the scheduler was not running
    Given an ended fiscal year is still open some days after it ended
    When the scheduler runs
    Then the year is closing
    And running the scheduler again changes nothing

  @SC-07-17-18 @layer:backend @linked @edge @role_manager
  Scenario: Y1 catch-up creates no year the site never billed
    Given a site with no billing month in the ended fiscal year
    When the scheduler runs after the first day of the new year
    Then no fiscal year is created

  @SC-07-17-19 @layer:backend @linked @core @role_manager
  Scenario: YC6 passes for an adopted next-year budget and the pack shows it
    Given fiscal year "2026" has an approved operating budget for "2027" and a newer rejected one
    When the accountant evaluates the year close checks and closes the year
    Then YC6 passes
    And the year-end pack shows the approved budget

  @SC-07-17-20 @layer:backend @linked @edge @role_manager
  Scenario: Y1 catch-up keeps a pending start month change for a later short year
    Given an older fiscal year is still open and a later start date is pending
    When the scheduler catches up the older year
    Then the pending start date is kept
    And the short year starts at its own boundary and clears the pending date

  @SC-07-17-21 @layer:backend @linked @edge @role_manager
  Scenario: Y1 returns a reopened ended year to closing and keeps its pack void
    Given a fiscal year was reopened by a month reopen after it ended
    When the scheduler runs
    Then the year is closing
    And its snapshot and audit signature stay void

  @SC-07-17-22 @layer:backend @linked @edge @role_accountant
  Scenario: A site billed from mid-year closes its year with the months since then
    Given a site whose first billing period is October
    When the year close checks run
    Then months before October are not asked for
    And every month from October on must be closed

  @SC-07-17-23 @layer:flutter @linked @core @role_manager
  Scenario: A manager hands year close to an assigned accountant
    Given an accountant is assigned to the site
    When the manager views the closing year
    Then the year close action is hidden and the accountant handoff is explained

  @SC-07-17-24 @layer:flutter @linked @core @role_manager
  Scenario: A manager can retry when year-close authority is unavailable
    Given the site mode cannot be loaded
    When the manager views the closing year and retries
    Then the close action is offered only after authority is confirmed

  @SC-07-17-25 @layer:flutter @linked @core @role_manager
  Scenario: The year page closes the waiting months one by one
    Given a closing year has months waiting to be closed
    When the manager starts the waiting-month close shortcut
    Then the months are offered in turn, one confirmation each

  @SC-07-17-26 @layer:flutter @linked @core @role_accountant
  Scenario: Months before the system start collapse into one chip
    Given a fiscal year with eight months before the system start
    When the fiscal year page is shown on a phone
    Then those months are shown as one Sistem öncesi chip

  @SC-07-17-27 @layer:backend @linked @core @role_accountant
  Scenario: An ended open year starts closing on request
    Given a fiscal year ended and is still open
    When the accountant or fallback manager starts its year close
    Then the year becomes closing
    And starting it again changes nothing
    And a year that has not ended cannot start closing

  @SC-07-17-28 @layer:flutter @linked @core @role_accountant
  Scenario: The year page starts an ended open year
    Given a fiscal year ended and is still open
    When the accountant opens the year page
    Then the year close start action is shown
    And starting it moves the year to closing and opens the wizard
    And a year that has not ended shows no start action

  @SC-07-17-29 @layer:backend @linked @edge @role_accountant
  Scenario: Starting a year respects the pending short first year and existing years
    Given a site changed its fiscal year start month and has a pending effective start date
    And a stored earlier fiscal year overlaps the unadjusted window
    When the year is started for closing on request
    Then the short first year starts at the pending effective date
    And an unstored window that overlaps a stored year is refused
