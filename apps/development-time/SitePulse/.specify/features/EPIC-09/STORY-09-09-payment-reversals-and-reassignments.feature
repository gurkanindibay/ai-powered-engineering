@EPIC-09 @STORY-09-09
Feature: Payment reversals, reassignments, edit validation, and value date
  Settled payments cannot be destructively edited in place; reversals, four-eyes
  reassignments, edit validation, and bank value_date storage preserve ledger integrity.

  # Pending: Dedicated Gherkin test linkage for payment reversals, reassignments, and validate-edit.
  @SC-09-09-01 @pending
  Scenario: Four-eyes payment reassignment reverses the original receipt and records a replacement payment
    Given a settled payment receipt recorded against the wrong unit
    When an authorized user requests reassignment and a second approver approves it
    Then the original receipt is reversed and a replacement payment is recorded and allocated on the target unit

  # Pending: Dedicated Gherkin test linkage for V71 payment_receipts.value_date and payment_entries.value_date storage.
  @SC-09-09-02 @pending
  Scenario: Recorded payment stores bank value_date on receipt and ledger entry
    Given a payment recorded with an explicit bank value_date
    When the transaction is persisted
    Then payment_receipts.value_date and payment_entries.value_date store the supplied value date

  @SC-09-09-03 @layer:flutter @linked @core @role_manager
  Scenario: Cancelling a receipt refreshes the dues figures and rows
    Given a manager recorded a collection for a flat
    When the manager cancels the receipt
    Then the month's figures and flat rows are reloaded with the reversed payment

  @SC-09-09-04 @layer:flutter @linked @role_manager
  Scenario: A manager requests a payment reassignment to another unit
    Given a settled collection receipt on the wrong unit
    When the manager selects the target unit and debtor and enters a reason
    Then a pending reassignment is submitted for approval without changing the ledger

  @SC-09-09-05 @layer:flutter @linked @role_manager
  Scenario: A manager reviews a payment reassignment
    Given a pending payment reassignment
    When the manager reviews its source, target, amount and reason
    Then the manager can confirm approval or rejection
    And a server step-up requirement is verified before retrying approval

  @SC-09-09-06 @layer:flutter @linked @role_manager
  Scenario: A reassignment request asks for verification when needed
    Given a manager has selected the target flat and entered a reason
    When the server requires recent password verification
    Then the manager can verify and submit the same request

  @SC-09-09-07 @layer:backend @linked @role_accountant
  Scenario: An assigned accountant approves a manager's reassignment
    Given a site has one manager and an assigned accountant
    And the manager has requested a reassignment
    When the accountant verifies their password and approves the request
    Then the original payment is reversed and the replacement is recorded on the target flat
    And the requesting manager cannot approve their own request

  @SC-09-09-08 @layer:flutter @linked @role_manager
  Scenario: A reassignment defaults to the matching debtor on the target flat
    Given a receipt settles an owner's or tenant's debt
    When the manager selects a target flat with both parties on record
    Then the target payer defaults to the same debtor role and its name
    And an explicit role selection is preserved when the new target has that party
    And an explicit choice is cleared and the default recalculated when the new target lacks that party

  @SC-09-09-09 @layer:flutter @linked @core
  Scenario: Reassignment defaults to the debtor who owes on the target flat
    Given an owner-paid receipt and a target flat where only the tenant owes
    When the requester picks that flat
    Then the tenant is the default debtor and the open debt is shown

  @SC-09-09-10 @layer:backend @linked @core
  Scenario: A reassignment of used advance is refused when requested
    Given a receipt whose advance was already used
    When the manager requests its reassignment
    Then the request is refused with the reason
    And nothing waits for approval

  @SC-09-09-90 @layer:backend @linked @edge @role_manager
  Scenario: A duplicate reassignment request names the pending one
    Given a receipt with a pending reassignment
    When another reassignment is requested
    Then the refusal says one is already pending

  @SC-09-09-11 @layer:backend @linked @role_manager
  Scenario: A pending payment reassignment waits in the manager's approval list
    Given another manager requested a payment reassignment
    When the manager reads the waiting approval queues
    Then the payment reassignment queue is counted for the manager
    And the manager's own reassignment request is not counted

  @SC-09-09-12 @layer:flutter @linked @core @role_manager
  Scenario: A reassignment approver sees the per-period distribution
    Given a pending payment reassignment covers several months
    When the approver reads the request card and opens the confirmation
    Then both show the per-period principal, late fee and remaining amount

  @SC-09-09-13 @layer:flutter @linked @core @role_manager
  Scenario: A reassignment preview needs no typed reason or step-up
    Given a manager chose a target flat and payer for a receipt
    When the manager previews the distribution without a reason
    Then the read-only preview is shown without password verification

  @SC-09-09-14 @layer:flutter @linked @core @role_manager
  Scenario: A receipt with an active reassignment hides a second request
    Given a receipt has a pending or approved reassignment
    When the receipt detail is opened
    Then it names the reassignment state
    And the request action is not offered
