@EPIC-08 @STORY-08-13
Feature: Unit responsible contact selection
  Site managers designate an owner, tenant, or household member as the unit's
  primary communication contact without changing occupancy or financial liability.

  # Pending: Dedicated Gherkin test linkage for PUT /api/v1/site-admin/units/{id}/responsible-contact.
  @SC-08-13-01 @pending
  Scenario: Selecting a unit responsible contact leaves ownership, occupancy, and debtor liability unchanged
    Given an occupied unit with an owner, tenant, and household member
    When the site manager selects a person in the unit via PUT /api/v1/site-admin/units/{id}/responsible-contact
    Then units.primary_responsible_contact stores the selected role and person without altering occupancy or debtor roles
    And requests targeting people outside the unit or another site are rejected
