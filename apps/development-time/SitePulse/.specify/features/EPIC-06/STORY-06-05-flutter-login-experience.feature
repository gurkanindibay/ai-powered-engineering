@EPIC-06 @STORY-06-05
Feature: Cross-platform Flutter login and registration experience
  The Flutter app offers email/password and Google sign-in and shows the active profile.

  @SC-06-05-01 @GUI-06-11 @linked @layer:gui @edge
  Scenario: Google sign-in option is offered on the login screen
    Given the user is on the SitePulse login screen
    When they tap the Google sign-in button
    Then the Google authentication flow starts

  @SC-06-05-02 @GUI-06-11 @linked @layer:gui
  Scenario: Google sign-in completes and the dashboard shows the Google profile
    Given the user is on the SitePulse login screen
    When they tap "Google ile Giriş Yap"
    Then the Google authentication flow completes
    And the app dashboard updates to show their Google profile picture and permissions

  @SC-06-05-03 @GUI-06-01 @linked @layer:gui @smoke @role_manager
  Scenario: Email and password sign-in opens the role dashboard
    Given the user is on the SitePulse login screen
    When they sign in with email and password
    Then the role's dashboard is shown

  @SC-06-05-04 @layer:flutter @linked @smoke @role_manager
  Scenario: Sign-in is a single form with no role choice
    Given the user is on the SitePulse login screen
    When the sign-in form is shown
    Then only the email and password are asked for, with Google sign-in offered
    And the sign-in button is exposed to assistive technology as a button
    And the account's role, as returned by the server, decides which dashboard opens

  @SC-06-05-05 @linked @layer:flutter @edge
  Scenario: Production profile hides developer role simulation controls
    Given a resident is using a live authenticated profile, including in debug builds
    When the profile role controls are displayed
    Then role simulation choices are hidden

  @SC-06-05-10 @linked @layer:flutter @edge
  Scenario: Test mode switches to accountant and auditor role previews
    Given a user opens the profile screen in test mode
    When the user selects the accountant role preview
    Then the active role changes to accountant
    When the user opens the profile screen again and selects the auditor role preview
    Then the active role changes to auditor

  @SC-06-05-06 @linked @layer:flutter @edge
  Scenario: The sign-in form does not prefill credentials in production
    Given a user opens the login screen outside test mode
    When the email and password fields are displayed
    Then both fields start empty

  @SC-06-05-07 @linked @layer:flutter @edge
  Scenario: Login screen fits narrow phones and large text
    Given the login screen is shown at phone and desktop widths in light and dark themes
    When the developer shortcuts are open or closed at normal or double text size
    Then no content overflows horizontally

  @SC-06-05-08 @linked @layer:gui @edge
  Scenario: Developer quick-login lists active accounts in live development mode
    Given the backend runs with development routes enabled outside production
    When a developer opens the quick-login panel on the login screen
    Then active accounts from active sites are listed and one-tap login issues a valid session

  @SC-06-05-09 @linked @layer:api @edge
  Scenario: Production never exposes developer quick-login routes
    Given the backend is configured for production with developer routes enabled
    When an unauthenticated client requests the developer user list or quick-login endpoint
    Then both developer endpoints return not found

  @SC-06-05-11 @linked @layer:flutter @edge
  Scenario: A lost session is explained on the sign-in screen
    Given this browser was signed in
    When the page is reloaded and the session cannot be restored
    Then the sign-in screen says the session ended

  @SC-06-05-12 @linked @layer:flutter @edge
  Scenario: A first visit shows no session message
    Given this browser never signed in
    When the sign-in screen opens
    Then no session message is shown

  @SC-06-05-13 @layer:flutter @linked
  Scenario: Rate-limited password sign-in explains when to retry
    Given the sign-in server returns HTTP 429
    When the user submits their credentials
    Then the sign-in screen displays the localized too-many-attempts message
    And the message includes the server's retry delay when supplied
