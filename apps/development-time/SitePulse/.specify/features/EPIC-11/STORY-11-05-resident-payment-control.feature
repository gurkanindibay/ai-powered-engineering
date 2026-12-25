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

  @SC-11-05-91 @layer:backend @linked
  Scenario: One transfer request per account and a reason for a rejection
    Given a resident with a waiting transfer request
    When the resident asks again for the same account
    Then the second request is refused
    And the manager cannot reject the request without a reason
