@EPIC-11 @STORY-11-15
Feature: Collections workspace for late payers
  Late payers are managed by debt age, not by keeping periods open. The workspace lists every
  unit that owes money, with one amount per period, the aging bucket, the accrued late fee and
  the last reminder, and offers the collector the next action.

  @SC-11-15-01 @layer:backend @linked
  Scenario: The debtor list shows periods, aging bucket and late fee, and filters by period, block and bucket
    Given units that owe dues from several periods, one unit that has paid and one not yet due
    When the collector opens the workspace and applies the period, block and bucket filters
    Then each debtor shows one amount per period, the bucket of its oldest charge and the accrued late fee
    And owner and tenant liabilities for one unit appear in separate debtor rows
    And a tenant row without a linked tenant shows a generic tenant label
    And a filter keeps only the matching debtors and an unknown bucket is rejected

  @SC-11-15-02 @layer:backend @linked
  Scenario: Sending a reminder targets only the selected debtor's overdue balance
    Given a unit with overdue owner and tenant charges
    When the collector sends a reminder to the tenant
    Then the reminder is addressed to the tenant and contains only the tenant's overdue balance
    And the tenant's workspace row shows the reminder as the last reminder
    And repeating the same reminder on the same site day returns the existing notification without another delivery
    And the repeat is flagged as already sent
    And the unit has no reminder to send when nothing is overdue

  @SC-11-15-03 @layer:backend @linked
  Scenario: Promises to pay stay with each debtor on a shared unit
    Given a unit with open owner and tenant debts
    When the collector records promises for both debtors and a newer owner promise
    Then each debtor row shows only its own newest promise
    And a past date, a zero amount or a debtor without debt is rejected
    And a promise with more than two decimal places is rejected

  @SC-11-15-04 @layer:backend @linked
  Scenario: A case stage appears on its debtor row
    Given a unit with a payment plan and another unit with an open collection case
    When the collector advances the case to the notice stage
    Then the workspace row shows the case at NOTICE_SENT

  @SC-11-15-05 @layer:flutter @linked
  Scenario: The workspace screen lists debtors and offers the four actions
    Given the workspace returned two debtors
    When the collections tab is shown
    Then each debtor row offers reminder, promise, installment plan and legal actions

  @SC-11-15-06 @layer:flutter @linked
  Scenario: Collection actions identify the debtor and their overdue balance
    Given a tenant debtor row with 100 overdue and 900 current
    When the collector confirms a reminder, installment plan or legal handover
    Then reminder and legal confirmations name the tenant and show 100 as the overdue amount
    And the plan confirmation shows the stored open balance of 1000, excluding 50 in unposted fees
    And each request identifies the tenant as its debtor type

  @SC-11-15-08 @layer:flutter @linked
  Scenario: Opening a legal case routes to its staged process
    Given a tenant debtor row without a legal case
    When the collector confirms opening the legal process
    Then a case is created for the tenant
    And the finance desk opens on its collections stage controls

  @SC-11-15-07 @layer:flutter @linked
  Scenario: A failed filter reload cannot leave stale rows actionable
    Given the workspace has loaded debtor rows
    When a filter change fails to load
    Then the previous rows and their actions are hidden
    And the filter error offers a retry

  @SC-11-15-09 @layer:flutter @linked
  Scenario: Dismissing a filter picker keeps the current filter and All clears it
    Given the workspace is filtered by a period and a block
    When the collector dismisses either picker
    Then both active filters remain selected without reloading
    When the collector explicitly selects All for each filter
    Then each filter is cleared and the workspace reloads

  @SC-11-15-10 @layer:flutter @linked
  Scenario: Current balances do not offer overdue-only actions
    Given a tenant row has no overdue balance and another current row has an open case
    When the collector views their available actions
    Then reminder and legal-open actions are disabled for the debtor without overdue charges
    And the existing legal case can still be managed

  @SC-11-15-11 @layer:flutter @linked
  Scenario: A repeated reminder is not reported as sent
    Given a reminder was already sent to a debtor today
    When the manager sends it again from the aging list or the debtor card
    Then the manager is told one was already sent today and nothing new went out
    And a bulk reminder counts those debtors separately

  @SC-11-15-12 @layer:flutter @linked
  Scenario: The debtor card shows a new last reminder date without a reload
    Given a debtor card that shows no last reminder
    When the manager sends a reminder from the aging list above it
    Then the card shows the reminder date without a page reload

  @SC-11-15-13 @layer:flutter @linked @core @role_manager
  Scenario: Reminder and promise dates are shown in the Turkish day-month-year form
    Given a debtor who has been sent a reminder and has promised a payment
    When the manager views the collections workspace
    Then the debtor card shows the reminder date as day.month.year
    And it shows the payment promise date as day.month.year

  @SC-11-15-14 @layer:flutter @linked @core @role_manager
  Scenario: Payment promise form has margins and Turkish money on phones
    Given the screen is 375 pixels wide
    When the manager opens a payment promise
    Then the form is inset from the edges and the amount is shown in Turkish lira format

  @SC-11-15-15 @layer:backend @linked @role_manager
  Scenario: Reminders follow the person liable for each charge after an ownership change
    Given a former owner and a current owner each have overdue charges on the same unit
    When the manager sends an owner reminder
    Then each person is addressed for only their own overdue balance
    And a repeated request sends no additional reminders
    And a blocked recipient is reported as a partial delivery when another recipient was sent a reminder
    And the workspace uses the oldest due's recipient for its last reminder date

  @SC-11-15-16 @layer:flutter @linked @role_manager
  Scenario: Flat collection uses all open periods for the selected debtor
    Given a unit has open charges in several periods
    When the manager opens collection from the unit or dues row
    Then the selected debtor's full open balance is offered
    And changing the displayed dues month does not hide the unit actions

  @SC-11-15-17 @layer:flutter @linked
  Scenario: The dues screen re-reads its figures after a covering page
    Given the manager has the debt aging tab open
    When a page that covered it closes
    Then the flat figures and the collections workspace are requested again

  @SC-11-15-18 @layer:flutter @linked @core @role_manager
  Scenario: An existing debtor case opens the selected legal file
    Given a debtor row has an existing collection case
    When the manager opens case management on that row
    Then the selected case identifier is passed to the case view
    And the case view shows the selected file before other collections tools

  @SC-11-15-19 @layer:flutter @linked @role_manager
  Scenario: The first dues action is visible on a phone
    Given the manager opens the dues screen on a phone
    When the unit list is available
    Then the first unit's collection action is visible without scrolling
    And the manager can expand the other dues operations

  @SC-11-15-20 @layer:backend @linked @edge @role_manager
  Scenario: Periods without a legal basis are listed in date order
    Given overdue dues of September, October and November
    When the collections workspace is read
    Then the periods are listed by date

  @SC-11-15-21 @layer:backend @linked @core @role_manager
  Scenario: The workspace splits open debt by the person liable for each charge
    Given a former owner and a current owner each have open charges on the same unit
    When the collections workspace is read
    Then the owner row lists each person's share separately
    And the shares add up to the row's total outstanding
