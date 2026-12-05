@EPIC-01 @STORY-01-06
Feature: Offline cache and synchronization layer
  The dashboard degrades to the cached statement when offline.

  @SC-01-06-01 @GUI-01-05 @layer:gui @linked @edge @role_homeowner
  Scenario: Restore the resident dashboard after reopening offline
    Given the resident has synchronized the dashboard successfully
    And the app is closed and the device is disconnected
    When the resident reopens the app in the same authorized session
    Then the offline banner is shown and the last synchronized balance is restored
