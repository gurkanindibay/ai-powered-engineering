@EPIC-11 @STORY-11-03
Feature: KMK 22 tenant claim cap and rent certificate
  KMK 22 tenant claim cap and rent certificate.

  @SC-11-03-01 @layer:backend @linked
  Scenario: Owner operational debts are claimable from the tenant up to the unpaid rent
    Given a tenant with a lease and an owner with operational debts
    When the claimable amount is computed
    Then it is capped at the unpaid rent

  @SC-11-03-02 @layer:backend @linked
  Scenario: Tenant payment of owner capital dues cites KMK 22 and issues a rent certificate
    Given a tenant who pays owner capital dues
    When the payment is ingested
    Then the receipt cites KMK 22 and a rent certificate is issued

  @SC-11-03-03 @layer:ui @linked
  Scenario: Manager saves a lease for the selected unit
    Given a manager opens the lease workspace
    When the manager enters a monthly rent and selects a unit
    Then the exact rent is saved against that unit

  # Pending: the browser suite needs an eligible tenant receipt fixture.
  @SC-11-03-04 @layer:ui @pending
  Scenario: Browser users download the rent-deduction certificate for an eligible receipt
    Given a site manager has a receipt eligible for rent deduction
    When the manager requests its rent-deduction certificate
    Then a PDF certificate is downloaded for that receipt
