@EPIC-11 @STORY-11-10
Feature: Payment plans, waivers and write-offs
  Payment plans, waivers and write-offs.

  @SC-11-10-01 @layer:backend @linked
  Scenario: Waiver approved by a second person lowers what is owed and the ledger balances
    Given a waiver requested by one manager
    When a second person approves it
    Then what is owed drops and the ledger still balances

  @SC-11-10-02 @layer:backend @linked
  Scenario: Kept plan completes and waives the penalty, a late plan breaks
    Given a payment plan
    When instalments are paid on time or late
    Then a kept plan completes and waives the penalty and a late plan breaks

  @SC-11-10-03 @layer:flutter @linked
  Scenario: Finance Hub localizes payment plan statuses and expands installment and approval details
    Given a payment plan with installments and four-eyes approval in the Finance Hub
    When the manager expands the payment plan card
    Then the localized plan status, four-eyes approval state, and installment schedule are shown

  @SC-11-10-04 @layer:flutter @linked
  Scenario: Request a penalty waiver or principal write-off
    Given a staff member authorized to request an adjustment
    When the member selects a waiver or write-off and records the reason
    Then an adjustment request is sent for approval with the selected due and amount
    And the accountant picks the debt from the same list as the manager, with no typed reference

  @SC-11-10-05 @layer:flutter @linked
  Scenario: A manager on a site with an accountant is not offered a waiver request
    Given a site with an assigned accountant
    When the manager opens the waiver and write-off approvals
    Then no request button is shown and the screen says the accountant files these

  @SC-11-10-06 @layer:backend @linked
  Scenario: A delay fee not yet written by the daily job can be waived
    Given an overdue debt whose delay fee is only computed on read
    When a waiver is requested and approved by a second person
    Then the fee shown on the screen is waived and the ledger still balances

  @SC-11-10-91 @layer:backend @linked
  Scenario: A payment plan waits for the second person who approves it
    Given a site manager who requests an installment plan
    When nobody has decided it yet
    Then the plan is pending and the requester cannot approve it
    And a second manager or the auditor approves it only after password step-up

  @SC-11-10-07 @layer:backend @linked
  Scenario: A manager's waiver request is refused with a waiver-specific reason
    Given a site with an assigned accountant
    When the manager sends a waiver request
    Then it is refused and the reason names waivers and write-offs, not period closing

  # Pending: A widget test for this navigation placement has not been implemented.
  @SC-11-10-08 @pending @core @role_accountant
  Scenario: Waiver actions precede the payment list
    Given an accountant opens the collections section with payment records
    When the collections section loads
    Then the waiver request and approval section appears before the payment list

  @SC-11-10-30 @layer:flutter @linked @edge @role_manager
  Scenario: A waiver amount error clears with the field
    Given an over-limit waiver amount
    When the field is cleared
    Then no error stays under it

  @SC-11-10-31 @layer:flutter @linked @core @role_manager
  Scenario: A pending payment plan flags a changed debt
    Given a pending plan total differs from the current open debt
    When the manager views the plan card
    Then the card flags the current open debt and asks for a new plan before approval

  @SC-11-10-09 @layer:flutter @linked @core @role_manager
  Scenario: The requester's own pending waiver says Geri çek and who approves
    Given the requester's own pending penalty waiver
    When the manager reads the waiver card
    Then the action says Geri çek and the confirmation uses the same word
    And the card names who approves it

  @SC-11-10-32 @layer:flutter @linked @core @role_manager
  Scenario: Payment plan form previews each installment amount and date before submission
    Given a debtor with an open balance eligible for a payment plan
    When the manager opens the payment plan form
    Then the form lists each installment number, due date, and exact kuruş amount matching the backend schedule

  @SC-11-10-33 @layer:flutter @linked @core @role_accountant
  Scenario: Waiver form previews the debt before and after as the amount is typed
    Given an open liability eligible for a penalty waiver
    When the accountant opens the waiver form and edits the requested amount
    Then the form shows the updated before-and-after debt for valid amounts and hides it when the amount exceeds the open balance
