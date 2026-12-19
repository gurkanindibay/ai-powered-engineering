@EPIC-09 @STORY-09-10
Feature: Reconciliation queue manual assign and reject
  Site managers manually assign unmatched bank statement items to a unit and debtor role
  or reject non-dues items within their tenant scope, with runs linked to bank accounts.

  # Pending: Dedicated Gherkin test linkage for reconciliation queue assign and reject endpoints.
  @SC-09-10-01 @pending
  Scenario: Manager assigns or rejects an unmatched reconciliation queue item within tenant scope
    Given an unmatched bank statement line in the site's reconciliation queue
    When calling POST /api/v1/bank/statements/reconciliation-queue/{match_id}/assign or /reject
    Then assigned_unit_id and assigned_debtor_role are stored separately from matched_unit_id or the item is rejected
    And items without a site or from another tenant are refused
