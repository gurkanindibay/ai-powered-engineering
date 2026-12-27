@EPIC-11 @STORY-11-17
Feature: Resident unit matching criteria self-service card
  UnitMatchingCriteriaCard displays the unit's virtual IBAN and transfer templates
  and lets owners and site managers manage sender IBANs and payer names.

  # Pending: Dedicated Gherkin test linkage for UnitMatchingCriteriaCard widget and matching-criteria endpoints.
  @SC-11-17-01 @pending
  Scenario: Owner manages unit sender IBANs and payer names via UnitMatchingCriteriaCard
    Given an authenticated home owner viewing UnitMatchingCriteriaCard for their unit
    When adding a sender IBAN or updating payer names
    Then the card calls the unit matching-criteria endpoints while keeping HOME_RESIDENT read-only

  @SC-11-17-02 @layer:backend @linked @core @role_resident
  Scenario: A resident sees only their own payer identity
    Given an owner and a resident share a unit with registered payer names
    When the resident reads the unit matching criteria
    Then the response excludes the owner's name and remembered sender IBANs
