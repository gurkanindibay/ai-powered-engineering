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
    And a filter keeps only the matching debtors and an unknown bucket is rejected

  @SC-11-15-02 @layer:backend @linked
  Scenario: Sending a reminder targets only the selected debtor's overdue balance
    Given a unit with overdue owner and tenant charges
    When the collector sends a reminder to the tenant
    Then the reminder is addressed to the tenant and contains only the tenant's overdue balance
    And the tenant's workspace row shows the reminder as the last reminder
    And the unit has no reminder to send when nothing is overdue

  @SC-11-15-03 @layer:backend @linked
  Scenario: A promise to pay is recorded and the newest promise is shown
    Given a unit with an open debt
    When the collector records a promise to pay and then a newer one
    Then the workspace shows the newer promise for the unit
    And a past date, a zero amount or a unit without debt is rejected

  @SC-11-15-04 @layer:backend @linked
  Scenario: A payment plan and a legal case show on the debtor row
    Given a unit with a payment plan and another unit with an open collection case
    When the collector opens the workspace
    Then each row shows its plan or the stage of its case

  @SC-11-15-05 @layer:flutter @linked
  Scenario: The workspace screen lists debtors and offers the four actions
    Given the workspace returned two debtors
    When the collections tab is shown
    Then each debtor row offers reminder, promise, installment plan and legal actions

  @SC-11-15-06 @layer:flutter @linked
  Scenario: Collection actions identify the debtor and its balance
    Given a tenant debtor row with an overdue balance
    When the collector confirms an installment plan or legal handover
    Then the confirmation names the tenant and the tenant's balance
    And each request identifies the tenant as its debtor type

  @SC-11-15-07 @layer:flutter @linked
  Scenario: A failed filter reload cannot leave stale rows actionable
    Given the workspace has loaded debtor rows
    When a filter change fails to load
    Then the previous rows and their actions are hidden
    And the filter error offers a retry
