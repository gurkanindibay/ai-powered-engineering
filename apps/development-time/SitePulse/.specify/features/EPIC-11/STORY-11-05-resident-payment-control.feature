@EPIC-11 @STORY-11-05
Feature: Selecting debts, disputes and virman requests
  Selecting debts, disputes and virman requests.

  @SC-11-05-01 @layer:backend @linked
  Scenario: Tenant virman request settles the owner debt from the tenant advance
    Given a tenant with an advance and an owner debt
    When the tenant requests a virman and staff approve it
    Then the owner debt is settled from the tenant advance

  @SC-11-05-02 @layer:backend @linked
  Scenario: Resolving a dispute resumes dunning
    Given a disputed item with dunning paused
    When the dispute is resolved
    Then dunning resumes for the item

  @SC-11-05-03 @layer:flutter @linked
  Scenario: Selecting open items enables a designated card payment
    Given a resident statement with open items
    When the resident selects items
    Then the designated card payment is enabled for the selection

  @SC-11-05-04 @layer:flutter @linked
  Scenario: Designated amount is the sum of the selected items only
    Given open items with different amounts
    When some of them are selected
    Then the designated amount is the Decimal sum of the selected items only

  @SC-11-05-05 @layer:flutter @linked
  Scenario: Statement renders former holders and avoids repeating a joint item for one person
    Given a statement with a former tenant and one person who is both tenant and owner
    When the statement is rendered
    Then every holder section is visible and the shared due is shown once for that person

  @SC-11-05-20 @layer:backend @linked
  Scenario: A dispute names the flat, person, month and amount to the people concerned
    Given a disputed item on a flat with an owner and a tenant
    When the disputes are listed
    Then each one names its flat, person, month and open amount
    And the tenant does not see the owner's dispute

  @SC-11-05-21 @layer:backend @linked
  Scenario: Waiting approvals count only what the approver can decide
    Given a waiver request by one manager and an open dispute
    When each approver asks what is waiting for them
    Then the requester does not count their own request
    And the second manager counts it
    And the auditor counts only the queues the auditor decides

  @SC-11-05-22 @layer:flutter @linked
  Scenario: The dispute card names the debt and offers what changes it
    Given a dispute on a debt that is still open
    When the manager reads and accepts it
    Then the card shows the flat, person, month and amount
    And it offers the correction request, and the waiver only when the site has no accountant

  @SC-11-05-23 @layer:flutter @linked
  Scenario: The resident sees the outcome of a dispute
    Given a decided dispute with a note
    When the resident opens the account statement
    Then the status and the answer are shown

  @SC-11-05-24 @layer:flutter @linked
  Scenario: The approver's home says what is waiting
    Given requests of other people waiting for a decision
    When the approver opens the home screen
    Then one card lists each queue with its count and a link
    And the card is hidden when nothing waits

  @SC-11-05-25 @layer:flutter @linked
  Scenario: A card payment from the statement shows its progress and outcome
    Given a resident who opened the card checkout for a selected debt
    When the provider has not answered yet
    Then the statement says the payment page is open in a new tab
    And a captured payment shows its receipt and reloads the debts
    And a refused payment shows the reason and keeps the debt

  @SC-11-05-95 @layer:backend @linked
  Scenario: One transfer request per account and a reason for a rejection
    Given a resident with a waiting transfer request
    When the resident asks again for the same account
    Then the second request is refused
    And the manager cannot reject the request without a reason

  @SC-11-05-91 @layer:backend @linked
  Scenario: A card checkout is refused for a debt that is already paid
    Given a designated liability that a card payment has already settled
    When a second checkout is opened for the same liability
    Then it is refused because the liability is already paid
    And no new payment intent is stored

  @SC-11-05-92 @layer:backend @linked
  Scenario: A capture for a debt paid in the meantime releases the card
    Given two checkouts open for the same liability
    When both payments are captured
    Then the second intent fails with a reason and its authorization is voided
    And the ledger's own refusal reason is kept for site staff
    And only one receipt exists

  @SC-11-05-93 @layer:backend @linked
  Scenario: Advance spent on a debt leaves the advance balance on the statement
    Given an advance paid in by card
    When part of it is moved onto a later month's debt
    Then the statement reports the top-up as positive and the offset as negative

  @SC-11-05-94 @layer:flutter @linked
  Scenario: The statement lists advance top-ups and offsets
    Given a statement with an advance top-up and an advance offset
    Then the advance movements show each with its signed amount
    And the offset is named "Avanstan mahsup"

  @SC-11-05-97 @layer:flutter @linked
  Scenario: A resident exports the account statement and finds a month's receipt
    Given an account statement with a receipt for October
    Then the receipt row names "Ekim 2026" and the day without the time
    And the statement can be downloaded as a PDF
    And the downloaded file name carries the statement date
    And tapping the receipt row shows the receipt with its download action

  @SC-11-05-98 @layer:backend @linked
  Scenario: The statement PDF states no debt only for a settled flat
    Given the statement of a flat
    When it is rendered as a PDF
    Then the receipts name the months they paid
    And "açık borç bulunmamaktadır" appears only when nothing is owed
    And the cut-off note appears only when older receipts were left out
    And a statement whose site name is unknown still names an issuer

  @SC-11-05-99 @layer:flutter @linked @core
  Scenario: The unit statement lists a paid exit refund
    Given an exit refund of the unit's advance was approved
    When the unit statement is opened
    Then the refund is listed with the advance movements
