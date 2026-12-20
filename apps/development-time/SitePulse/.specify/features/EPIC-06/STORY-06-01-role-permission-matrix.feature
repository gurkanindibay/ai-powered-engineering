@EPIC-06 @STORY-06-01
Feature: Multi-role scoped permission matrix
  Roles map to capabilities, with site-wide and unit-level isolation enforced by the server.

  @SC-06-01-01 @GUI-06-09 @linked @layer:gui @core @role_homeowner
  Scenario: Home resident is restricted from site-wide management
    Given a user with role "HOME_RESIDENT" bound to unit "A Blok D:14"
    When they attempt to access site expense audit or invite other units
    Then access is denied with 403 Forbidden
    And they are permitted only to view dues and open tickets for "A Blok D:14"

  @SC-06-01-02 @layer:flutter @linked @core @role_homeowner
  Scenario: Show a localized reason for an authorization denial
    Given the backend returns a forbidden response with a specific reason
    When the application displays the error to the user
    Then the reason is shown in Turkish with its useful context preserved
