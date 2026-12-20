# Native clients store resident names, emails and dues as unencrypted JSON in
# app-private preferences (~/.sitepulse/sitepulse_preferences.json on Linux).
# Access protection relies on operating system file permissions.
@EPIC-01 @STORY-01-06
Feature: Offline cache and synchronization layer
  The dashboard degrades to the cached statement when offline.

  @SC-01-06-01 @GUI-01-05 @layer:gui @linked @edge @role_homeowner
  Scenario: Restore the resident dashboard after reopening offline
    Given the resident has synchronized the dashboard successfully
    And the app is closed and the device is disconnected
    When the resident reopens the app in the same authorized session
    Then the offline banner is shown and the last synchronized balance is restored

  @SC-01-06-02 @layer:flutter @linked @edge @role_homeowner
  Scenario: Restore the cached resident dashboard when the server is unavailable
    Given the resident has synchronized the dashboard successfully
    And the dashboard server returns an error
    When the resident opens the dashboard
    Then the last synchronized balance is restored

  @SC-01-06-03 @layer:flutter @linked @edge @role_homeowner
  Scenario: Clear the cached resident dashboard on logout
    Given the resident has a cached dashboard statement
    When the resident logs out
    Then the cached statement is removed from browser storage
