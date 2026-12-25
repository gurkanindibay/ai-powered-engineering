@EPIC-07 @STORY-07-03
Feature: Real-time bank webhook and payment notification listener
  Bank transfer notifications settle dues instantly, idempotently.

  @SC-07-03-01 @GUI-07-08 @layer:gui @linked @core @role_homeowner
  Scenario: Real-time incoming transfer clears dues once
    Given a valid incoming webhook payload to the virtual IBAN of unit "A Blok D:14"
    When the webhook controller processes the event
    Then the dues of the unit are paid and an official sequential receipt is issued
    And a duplicate request is reported as duplicate without double-crediting

  @SC-07-03-02 @layer:backend @linked @core
  Scenario: A statement row containing the virtual IBAN matches the flat with full confidence
    Given a statement transaction that contains the virtual IBAN of unit "A Blok D:14"
    When the reconciliation engine matches it
    Then the flat is matched with 100% confidence

  @SC-07-03-03 @layer:backend @linked @core @role_manager
  Scenario: A transfer to a unit with several open debtors waits for the manager
    Given unit "A Blok D:14" has open charges for both its owner and its tenant
    When the bank webhook sends a transfer to its virtual IBAN with no payer identity
    Then the transfer is stored as UNMATCHED with the reason "several open debtors"
    And no charge is reduced and no receipt is created
    When the manager assigns the item to the tenant and approves it
    Then only the tenant's charge is settled
    And approving the item again is refused

  @SC-07-03-04 @layer:backend @linked @edge @role_manager
  Scenario: A repeated delivery of a held transfer adds no queue item
    Given a transfer is held UNMATCHED for several open debtors
    When the bank webhook sends the same transaction id again
    Then the delivery is reported as a duplicate and the queue still holds one item

  @SC-07-03-05 @layer:backend @linked @edge
  Scenario: An oversized bank webhook is rejected before deserialization
    Given a bank webhook request body larger than 64 KiB
    When the webhook handler receives the request
    Then it responds with payload too large before verifying or deserializing the body

  @SC-07-03-06 @layer:backend @linked @edge
  Scenario: A bank webhook with fields outside the request schema is rejected
    Given a valid bank webhook body with an unrecognized field
    When the webhook handler deserializes the request
    Then the request is rejected as invalid

  @SC-07-03-07 @layer:api @linked @edge
  Scenario: Remembered sender IBAN matching reads PostgreSQL without a state mirror
    Given a sender IBAN is remembered for a unit in PostgreSQL
    And a PostgreSQL-backed application state has reloaded its snapshot
    When the webhook matcher looks up that sender IBAN
    Then it resolves the unit from PostgreSQL
    And the application state retains no remembered sender IBAN copy

  @SC-07-03-08 @layer:api @linked @edge
  Scenario: An unmatched transfer to a configured account is queued from PostgreSQL
    Given the receiving site's active bank account is configured in PostgreSQL
    And the PostgreSQL-backed application state has no bank-account cache
    When a bank webhook delivers a transfer that matches no unit
    Then the transfer is queued as unmatched for the account's site
    And the receiving bank account scopes the persisted transaction

  @SC-07-03-92 @layer:backend @linked
  Scenario: A stranger's transfer to the flat IBAN settles the current debtor's charge
    Given a flat with an open charge of its current debtor
    When a sender who is not on the flat pays the flat's virtual IBAN
    Then the charge is settled instead of being kept as advance

  @SC-07-03-93 @layer:backend @linked
  Scenario: The payer preview names the role that posting would use
    Given a flat whose owner sends money while the tenant owes
    When the import preview asks whose debt each line settles
    Then the owner role is returned
