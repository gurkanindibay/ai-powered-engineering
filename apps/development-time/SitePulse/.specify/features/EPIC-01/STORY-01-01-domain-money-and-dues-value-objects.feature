@EPIC-01 @STORY-01-01
Feature: High-precision domain money and dues value objects
  Monetary values keep kurus-level precision with no floating-point drift.

  @SC-01-01-01 @layer:backend @linked
  Scenario: Preserve kurus-level precision in dues calculation
    Given a resident dues balance of 1450.00 and statutory interest
    When calculations are performed
    Then all monetary fields maintain 2 decimal places (currency rounds HALF_EVEN: 0.015 -> 0.02, 0.025 -> 0.02; shared midpoint table in financial_cases.json)
    And zero floating-point drift occurs across successive operations

  @SC-01-01-90 @layer:backend @linked @edge @role_saas
  Scenario: Audit entries keep a masked manager address
    Given a manager e-mail change
    When the address is written to the audit entry
    Then only its first and last local letters and domain are kept

  @SC-01-01-91 @layer:backend @linked @edge @role_saas
  Scenario: A double dot in an e-mail domain is refused
    Given a manager address with two dots in a row in its domain
    When the address is validated
    Then it is refused

  @SC-01-01-92 @layer:flutter @linked @edge @role_saas
  Scenario: A refused manager e-mail keeps the edit form
    Given a manager address already in use
    When the site edit is saved
    Then the form stays open with the input and the reason
