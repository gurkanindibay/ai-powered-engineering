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

  # Pending: Add automated API/E2E coverage verifying staged rows survive page reload.
  @SC-09-10-02 @pending
  Scenario: Unapproved bank statement rows survive reload until approved or rejected
    Given a manager uploads a bank statement containing matched and unmatched lines
    When the page is reloaded before approving or rejecting them
    Then GET /api/v1/bank/statements/reconciliation-queue returns every staged line with its original status

  # Pending: Add automated E2E coverage verifying full-screen detail keeps matched rows from the import result.
  @SC-09-10-03 @pending
  Scenario: Full-screen import detail lists the same matched and unmatched rows as the import result
    Given a manager uploads a bank statement with matched and unmatched lines
    When the manager opens the full-screen reconciliation detail view
    Then all matched (ONAY_BEKLIYOR) and unmatched (ESLESTIRILEMEDI) rows remain visible

  @SC-09-10-04 @layer:gui @role_manager @linked
  Scenario: Manager rejects an unmatched bank transfer with a reason
    Given a manager uploaded a statement with a transfer that does not belong to the site
    When the manager rejects that line and gives a reason
    Then the line is stored as rejected with the reason
    And it is no longer listed among the unmatched transfers
