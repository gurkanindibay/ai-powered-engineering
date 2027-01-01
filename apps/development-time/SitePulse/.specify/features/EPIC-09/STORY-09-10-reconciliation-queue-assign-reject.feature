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

  @SC-09-10-05 @layer:api @core @role_manager @linked
  Scenario: The debt shown before posting a transfer includes the late fee of its value date
    Given a unit whose charge of 1500.00 is overdue on the value date of a transfer
    When the manager looks at the unit's debt for that transfer
    Then the debt is 1575.00, split into 1500.00 principal and 75.00 late fee
    And a late fee run after the value date does not change that figure
    And posting a transfer of 1575.00 leaves the charge fully paid
    And the flat picker and the bulk approval list show the same split before posting

  @SC-09-10-06 @layer:flutter @linked @core @role_manager
  Scenario: Queue rows show Turkish status labels
    Given an uploaded statement with a matched row
    When the manager views the queue and approves the row
    Then the badge reads the Turkish state and never the server status code

  @SC-09-10-07 @layer:flutter @linked @core @role_manager
  Scenario: Earlier unmatched rows survive a new import
    Given the server queue holds an unmatched row from an earlier statement
    When the manager imports another statement
    Then the unmatched tab still lists the earlier row

  @SC-09-10-08 @layer:flutter @linked @core @role_manager
  Scenario: A statement row without a sender field still names who sent the money
    Given a statement row whose description starts with a person's name
    When the row is parsed for approval
    Then that name is recorded as the sender, not the flat's tenant

  @SC-09-10-09 @layer:flutter @linked @core @role_manager
  Scenario: The full-screen queue counts the late fee before calling a match exact
    Given a transfer equal to the principal of a flat that also owes a late fee
    When the manager opens the full-screen queue
    Then the row warns how much stays unpaid and does not say the amount matches exactly

  @SC-09-10-20 @layer:flutter @linked @edge @role_manager
  Scenario: A refused manual assignment is not reported as matched
    Given the server refuses the approval of a manually assigned line
    When the manager assigns the line to a flat and approves it
    Then the screen says why it was refused
    And the line stays unmatched

  @SC-09-10-21 @layer:flutter @linked @core @role_manager
  Scenario: Approval claims only the notifications the server reports
    Given the manager approves a line with a message to the payer
    When the server reports that nobody could be reached
    Then the result banner says so and does not claim a message was delivered

  @SC-09-10-22 @layer:flutter @linked @edge @role_manager
  Scenario: A partly settled batch says who was notified
    Given the server settles some lines of a batch and refuses a later one
    When the refusal reaches the manager
    Then the reason is shown together with the notification summary

  @SC-09-10-23 @layer:flutter @core @role_manager @linked
  Scenario: Approving a bank match refreshes the period summary
    Given a matched bank transfer waiting for approval
    When the site manager approves it
    Then the dues period summary shows the collected amount without signing in again

  @SC-09-10-24 @layer:flutter @core @role_manager @linked
  Scenario: Full-screen reconciliation and approval confirmations show owner-to-advance warning
    Given an owner transfer for a flat occupied by a tenant who owes dues
    When the manager inspects the full-screen reconciliation view, single or batch confirmation, or manual assignment confirmation
    Then each screen names the sender instead of the tenant and warns that the transfer goes to advance unless applied to the tenant debt

  @SC-09-10-25 @layer:flutter @core @role_manager @linked
  Scenario: Partial bank payment toast states applied debt, remaining open debt, and advance
    Given a matched bank transfer of 1250.50 for a unit owing 1269.26
    When the site manager confirms the bank transfer
    Then the confirmation toast states 1250.50 applied to debt and 18.76 still open
    And it does not claim the debt was closed

  @SC-09-10-26 @layer:flutter @core @role_manager @linked
  Scenario: Duplicate detection keys on the bank transaction reference rather than the flat
    Given a flat whose selected dues month is already paid or has an approved transfer
    When the manager uploads a second transfer for that flat with a distinct transaction reference
    Then the new transfer is offered as pending approval regardless of the selected dues month
    And re-uploading the earlier transaction reference is flagged as already uploaded


  @SC-09-10-27 @layer:api @core @role_manager @linked
  Scenario: A former tenant's transfer cannot silently settle the current tenant's debt
    Given a former tenant sends money to a flat whose current tenant owes dues
    When the manager previews and approves the transfer without redirecting it
    Then the preview warns that the money goes to advance and the current tenant's debt remains open
    And the manager can explicitly redirect the transfer to the current tenant's debt

  @SC-09-10-28 @layer:api @core @role_manager @linked
  Scenario: A sender's preview excludes another tenant's debt on the same flat
    Given a former and current tenant both owe dues on the same flat
    When the manager previews a transfer from the former tenant
    Then only the former tenant's principal and value-date penalty are eligible for settlement
    And posting credits the excess to advance and leaves the current tenant's debt open

  @SC-09-10-29 @layer:flutter @core @role_manager @linked
  Scenario: An XLSX sender field followed by a unit number is preserved
    Given a bank XLSX row names a former tenant in the sender field followed by a unit number
    When the manager imports the statement
    Then the reconciliation request identifies the named sender

  @SC-09-10-91 @layer:flutter @linked @edge @role_manager
  Scenario: Every match is visible in the batch approval
    Given four matched statement rows
    When the manager opens the batch approval
    Then the rows scroll with the page and not in a small box

  @SC-09-10-92 @layer:flutter @linked @edge @role_manager
  Scenario: A paid month is told apart from the total debt
    Given a flat with nothing open in the selected month
    When its transfer is matched
    Then the note says the current debt figure covers all periods

  @SC-09-10-93 @layer:flutter @linked @core
  Scenario: The batch preview counts an earlier line of the same flat
    Given two statement lines of the same batch pay the same flat
    When the import preview lists them
    Then the second line is estimated against what the first one leaves

  @SC-09-10-94 @layer:flutter @linked @core
  Scenario: A pasted headerless line keeps its bank reference
    Given a delimited line without a header ends in a lettered reference
    When it is parsed
    Then the reference is kept as the bank reference

  @SC-09-10-95 @layer:flutter @linked @core
  Scenario: The flat's debt is quoted again after the queue changes
    Given a statement line waits for approval
    When the pending lines change
    Then the debt shown is asked from the server again

  @SC-09-10-96 @layer:flutter @linked @core
  Scenario: A bank exception without a sender reads as unknown
    Given an unmatched bank line has no sender
    When the accountant reads the bank exceptions
    Then the sender reads as unknown

  @SC-09-10-97 @layer:flutter @linked @core
  Scenario: The month close blocker offers only existing actions
    Given unmatched bank lines block the month close
    When the blocker is read
    Then it offers matching or rejecting the line

  @SC-09-10-98 @layer:flutter @linked @core
  Scenario: A resident reads debt months without bookkeeping states
    Given a debt month is closed or locked
    When the resident reads the debt
    Then only the month name is shown

  @SC-09-10-99 @layer:flutter @linked
  Scenario: A rejected statement line has its own filter
    Given a statement line was rejected
    When the manager reads the queue filters
    Then "Reddedilenler" counts the line and lists it

  @SC-09-10-30 @layer:flutter @linked @core @role_manager
  Scenario: An unmatched bank row is assigned inside the same list
    Given an unmatched bank row is shown in the unmatched list
    When the manager chooses a flat for the row
    Then the flat chooser and confirmation open inside that row
    And the manager confirms the flat, debt preview and remember-IBAN choice before posting
