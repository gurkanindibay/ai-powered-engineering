@EPIC-08 @STORY-08-03
Feature: Zero-data-loss move-out and exit settlement
  Move-out closes the occupancy session and preserves all history. The manager
  can keep the advance or request an audited payout/transfer that requires a
  different authorized approver.

  @SC-08-03-01 @GUI-08-04 @layer:gui @linked @smoke @role_manager
  Scenario: Move-out preserves historical payment receipts and unsettled debt
    Given Tenant "Zeynep Kaya" in Unit "B Blok D:12" has 1500.00 unpaid operational dues
    When the Site Manager executes the move-out action on 2026-10-31
    Then the active occupancy record is closed with end_date = 2026-10-31, is_active = false, and exit_balance = 1500.00
    And Unit "B Blok D:12" status becomes VACANT with tenant_person_id = NULL
    And the 1500.00 historical liability remains attributed to Zeynep Kaya
    And zero records are deleted from dues_liabilities, collection_transactions, or persons

  @SC-08-03-02 @GUI-08-14 @layer:gui @linked @role_manager
  Scenario: Move-out can keep the advance without changing the balance
    Given departing Tenant "Zeynep Kaya" has 800.00 in the tenant advance ledger
    When the Site Manager chooses to keep the advance during move-out
    Then the advance remains unchanged and is held for Zeynep Kaya, not for the flat's next tenant

  @SC-08-03-03 @GUI-08-14 @layer:gui @linked @role_manager
  Scenario: Move-out payout is debited only after four-eyes approval
    Given departing Tenant "Zeynep Kaya" has 800.00 in the tenant advance ledger
    When the Site Manager requests a 500.00 payout during move-out
    Then an outgoing-payment request is created for a different authorized person to approve
    And the tenant advance remains 800.00 while the payout is pending
    And the advance is debited only after that approval

  @SC-08-03-04 @GUI-08-14 @layer:gui @linked @role_manager
  Scenario: Move-out transfer changes debtor only after four-eyes approval
    Given departing Tenant "Zeynep Kaya" has 800.00 in the tenant advance ledger
    When the Site Manager requests a 500.00 transfer to the owner advance during move-out
    Then the transfer request waits for a different authorized person to approve
    And approval debits 500.00 from tenant advance and credits 500.00 to owner advance
    And no outgoing payment is created

  @SC-08-03-05 @layer:backend @linked @role_manager
  Scenario: A new tenant never inherits the departed tenant's advance
    Given departing Tenant "Zeynep Kaya" has 800.00 in the tenant advance ledger
    When the Site Manager moves her out and moves a new tenant in
    Then the new tenant's advance is 0.00
    And only Zeynep Kaya can be refunded the 800.00

  @SC-08-03-06 @layer:flutter @linked @role_manager
  Scenario: A pending exit-advance request is listed with its decision buttons
    Given one pending exit-advance settlement
    When the manager opens the exit-advance queue
    Then the request is shown with approve and reject actions

  @SC-08-03-07 @layer:flutter @linked @role_manager
  Scenario: Exit settlement starts with the departing person's advance balance
    Given the departing person has 100.00 in their advance ledger
    When the manager chooses an exit payout or transfer
    Then the amount is prefilled with 100.00 and can be reduced
    And an amount above the advance balance is rejected

  @SC-08-03-08 @layer:backend @linked
  Scenario: A former resident can start payment for their own open liabilities
    Given a resident has moved out and still owes a liability on the unit
    When the resident selects that liability for card payment
    Then a payment intent is saved for the selected liability
    And an intent for another person's liability is refused

  @SC-08-03-09 @layer:flutter @linked @edge @role_manager
  Scenario: A refund or transfer above the advance is refused before any save
    Given a tenant has 377.50 advance and the manager enters a 500.00 payout during tenant replacement
    When the manager submits the form
    Then the amount field shows the over-advance error inline
    And no occupancy transition or advance request is saved
