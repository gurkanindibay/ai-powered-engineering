@EPIC-06 @STORY-06-04
Feature: JWT claims, profile inspection and session handling
  Tokens carry the user's claims; the client exposes the profile, password change and logout.

  # Pending: browser coverage for the combined profile and view switch journey is not yet automated.
  @SC-06-04-07 @layer:gui @pending
  Scenario: Profile and manager view explain their separate controls
    Given a manager also has an owner profile for A Blok daire 1
    When the manager views the dashboard and profile
    Then the dashboard explains that changing the view keeps the current permissions
    And the profile explains that switching duties changes access
    And the owner profile identifies the unit as A Blok D:1

  @SC-06-04-01 @layer:backend @linked
  Scenario: User inspects their active profile and permissions
    Given an authenticated session for "Kat Maliki"
    When inspecting authentication claims
    Then response returns role "HOME_OWNER", unitId "d-14", and permission set including "UNIT_INVITE_CO_RESIDENT"

  @SC-06-04-09 @layer:flutter @linked @core @role_manager
  Scenario: User reads their permissions as grouped plain-language tasks
    Given a site manager is signed in
    When they open "Yetkilerim" from the profile
    Then their permissions are grouped by task with Turkish labels and no permission codes
    And actions that need the password again are marked "Ek doğrulama"
    And the place the permissions apply to is stated once

  @SC-06-04-02 @GUI-06-07 @linked @layer:gui @core @role_homeowner
  Scenario: Home owner changes the password from the profile and signs in again
    Given the home owner is signed in
    When the home owner changes the password from the profile sheet and logs out
    Then signing in with the new password succeeds
    And the old password is rejected

  @SC-06-04-03 @GUI-06-08 @linked @layer:gui @smoke @role_homeowner
  Scenario: Logout returns to the login screen
    Given the home owner is signed in
    When the home owner logs out
    Then the login screen is shown and no dashboard data remains

  @SC-06-04-04 @GUI-06-08 @linked @layer:gui @core @role_manager
  Scenario: Browser back after logout does not re-enter the session
    Given the manager is signed in
    When the manager logs out and navigates back
    Then the cockpit is not shown

  @SC-06-04-05 @GUI-06-10 @linked @layer:gui @core @role_manager
  Scenario: Manager switches between the cockpit and the own flat
    Given the manager cockpit is shown with 3 navigation tabs
    When the manager switches to the own flat and back
    Then the own flat shows 2 navigation tabs and the cockpit shows 3 again

  @SC-06-04-06 @GUI-06-08 @linked @layer:gui @core @role_homeowner
  Scenario: Cancelling the logout confirmation keeps the session
    Given the home owner is signed in
    When the home owner opens logout and cancels the confirmation
    Then the session is kept

  # Pending: covered by backend integration and Flutter unit tests; a dedicated browser reload E2E step is not yet written (no open tracking issue)
  @SC-06-04-08 @pending @layer:gui @core @role_homeowner
  Scenario: Browser refresh preserves the session via HttpOnly cookie and logout clears it
    Given the home owner is signed in on Flutter Web
    When the browser reloads the page
    Then the session is restored from the HttpOnly refresh cookie and fresh profile permissions are loaded
    And after logging out a subsequent browser reload stays on the login screen
