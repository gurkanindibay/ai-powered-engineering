@EPIC-09 @STORY-09-11
Feature: KMK Art. 22 owner joint-liability payment settlement
  A property owner can settle a tenant's unpaid operational dues under KMK Art. 22
  via pays_tenant_liability without merging owner and tenant ledgers.

  # Pending: Dedicated Gherkin test linkage for pays_tenant_liability joint-liability card payment flow.
  @SC-09-11-01 @pending
  Scenario: Owner settles tenant operational dues using pays_tenant_liability
    Given a unit with an active owner and unpaid tenant operational dues
    When the owner creates and captures a payment intent with pays_tenant_liability set to true
    Then the tenant's operational liability is settled and the receipt records settles_tenant_joint_liability
