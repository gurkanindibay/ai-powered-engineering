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
