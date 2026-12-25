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
