@EPIC-11 @STORY-11-16
Feature: Time-limited accountant contact access for collection cases
  Managers can grant and revoke time-limited, per-case debtor contact access
  for an assigned accountant on a collection case.

  # Pending: Dedicated Gherkin test linkage for accountant-contact-access grant and revoke endpoints.
  @SC-11-16-01 @pending
  Scenario: Manager grants and revokes time-limited accountant contact access on a collection case
    Given an active collection case and an assigned accountant
    When the manager calls POST /api/v1/collections/cases/{id}/accountant-contact-access with duration and reason
    Then a time-limited AccountantContactGrant is created for that case
    And calling DELETE /api/v1/collections/cases/{id}/accountant-contact-access/{grant_id} revokes access
