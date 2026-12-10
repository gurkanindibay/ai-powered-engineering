@EPIC-07 @STORY-07-12
Feature: Billing period lifecycle and close
  A closed period's figures never change; later corrections go to the open period.

  @SC-07-12-79 @layer:backend @linked @core @role_manager
  Scenario: RO-5 Closing history preserves each version within its site
    Given a month has been closed and subsequently reopened
    When the month is closed again with changed figures
    Then both snapshot versions remain readable in order
    And another site cannot read the history

  @SC-07-12-80 @layer:flutter @linked @core @role_manager
  Scenario: DP-8 The closed month separates frozen figures from later activity
    Given a closed month has a closing record and later collections
    When the manager opens the closed month page
    Then frozen figures and live figures appear in separate sections

  @SC-07-12-81 @layer:flutter @linked @core @role_manager
  Scenario: UX-5 The closed month shows review and differences between versions
    Given a month has two closing records and has been reviewed
    When the manager opens the closed month page
    Then the review status and both closing records are visible
    And the later record shows its difference from the earlier one

  @SC-07-12-38 @layer:backend @linked @core @role_manager
  Scenario: Only the documented T1 through T7 month transitions are allowed
    Given a month is in any lifecycle state
    When one of the T1 through T7 transition commands is applied
    Then its documented destination state is returned
    And every other command is refused

  @SC-07-12-39 @layer:backend @linked @core @role_manager
  Scenario: Auditor approval moves a closed month to REOPENED
    Given a closed month has a pending reopen request
    When an authorized auditor approves the request
    Then the month state is REOPENED
    And the reopened month keeps its prior snapshot

  @SC-07-12-40 @layer:backend @linked @core @role_auditor
  Scenario: Review status changes without changing the closed month state
    Given a closed month is awaiting review
    When the auditor marks the month Reviewed
    Then its review status is Reviewed
    And its month state remains CLOSED

  @SC-07-12-41 @layer:backend @linked @core @role_manager
  Scenario: Only the requester can withdraw a pending reopen request
    Given a manager requested to reopen a closed month
    When another manager attempts to withdraw the request
    Then the request remains PENDING
    When the requester withdraws the request
    Then its status is WITHDRAWN

  @SC-07-12-42 @layer:backend @linked @core @role_manager
  Scenario: Manual accrual preserves an approved reopened month
    Given a closed month has been reopened by an approved request
    And its review status is Reviewed
    When a manager manually accrues that month
    Then its month state remains REOPENED in memory and PostgreSQL
    And its review status remains Reviewed

  @SC-07-12-43 @layer:backend @linked @edge @role_auditor
  Scenario: Auditor review notes are limited to 500 characters
    Given a closed month is awaiting review
    When an auditor submits a review note longer than 500 characters
    Then the review is rejected as invalid
    And the month remains awaiting review

  @SC-07-12-44 @layer:backend @linked @core @role_auditor
  Scenario: Period review serializes with lifecycle mutations
    Given a transaction holds the site's period lifecycle lock
    When an auditor reviews a closed month
    Then the review waits for the lifecycle transaction to finish
    And the review status compare-and-set remains enforced

  @SC-07-12-45 @layer:backend @linked @core @role_manager
  Scenario: FY-1 allows only the documented Y1 through Y6 year transitions
    Given a fiscal year is in any lifecycle state
    When one of the Y1 through Y6 transition commands is applied
    Then its documented destination state is returned
    And every other transition is refused

  @SC-07-12-46 @layer:backend @linked @core @role_manager
  Scenario: FY-7 defaults to calendar years and schedules Y1 at the configured boundary
    Given a site uses the default January fiscal year start
    When the fiscal year ends on December 31
    Then Y1 starts on January 1
    When a site uses April as its fiscal year start
    Then its year runs from April 1 through March 31

  @SC-07-12-47 @layer:backend @linked @core @role_manager
  Scenario: FY-2 Y5 voids the year snapshot and audit signature on approved reopen
    Given a fiscal year is CLOSED or AUDITED with a closed month
    When an approved reopen is recorded for that month
    Then the fiscal year returns to OPEN
    And its snapshot and audit signature are marked void
    And a LOCKED fiscal year refuses the reopen

  @SC-07-12-48 @layer:backend @linked @edge @role_manager
  Scenario: FY-7 changes at the boundary preserve Y1 in either scheduler order
    Given the current fiscal year ends today and no other fiscal year is OPEN or CLOSING
    When the manager changes the fiscal year start month before the scheduler runs
    Then Y1 starts for the ending year under the previous start month
    And the new setting takes effect today
    When the scheduler runs for today's boundary
    Then it does not create a duplicate year transition
    Given the scheduler has already started Y1 for today's ending year
    When the manager changes the fiscal year start month
    Then the same CLOSING year is reused
    And the first year under the new setting is short

  @SC-07-12-14 @layer:backend @linked @core @role_manager
  Scenario: Closing a month is blocked while an earlier period remains open
    Given period "2026-10" and period "2026-11" are open
    When the manager closes period "2026-11"
    Then the request is rejected with status 409

  @SC-07-12-15 @layer:backend @linked @core @role_manager
  Scenario: Close through closes periods in chronological order
    Given periods "2026-10" and "2026-11" are open
    When the manager closes through period "2026-11"
    Then period "2026-10" closes before period "2026-11"

  @SC-07-12-34 @layer:backend @linked @edge @role_manager
  Scenario: A reopen request is refused while a later month is closed
    Given periods "2026-10" and "2026-11" are closed
    When the manager requests to reopen period "2026-10"
    Then the request is rejected with status 409
    And no reopen request is stored
    And a reopen request for period "2026-11" is accepted

  @SC-07-12-35 @layer:flutter @linked @core @role_manager
  Scenario: Only the newest closed month offers a reopen request
    Given periods "2026-09" and "2026-10" are closed
    When the manager views the billing period list
    Then only period "2026-10" offers a reopen request
    And period "2026-09" explains that "2026-10" must be reopened first

  @SC-07-12-36 @layer:flutter @linked @core @role_manager
  Scenario: Closing a later month names the earlier open months it closes first
    Given periods "2026-11" and "2026-12" are open
    When the manager views period "2026-12"
    Then its close action closes "2026-11" first and says so before confirming

  @SC-07-12-37 @layer:flutter @linked @core @role_manager
  Scenario: The period overview follows the selected month and summarises every period
    Given the site has open and closed billing periods with collections
    When the manager selects a month on the dues screen
    Then the overview shows that month's status, figures and next step
    And it still shows the status counts and the totals of every period
    When the manager picks another month on the overview's month timeline
    Then the overview switches to that month while the totals stay the same
    And the period actions open on a separate full-screen page from the overview

  @SC-07-12-16 @layer:backend @linked @core @role_manager
  Scenario: Automatic close is off by default and follows the configured day
    Given automatic billing period close is disabled for the site
    And period "2026-10" is open
    When the scheduler runs on "2026-11-10" with auto-close day 10
    Then period "2026-10" remains open
    When the manager enables automatic close on "2026-11-10"
    And the scheduler runs on "2026-11-10"
    Then period "2026-10" remains open until a successful reminder has been delivered for three days

  @SC-07-12-22 @layer:backend @linked @edge @role_manager
  Scenario: Automatic close waits after a missed or late advance reminder
    Given automatic close is enabled on "2026-11-10" with close day 10
    And period "2026-10" is open with no successful reminder
    When the scheduler runs on "2026-11-10"
    Then period "2026-10" remains open
    When a successful manager reminder is queued on "2026-11-10"
    And the scheduler runs on "2026-11-12"
    Then period "2026-10" remains open
    When the scheduler runs on "2026-11-13"
    Then period "2026-10" is closed by the system

  @SC-07-12-17 @layer:backend @linked @edge @role_manager
  Scenario: Automatic close leaves an approved reopened month open for corrections
    Given period "2026-10" was automatically closed and later reopened with approval
    When the automatic close scheduler runs again after its configured day
    Then period "2026-10" remains open for corrections

  @SC-07-12-18 @layer:backend @linked @edge @role_manager
  Scenario: Automatic close catches up earlier open months before its target
    Given period "2026-10" and due month "2026-11" are open
    When the automatic close scheduler runs for "2026-11"
    Then October closes before November
    And both periods are closed

  @SC-07-12-19 @layer:backend @linked @edge @role_manager
  Scenario: Manual accrual warns when it exceeds the open period limit
    Given one billing period is open and the maximum open periods is one
    When a manager manually accrues another month
    Then the managers receive a warning for the newly accrued month

  @SC-07-12-32 @layer:backend @linked @edge @role_manager
  Scenario: Topping up an already open month does not send a period-opening warning
    Given the open period limit is exceeded and month "2026-10" is already open
    When a manager manually accrues dues for another eligible unit in "2026-10"
    Then no new open-period warning is sent for "2026-10"

  @SC-07-12-29 @layer:backend @linked @edge @role_manager
  Scenario: Closing and reopening serialize against same-site period changes
    Given November is closed with a pending reopen request and December is open
    When a manager approves the November reopen while another manager closes December
    Then the transitions serialize and cannot leave November open while December is closed
    And an earlier month cannot be accrued after December closes

  @SC-07-12-30 @layer:backend @linked @edge @role_manager
  Scenario: Closing includes a same-month accrual that commits before the close lock
    Given a billing period has existing dues and a same-month accrual is waiting for the lifecycle lock
    When the accrual commits before the close transaction
    Then the frozen snapshot includes the committed dues

  @SC-07-12-31 @layer:backend @linked @edge @role_manager
  Scenario: A late successful close reminder still gets three days before automatic close
    Given automatic close is enabled with close day 10
    And managers receive the successful reminder on "2026-11-10"
    When the scheduler runs on "2026-11-12"

    Then the period remains open
    When the scheduler runs on "2026-11-13"
    Then the period closes

  @SC-07-12-01 @layer:backend @linked @core @role_manager
  Scenario: Closing a period shows its summary and stores a snapshot
    Given period "2026-10" is open with 16800.00 accrued and 14000.00 collected
    When the manager closes period "2026-10"
    Then the summary shows accrued 16800.00, collected 14000.00 and outstanding 2800.00
    And the period status is CLOSED

  @SC-07-12-02 @layer:backend @linked @core @role_manager
  Scenario: EC-1 CL-2 a bank payment collects a closed-month debt and keeps its closed-month value date
    Given period "2026-10" is closed and unit "B-3" owes 1400.00 for it
    When 1400.00 is received for unit "B-3" on "2026-11-03" with value date "2026-10-31"
    Then the liability of period "2026-10" is paid
    And the payment is booked in period "2026-11"
    And the receipt retains value date "2026-10-31"

  @SC-07-12-97 @layer:backend @linked @core @role_manager
  Scenario: EC-1 a reconciled bank line with a closed-month value date is booked today
    Given period "2026-10" is closed and unit "B-3" owes 500.00 for it
    And a bank statement line arrives today with value date "2026-10-20"
    When the manager assigns and confirms the bank statement line
    Then the payment is booked on today's date and settles the October liability
    And the receipt retains value date "2026-10-20"

  @SC-07-12-98 @layer:backend @linked @core @role_manager
  Scenario: DP-2 a bank payment confirmed late retains its open-month arrival date for penalties
    Given period "2026-12" is open and unit "B-3" owes 500.00 due on "2026-12-07"
    And a bank statement line arrived on "2026-12-05"
    When the manager assigns and confirms the bank statement line on "2026-12-10"
    Then the payment date is "2026-12-05"
    And no late fee is charged for the confirmation delay

  @SC-07-12-95 @layer:backend @linked @edge @role_manager
  Scenario: EC-2 RC-1 refuses a payment dated inside a closed month with a prefilled alternative
    Given period "2026-10" is closed and unit "B-3" owes 1400.00 for it
    When the manager records 1400.00 cash for unit "B-3" dated "2026-10-20"
    Then the request is rejected with status 409 and code "RC-1"
    And the refusal identifies rule "CL-1" and offers today's payment date with value date "2026-10-20"
    And the liability remains unpaid

  @SC-07-12-03 @layer:backend @linked @core @role_manager
  Scenario: A correction to a closed period is booked in the open period
    Given period "2026-10" is closed and period "2026-11" is open
    When a credit note of 200.00 on a liability of period "2026-10" is approved
    Then the credit note is booked in period "2026-11" with a reference to period "2026-10"
    And the account report for period "2026-10" is unchanged

  @SC-07-12-04 @layer:backend @linked @edge @role_manager
  Scenario: EC-4 RC-3 refuses accrual into a closed period with the supplementary-charge alternative
    Given period "2026-10" is closed
    When the manager accrues period "2026-10" for a newly added unit
    Then the request is rejected with status 409 and code "RC-3"
    And the refusal identifies rule "CL-1" and links to a supplementary charge in the open period

  @SC-07-12-96 @layer:backend @linked @edge @role_manager
  Scenario: EC-5 RC-3 refuses accrual into a period earlier than a closed month
    Given period "2026-10" is open and period "2026-11" is closed
    When the manager accrues period "2026-10"
    Then the request is rejected with status 409 and code "RC-3"
    And the refusal identifies rule "CL-1" and offers a supplementary charge in the open period

  @SC-07-12-05 @layer:backend @linked @edge @role_manager
  Scenario: Reopening a period needs a second approver
    Given period "2026-10" is closed
    When the manager requests to reopen it with reason "missed invoice"
    Then the period stays CLOSED until a second manager approves
    And the reopening is recorded in the audit list

  @SC-07-12-06 @layer:backend @linked @edge @role_manager
  Scenario: Late-fee catch-up after close is booked in the open period
    Given period "2026-10" is closed and period "2026-11" is open
    And the daily late-fee job has not run for liabilities due in October
    When the job catches up the missed October days
    Then October's closed trial balance remains equal to its saved snapshot
    And the caught-up fees are booked in November
    And the current trial balance receivable matches the dashboard total

  @SC-07-12-07 @layer:backend @linked @edge @role_manager
  Scenario: Backdated-payment penalty reevaluation is booked in the open period
    Given period "2026-10" is closed and period "2026-11" is open
    And an October liability has a late fee accrued after its value date
    When a payment backdated to October reevaluates its late fee
    Then the penalty reevaluation adjustment is dated in November
    And October's closed trial balance remains equal to its saved snapshot

  @SC-07-12-08 @layer:flutter @linked @edge @role_manager
  Scenario: Submitting the reopen request dialog closes it cleanly
    Given period "2026-10" is closed and the manager opens the reopen request dialog
    When the manager enters a reason and submits the request
    Then the dialog closes without a framework error

  # Pending: enforced by scripts/schema_integrity_check.py (V58); no GUI step yet
  @SC-07-12-09 @pending @edge @role_manager
  Scenario: A billing period can only hold a status the application understands
    Given a billing period is stored
    When a status other than DRAFT, OPEN or CLOSED is written
    Then the database rejects the change

  @SC-07-12-10 @layer:flutter @linked @core @role_manager
  Scenario: The close dialog shows the period summary and the carry-forward notice
    Given period "2026-10" is open with accrued, collected and outstanding dues
    When the manager opens the close dialog for the period
    Then the dialog shows accrued, collected, outstanding and the number of units owing
    And it states that unpaid dues carry forward and late payments are booked in the open month

  @SC-07-12-11 @layer:backend @linked @edge @role_manager
  Scenario: An expense dated in a closed month is booked in the open period
    Given period "2026-10" is closed and period "2026-11" is open
    When an expense invoice dated in October is approved
    Then October's closed trial balance remains equal to its saved snapshot
    And the expense is booked in November
    And the current trial balance includes the expense

  @SC-07-12-12 @layer:backend @linked @edge @role_manager
  Scenario: A backdated expense payment is booked in the open period
    Given period "2026-10" is closed and period "2026-11" is open
    And an approved expense invoice dated in October
    When the payment is recorded with a payment date in October
    Then October's closed trial balance remains equal to its saved snapshot
    And the payment is booked in November

  @SC-07-12-13 @layer:backend @linked @core @role_manager
  Scenario: A late payment shows against the closed period and reduces what is open today
    Given period "2026-10" is closed with 14,000.00 collected and 2,800.00 outstanding
    When the owner of an October liability pays 1,400.00 after the close
    Then the period collection shows 1,400.00 collected after close and 14,000.00 collected by close
    And the current outstanding of the period is reduced by the payment
    And the period snapshot still shows 14,000.00 collected and 2,800.00 outstanding

  @SC-07-12-33 @layer:flutter @linked @core @role_manager
  Scenario: The period matrix refreshes and identifies late fees after collection changes
    Given the manager is viewing a closed billing period with live collection figures
    When a payment or reversal changes the period's collections
    Then the period matrix reloads its figures without a period status change
    And late fees paid after close are shown separately under collections after close

  @SC-07-12-23 @layer:backend @linked @core @role_manager
  Scenario: A pending reopen request is listed and approved by a second manager
    Given period "2026-10" is closed and manager A has requested a reopen
    When manager B lists the pending reopen requests
    Then the request is listed with its reason
    And manager B approves it and the period becomes open again
    And the request no longer appears in the pending list

  @SC-07-12-24 @layer:backend @linked @edge @role_manager
  Scenario: The requester cannot approve while the site has another manager
    Given period "2026-10" is closed and manager A has requested a reopen
    And the site has another manager
    When manager A approves their own request
    Then the approval is refused and the period stays closed

  @SC-07-12-25 @layer:backend @linked @edge @role_manager
  Scenario: A sole manager can approve their own reopen request
    Given period "2026-10" is closed and the only manager has requested a reopen
    And the manager changes their email after requesting it
    When the same manager approves the request
    Then the period is open again
    And the decision keeps the original reason and is audited as self-approved

  @SC-07-12-26 @layer:flutter @linked @core @role_manager
  Scenario: A period with a pending reopen request shows a reopen pending badge
    Given period "2026-10" is closed and has a pending reopen request
    When the manager views the billing period list
    Then the period row shows the reopen pending badge
    And another reopen request cannot be started for it

  @SC-07-12-27 @layer:flutter @linked @edge @role_manager
  Scenario: The reopen dialog says late payments and corrections need no reopen
    Given period "2026-10" is closed
    When the manager opens the reopen request dialog
    Then the dialog states that late payments and corrections are booked in the open month

  @SC-07-12-28 @layer:flutter @linked @core @role_manager
  Scenario: The approvals inbox lists pending reopen requests for a decision
    Given a pending reopen request exists for period "2026-10"
    When the manager opens the requests section of the finance hub
    Then the request is listed with its reason
    And approving it sends the decision and removes it from the inbox

  @SC-07-12-20 @layer:backend @linked @edge @role_manager
  Scenario: Reopening a closed period does not redate an expense already booked in the open month
    Given an October-dated expense is booked in November while October is closed
    When two different managers reopen October
    Then the expense remains booked in November
    And October's trial balance remains equal to its saved snapshot

  @SC-07-12-62 @layer:backend @linked @edge @role_manager
  Scenario: C9 warning requires a reason and stores it with the close snapshot
    Given period "2026-10" has an unresolved debt dispute
    When the manager accepts the C9 warning with reason "Reviewed with the resident"
    Then period "2026-10" closes
    And the reason is recorded with the immutable close snapshot

  # Pending: automated backend fixture coverage for C1 through C10 is being added.
  @SC-07-12-63 @layer:backend @linked @pending @role_manager
  Scenario: C1 blocks closing before the month ends in the site's time zone
    Given period "2026-10" is open and the site's local date is "2026-10-31"
    When the manager evaluates the close checks
    Then C1 blocks closing

  # Pending: automated backend fixture coverage for C1 through C10 is being added.
  @SC-07-12-64 @layer:backend @linked @pending @role_manager
  Scenario: C2 blocks closing while an earlier month remains open
    Given periods "2026-09" and "2026-10" are open
    When the manager evaluates the close checks for "2026-10"
    Then C2 blocks closing

  # Pending: automated backend fixture coverage for C1 through C10 is being added.
  @SC-07-12-65 @layer:backend @linked @pending @role_manager
  Scenario: C3 blocks closing when an active unit has no monthly accrual
    Given a unit has an active occupancy in period "2026-10"
    And no accrual exists for that unit in period "2026-10"
    When the manager evaluates the close checks
    Then C3 blocks closing

  # Pending: automated backend fixture coverage for C1 through C10 is being added.
  @SC-07-12-66 @layer:backend @linked @pending @role_manager
  Scenario: C4 blocks closing while an earlier month has a pending reopen request
    Given period "2026-09" has a pending reopen request
    And period "2026-10" is open
    When the manager evaluates the close checks for "2026-10"
    Then C4 blocks closing

  # Pending: automated backend fixture coverage for C1 through C10 is being added.
  @SC-07-12-67 @layer:backend @linked @pending @role_manager
  Scenario: C5 blocks unresolved bank lines only when a bank account is connected
    Given period "2026-10" has an unmatched bank line
    When the manager evaluates the close checks
    Then C5 blocks closing if the site has a connected bank account
    And C5 passes if the site has no connected bank account

  # Pending: automated backend fixture coverage for C1 through C10 is being added.
  @SC-07-12-68 @layer:backend @linked @pending @role_manager
  Scenario: C6 blocks closing while a dated payment is waiting for allocation
    Given period "2026-10" has a payment waiting for allocation
    When the manager evaluates the close checks
    Then C6 blocks closing

  # Pending: automated backend fixture coverage for C1 through C10 is being added.
  @SC-07-12-69 @layer:backend @linked @pending @role_manager
  Scenario: C7 warning can be accepted with a written reason
    Given period "2026-10" has a correction waiting for approval
    When the manager accepts the C7 warning with a reason
    Then the close snapshot records the C7 reason

  # Pending: automated backend fixture coverage for C1 through C10 is being added.
  @SC-07-12-70 @layer:backend @linked @pending @role_manager
  Scenario: C8 warning can be accepted with a written reason
    Given period "2026-10" has an expense waiting for approval
    When the manager accepts the C8 warning with a reason
    Then the close snapshot records the C8 reason

  # Pending: automated backend fixture coverage for C1 through C10 is being added.
  @SC-07-12-71 @layer:backend @linked @pending @role_manager
  Scenario: C10 blocks closing when the trial balance is not balanced
    Given period "2026-10" has an unbalanced trial balance
    When the manager evaluates the close checks
    Then C10 blocks closing

  @SC-07-12-72 @layer:backend @linked @core @role_manager
  Scenario: YC1 blocks the year close evaluation while a month is open
    Given fiscal year "2026" has an open or missing month
    When the accountant evaluates the year close checks
    Then YC1 blocks the year close evaluation
    And the evaluation returns all six year checks

  # Pending: fiscal year close checks need integration with the fiscal-year lifecycle.
  @SC-07-12-73 @layer:backend @linked @pending @role_manager
  Scenario: YC2 blocks year close while a reopen request is pending
    Given fiscal year "2026" has a month with a pending reopen request
    When the accountant evaluates the year close checks
    Then YC2 blocks year close

  # Pending: fiscal year close checks need integration with the fiscal-year lifecycle.
  @SC-07-12-74 @layer:backend @linked @pending @role_manager
  Scenario: YC3 blocks year close when a bank account does not reconcile
    Given a site bank account has a year-end balance difference
    When the accountant evaluates the year close checks
    Then YC3 blocks year close

  # Pending: fiscal year close checks need integration with the fiscal-year lifecycle.
  @SC-07-12-75 @layer:backend @linked @pending @role_manager
  Scenario: YC4 blocks year close when reserve or project balances disagree
    Given reserve fund or capital project balances do not match the ledger
    When the accountant evaluates the year close checks
    Then YC4 blocks year close

  # Pending: fiscal year close checks need integration with the fiscal-year lifecycle.
  @SC-07-12-76 @layer:backend @linked @pending @role_manager
  Scenario: YC5 warning lists missing auditor reviews and requires a reason
    Given a fiscal year has a review interval without an auditor review
    When the accountant accepts the YC5 warning with a reason
    Then the year close snapshot records the YC5 reason
    And the missing review is listed as a finding

  # Pending: fiscal year close checks need integration with the fiscal-year lifecycle.
  @SC-07-12-77 @layer:backend @linked @pending @role_manager
  Scenario: YC6 warns when the next year's operating budget draft is missing
    Given fiscal year "2026" has no operating budget draft for "2027"
    When the accountant evaluates the year close checks
    Then YC6 warns and requires a written reason to continue
  @SC-07-12-49 @layer:backend @linked @edge @role_manager
  Scenario: FY-7 refuses a midyear change after billing starts even before the first Y1 row
    Given a site has closed billing periods but no persisted fiscal year row
    When the manager changes the fiscal year start month away from the year boundary
    Then the change is refused
    And the fiscal year start month remains unchanged

  @SC-07-12-50 @layer:backend @linked @edge @role_manager
  Scenario: FY-7 a site with no billing periods changes its fiscal year start month on any day
    Given a site has no billing periods and no fiscal year row
    When the manager changes the fiscal year start month away from the year boundary
    Then the new start month is saved

  @SC-07-12-51 @layer:backend @linked @edge @role_manager
  Scenario: RC-8 a reopen request in a locked fiscal year is refused when it is made
    Given period "2026-10" is closed and fiscal year "2026" is locked
    When the manager requests to reopen period "2026-10"
    Then the request is rejected with code "RC-8"
    And no reopen request is recorded

  # Pending: The full close-through recovery journey lacks an automated widget test.
  @SC-07-12-78 @layer:flutter @pending @edge @role_manager
  Scenario: Close through stops when a later period has new warnings
    Given a manager reviews closing multiple open billing periods
    When an earlier period closes and a later period has a new warning
    Then the manager is told that some periods may have closed
    And the manager is asked to reopen the close page to review new warnings

  @SC-07-12-82 @layer:backend @linked @core @role_manager
  Scenario: RT-1 Responsibility transfer posts credit and new debt in the open month linked to the closed month and moves paid parts to advance
    Given period "2026-11" is closed with a paid owner operational liability of 1500.00
    And period "2026-12" is open
    When a responsibility transfer of 750.00 to the tenant is requested and approved by a second manager
    Then the closed "2026-11" snapshot remains unchanged
    And 750.00 moves to the owner's advance balance
    And a new tenant debt of 750.00 is posted in "2026-12" linked to "2026-11"

  @SC-07-12-83 @layer:backend @linked @edge @role_manager
  Scenario: CR-3 Four-eyes is enforced on responsibility transfer approval
    Given a manager requested a responsibility transfer for a closed month
    When the same manager tries to approve the responsibility transfer
    Then the approval is rejected with status 403

  @SC-07-12-84 @layer:backend @linked @core @role_manager
  Scenario: OC-2 EC-7 RS-1 Back-dated tenant move-in into a closed month creates a responsibility transfer without changing the closed snapshot
    Given period "2026-11" is closed with the owner billed 1500.00
    When a tenant move-in effective "2026-11-16" is recorded and the responsibility transfer is approved
    Then the closed "2026-11" snapshot remains unchanged
    And the tenant owes 750.00 in the open month for their occupied days

  @SC-07-12-85 @layer:backend @linked @core @role_manager
  Scenario: OC-4 Back-dated tenant move-out into a closed month creates a responsibility transfer for owner days without changing the closed snapshot
    Given period "2026-11" is closed with the tenant billed 1500.00
    When a tenant move-out effective "2026-11-16" is recorded
    Then a responsibility transfer of 750.00 to the owner is requested

  @SC-07-12-86 @layer:backend @linked @core @role_manager
  Scenario: OC-6 Sale dated in a closed month keeps closed-month operational debts with the seller
    Given period "2026-11" is closed with an owner operational liability
    When a title transfer effective "2026-11-16" is recorded
    Then no operational split or responsibility transfer is created for "2026-11"

  @SC-07-12-87 @layer:backend @linked @core @role_manager
  Scenario: EC-8 RS-2 Late-recorded sale moves post-transfer capital installments to the buyer by responsibility transfer unless seller-pays override is approved
    Given period "2026-11" is closed with a pre-sale and a post-sale capital installment billed to the seller
    When a title transfer effective "2026-11-10" is recorded without an approved seller-pays override
    Then the pre-sale capital installment stays with the seller
    And the post-sale capital installment moves to the buyer via responsibility transfer in the open month

  @SC-07-12-88 @layer:backend @linked @edge @role_manager
  Scenario: RC-5 Closed-month responsibility transfer refuses when no open month exists to post into
    Given both "2026-11" and the current month "2026-12" are closed
    When a second manager tries to approve a responsibility transfer for "2026-11"
    Then the approval is refused with RC-5

  @SC-07-12-89 @layer:backend @linked @core @role_manager
  Scenario: DP-6 EC-3 Reversing a closed-month payment dated today reopens its debts, lowers collected-after-close, and leaves the closing snapshot untouched
    Given period "2026-11" is closed with a settled payment included in the closing snapshot
    When that payment is reversed in open period "2026-12"
    Then the reversal receipt is dated today
    And the settled liability reopens and collected_after_close decreases while the closing snapshot stays unchanged

  @SC-07-12-90 @layer:backend @linked @core @role_manager
  Scenario: CR-5 PY-2 Reassigning a payment to another unit requires four-eyes approval and posts reversal and replacement dated today
    Given a settled payment on unit A
    When manager 1 requests reassignment to unit B and manager 2 approves it
    Then the same actor cannot approve their own reassignment request
    And unit A's payment is reversed today and a replacement payment dated today settles unit B's liability

  @SC-07-12-91 @layer:backend @linked @core @role_manager
  Scenario: DP-3 CR-5 Payment reassignment settles chosen debts first and allocates FIFO with late fee before principal across closed months
    Given a target unit with a closed-month debt bearing late fee and an open-month debt
    When a reassigned payment targets chosen debts or uses default FIFO allocation
    Then chosen debts are settled first and otherwise oldest closed-month late fee before principal is settled

  @SC-07-12-92 @layer:backend @linked @edge @role_manager
  Scenario: DP-4 DP-5 PY-1 Reassignment enforces single debtor type and credits overpayment to target payer advance
    Given a tenant debtor liability and an owner reassignment target
    When reassignment mixes debtor types it is refused with DP-4
    And when a valid reassignment exceeds open debt the surplus goes to the target payer advance

  @SC-07-12-93 @layer:backend @linked @edge @role_manager
  Scenario: RC-6 Changing a payment dated in a closed month in place is refused with RC-6
    Given a payment receipt issued in closed period "2026-11"
    When an operator attempts to edit that payment in place
    Then the action is refused with RC-6

  @SC-07-12-94 @layer:backend @linked @edge @role_manager
  Scenario: LV-3 Reversal is blocked while a leaver's advance is reserved for a pending four-eyes exit settlement
    Given a unit with an overpayment advance reserved by a pending exit settlement
    When an operator attempts to reverse the payment that created that advance
    Then the reversal is refused until the exit settlement reservation is released

  @SC-07-12-59 @layer:backend @linked @core @role_manager
  Scenario: RC-1 RC-2 RC-3 RC-4 RC-5 RC-6 RC-7 RC-8 RC-9 RC-10 Refusal catalogue covers every RC code with Turkish copy and an offered alternative
    Given the period refusal catalogue
    When each code from RC-1 through RC-10 is resolved
    Then every entry provides a non-empty Turkish message, rule ID, and offered alternative

  @SC-07-12-60 @layer:backend @linked @core @role_manager
  Scenario: RC-3 RC-7 RC-8 RC-9 RC-10 Backend period refusals carry canonical RC codes in API errors
    Given closed, locked-year, or out-of-order billing periods
    When a blocked period transition or closed-period accrual is attempted
    Then the backend returns a conflict error prefixed with the matching RC-N code

  @SC-07-12-61 @layer:flutter @linked @core @role_manager
  Scenario: UX-2 FB-3 Flutter refusal catalogue maps backend RC codes to Turkish copy and alternative action labels
    Given a backend error carrying an RC-1 through RC-10 code
    When the Flutter UI resolves the refusal message
    Then it displays the matching Turkish refusal string and offered alternative action label

  @SC-07-12-58 @layer:backend @linked @core @role_manager
  Scenario: CL-2 Closed month allows late-fee accrual, prior-period adjustments, reading, and export without altering the close snapshot
    Given closed period "2026-11" with an unpaid overdue liability
    When late fees accrue and period summary and collection figures are read
    Then late fees accrue and the closing snapshot remains unchanged

  @SC-07-12-21 @layer:backend @linked @core @role_manager
  Scenario: RC-2 CL-1 Expense dated in a closed or locked month is refused unless posted in the open month with reference
    Given closed period "2026-11" and open period "2026-12"
    When an expense dated "2026-11-20" is created without post_in_open_month
    Then it is refused with RC-2 and offering the open-month booking date
    And when retried with post_in_open_month true it books in "2026-12" keeping invoice_date "2026-11-20"

  @SC-07-12-52 @layer:backend @linked @edge @role_manager
  Scenario: RC-4 CL-1 Editing or cancelling a closed-month debt in place is refused with correction request alternative
    Given a debt belonging to closed period "2026-11"
    When an in-place edit or cancellation is attempted
    Then it is refused with RC-4 offering the correction request alternative

  @SC-07-12-53 @layer:backend @linked @edge @role_manager
  Scenario: RC-5 CL-1 RT-1 Move-out or sale dated in a closed month is refused with prefilled responsibility transfer alternative
    Given closed period "2026-11"
    When a move-out or sale effective "2026-11-15" is checked for in-place change
    Then it is refused with RC-5 offering a prefilled responsibility transfer

  @SC-07-12-54 @layer:backend @linked @core @role_manager
  Scenario: EC-15 Late-fee accrual applies from the accrual date without recalculating closed snapshots
    Given closed period "2026-11" with a frozen snapshot and an unpaid debt
    When late fees are planned for a date after close
    Then the new accrual applies from the change date and the closed snapshot is untouched

  @SC-07-12-55 @layer:backend @linked @edge @role_manager
  Scenario: EC-16 Unit deletion or merge is refused while open debts exist in any non-LOCKED month
    Given a unit with an open debt in a Closed or Active period
    When unit deletion or merge is checked
    Then it is refused with EC-16
    And once the period is LOCKED or the debt is paid deletion is allowed

  @SC-07-12-56 @layer:backend @linked @core @role_manager
  Scenario: EC-1 Bank incoming webhook retains optional signed value_date while booking today
    Given a signed bank incoming webhook payload with value_date in closed period "2026-11"
    When the webhook is processed
    Then the payment is booked today and retains the bank value_date

  @SC-07-12-57 @layer:backend @linked @core @role_manager
  Scenario: FB-3 Structured period refusal carries RC code, rule ID, and prefilled alternative
    Given a structured PeriodRefusal for RC-2
    When formatted as a conflict message
    Then it includes the RC code, rule ID, message, and alternative action


  @SC-07-12-99 @layer:flutter @linked @edge @role_manager
  Scenario: UX-1 Reopened and locked months keep their distinct lifecycle states
    Given reopened, locked and unrecognised billing period states
    When the manager views period actions
    Then reopened months can close and locked or unrecognised months cannot be changed
    And a later reopened month prevents an earlier closed month from reopening
