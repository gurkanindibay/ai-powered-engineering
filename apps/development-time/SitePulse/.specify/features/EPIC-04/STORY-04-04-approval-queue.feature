@EPIC-04 @STORY-04-04
Feature: Site manager real-time approval queue
  The manager sees pending applications with a counter badge.

  @SC-04-04-01 @GUI-04-02 @layer:gui @linked @smoke @role_manager
  Scenario: Site manager views pending applications
    Given 2 pending registration requests
    When the site manager views the dashboard
    Then the header badge displays "2 Bekliyor"
    And applicant cards display block, unit, contact info, and submission age

  @SC-04-04-02 @layer:flutter @linked @edge
  Scenario: Pending queue cards warn about duplicate, missing, and occupied flats
    Given pending registration requests for a duplicate application, a missing flat, and an occupied flat
    When the site manager views the approval queue
    Then the duplicate card warns that another pending application exists for that email and flat
    And the missing-flat card warns that the flat does not exist at the site
    And the occupied-flat card warns that a resident is already registered and names them

  @SC-04-04-06 @layer:flutter @linked @edge @role_manager
  Scenario: Queue cards show the submission age
    Given an application submitted 3 hours ago
    When the site manager views the approval queue
    Then its card reads "3 saat önce" instead of a raw timestamp
