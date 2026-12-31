@EPIC-07 @STORY-07-05
Feature: Advance payment allocation, surplus balance and auto-offset
  Surplus transfers become an advance balance that offsets future dues (FIFO).

  @SC-07-05-01 @GUI-07-09 @layer:gui @linked @core @role_homeowner
  Scenario: Surplus transfer is allocated to the resident advance balance
    Given the resident has an outstanding due of 1400.00
    When the resident transfers 2860.67 via the virtual IBAN
    Then the debt is paid and the remainder is recorded as advance payment
    And the hero balance card shows the advance in the advance style with an advance pill

  @SC-07-05-02 @layer:backend @linked @core
  Scenario: A newly accrued period is offset by the advance balance
    Given a resident has an advance payment balance
    When a new dues period is accrued
    Then the new dues are automatically offset against the advance balance

  @SC-07-05-03 @layer:flutter @linked @core
  Scenario: A flat collection above the open debt is kept as advance
    Given the manager opened "Tahsilat Gir" for a flat with an open debt
    When the typed amount is above that debt
    Then the collection is recorded and the rest goes to the advance balance

  @SC-07-05-04 @layer:flutter @linked @core
  Scenario: Cash is taken as advance for a flat with no open debt
    Given a flat owes nothing
    When the manager opens the cash collection from the other cash actions
    Then that flat can be chosen

  @SC-07-05-05 @layer:flutter @linked @core
  Scenario: The prefilled amount follows the collection date
    Given the collection form prefilled the debtor's balance of today
    When the manager picks an earlier collection date
    Then the prefilled amount becomes the balance on that date

  @SC-07-05-06 @layer:backend @linked @edge @role_manager
  Scenario: An automatic advance offset describes its role in Turkish
    Given a flat has an owner advance and an open debt
    When the advance is automatically offset
    Then the receipt note identifies the owner in Turkish

  @SC-07-05-07 @layer:flutter @linked @core @role_manager
  Scenario: The prefilled collection amount is readable
    Given a flat has a collection amount of 1500.00
    When the amount is prefilled
    Then it is displayed as 1.500,00 and remains a valid amount
