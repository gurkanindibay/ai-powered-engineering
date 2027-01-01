@EPIC-09 @STORY-09-03
Feature: Debt aging, delinquency tracking and sub-ledger statement
  Tenant and property owner each get a separate itemized sub-ledger statement,
  and overdue dues are aged into delinquency buckets.

  @SC-09-03-01 @GUI-09-03 @layer:gui @core @role_manager @linked
  Scenario: Generate itemized sub-ledger statement for a tenant
    Given tenant "Canan Kiracı" in "B Blok D:99"
    When the site manager requests the tenant sub-ledger statement
    Then the statement only includes operational dues, payments made by the tenant and delay interest
    And capital dues assessed to the property owner are excluded
    And the net balance is displayed with the statutory interest breakdown

  @SC-09-03-02 @GUI-09-03 @layer:gui @core @role_homeowner @linked
  Scenario: Resident statement ages an overdue due with its penalty
    Given a resident has an overdue operational due with a delay penalty
    When the resident opens the statement
    Then the overdue due is shown in its delinquency bucket together with the penalty


  # Pending: browser coverage for multi-period payment cards.
  @SC-09-03-03 @layer:gui @pending @role_manager
  Scenario: Payment stream shows the billing periods allocated by each receipt
    Given a payment made in November settles dues from September and October
    When the manager opens the payment stream
    Then the payment shows September and October as its allocated periods
    And the newest payments appear first

  @SC-09-03-04 @layer:flutter @role_manager @linked
  Scenario: Debt aging report labels all-periods scope, reconciles principal and late fees, and sizes boxes to content
    Given unpaid operational dues exist across multiple billing periods with accrued delay penalties
    When the site manager opens the debt aging report on a desktop viewport
    Then the aging section states that it covers all billing periods and principal only
    And the four aging boxes size to their content in a compact row above the per-unit list
    And the summary footer reconciles principal, late fees, and total open receivable

  @SC-09-03-05 @layer:flutter @role_homeowner @linked
  Scenario: Debt detail offers payment and the statement keeps labels apart from amounts
    Given a resident on a phone owes a month with a delay fee
    When the resident opens the debt detail
    Then a pay action opens the checkout for that month
    And statement labels and amounts are visibly separated

  @SC-09-03-06 @layer:flutter @role_homeowner @linked
  Scenario: A paid month shows the delay fee that was paid with it
    Given a resident paid a month together with its delay fee
    When the resident opens the balance summary
    Then the month shows the principal plus the paid delay fee

  @SC-09-03-07 @layer:flutter @role_homeowner @linked
  Scenario: Checkout shows Turkish amounts and treats a payment without debt as an advance top-up
    Given a resident on a phone has no outstanding debt
    When the resident opens the checkout
    Then it is titled as an advance top-up with no paid-month breakdown
    And the amount field uses the Turkish number format

  @SC-09-03-08 @layer:flutter @linked @role_manager
  Scenario: A payment plan starts from the site date
    Given the device date differs from the site date
    When the manager opens a payment plan
    Then the first installment date follows the site date

  @SC-09-03-91 @layer:backend @linked @core
  Scenario: A charge not yet due is not labelled late
    Given a flat has an overdue charge and one not yet due
    When the resident reads the account history
    Then only the overdue charge is labelled late

  @SC-09-03-92 @layer:flutter @linked @core @role_homeowner
  Scenario: The flat statement shows pending changes and the total after approval
    Given a flat has a pending waiver and a pending correction
    When the resident or accountant opens the flat statement
    Then both pending changes are listed with their amounts
    And the statement shows the total after approval

  @SC-09-03-09 @layer:flutter @linked @core @role_manager
  Scenario: A collections row names a pending payment plan
    Given a debtor row has a pending installment plan
    When the manager opens the collections workspace
    Then the row shows that the plan awaits approval

  @SC-09-03-10 @layer:flutter @linked @core @role_homeowner
  Scenario: Overdue money names the statutory late fee in plain Turkish
    Given an overdue debt with a delay penalty
    When the resident reads the balance and aging screens
    Then the penalty is called Yasal gecikme tazminatı, aylık %5
    And the law article stays a secondary reference

  @SC-09-03-11 @layer:flutter @linked @core @role_homeowner
  Scenario: Tenant debts explain joint liability under the tenant section
    Given a tenant debt the owner is jointly liable for
    When the resident opens the statement
    Then the tenant debt section explains müşterek sorumluluk and KMK 22

  @SC-09-03-12 @layer:flutter @linked @core @role_auditor
  Scenario: Post-close collections use one word on the list and the pack
    Given a closed month with money collected after closing
    When the auditor reads the closed month figures
    Then the post-close money is headed Kapanıştan sonra tahsil edilen
    And collected money is labelled Tahsilat as in the closing pack

  @SC-09-03-13 @layer:flutter @linked @core @role_homeowner
  Scenario: The phone statement shows only non-zero aging buckets and its totals at the top
    Given a tenant statement with one non-zero overdue bucket
    When the resident opens the statement on a phone
    Then only that aging bucket is shown
    And the statement total and advance sit above the list

  @SC-09-03-14 @layer:flutter @linked @core @role_homeowner
  Scenario: The statement header keeps the flat first and wraps the site name
    Given a resident statement for a flat in a named site
    When the statement header is shown on a phone
    Then the flat label comes before the site name
    And the subtitle can wrap to two lines
