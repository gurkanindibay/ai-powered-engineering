@EPIC-09 @STORY-09-08
Feature: Per-unit monthly tariff override and bulk tariff correction
  Units may store an explicit monthly_tariff_override and billing periods support
  four-eyes bulk tariff corrections for mis-accrued open liabilities.

  # Pending: Dedicated Gherkin test linkage for units.monthly_tariff_override and bulk-tariff-correction.
  @SC-09-08-01 @pending
  Scenario: Per-unit tariff override takes precedence over house-type tariff during accrual
    Given a unit with monthly_tariff_override set and no operating-budget share override
    When monthly operational dues are accrued
    Then the accrued liability uses monthly_tariff_override rather than the house-type tariff

  # Pending: Dedicated Gherkin test linkage for POST /api/v1/billing-periods/{id}/bulk-tariff-correction.
  @SC-09-08-02 @pending
  Scenario: Bulk tariff correction rejects already paid liabilities and adjusts open ones
    Given a billing period with open and already paid dues liabilities
    When requesting POST /api/v1/billing-periods/{id}/bulk-tariff-correction
    Then open liabilities follow the correction workflow while PAID liabilities are rejected with reversal or supplementary guidance
