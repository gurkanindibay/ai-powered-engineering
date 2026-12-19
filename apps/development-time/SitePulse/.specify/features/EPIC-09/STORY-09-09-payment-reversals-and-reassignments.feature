@EPIC-09 @STORY-09-09
Feature: Payment reversals, reassignments, edit validation, and value date
  Settled payments cannot be destructively edited in place; reversals, four-eyes
  reassignments, edit validation, and bank value_date preserve ledger integrity.

  # Pending: Dedicated Gherkin test linkage for payment reversals, reassignments, validate-edit, and V71 value_date.
  @SC-09-09-01 @pending
  Scenario: Four-eyes payment reassignment reverses and re-applies receipt preserving value_date
    Given a payment receipt with value_date recorded against the wrong unit
    When an authorized user requests reassignment and a second approver approves it
    Then the original settlement is reversed and re-applied to the target unit with value_date preserved
