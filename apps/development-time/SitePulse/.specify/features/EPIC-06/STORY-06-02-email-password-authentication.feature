@EPIC-06 @STORY-06-02
Feature: Email and password registration and authentication
  Users register with a validated password and sign in with it.

  @SC-06-02-01 @layer:backend @linked
  Scenario: User registers and authenticates with password
    Given a new user provides valid registration details with password "GucluSifre2026!"
    When registration is submitted
    Then user entity is created with hashed password and provider "LOCAL"
    And logging in with matching credentials issues a valid JWT access token

  @SC-06-02-02 @GUI-06-01 @linked @layer:gui @smoke @role_manager
  Scenario: Site manager signs in and reaches the cockpit
    Given the manager login form is shown
    When the manager submits valid credentials
    Then the manager cockpit is shown

  @SC-06-02-03 @GUI-06-02 @linked @layer:gui @smoke @role_homeowner
  Scenario: Home owner signs in and reaches the resident dashboard
    Given the home owner login form is shown
    When the home owner submits valid credentials
    Then the resident dashboard is shown

  @SC-06-02-04 @GUI-06-03 @linked @layer:gui @smoke @role_manager
  Scenario: Wrong password shows an error and stays on the login screen
    When the manager submits a wrong password
    Then the login error banner is shown
    And the login screen is still displayed

  @SC-06-02-05 @GUI-06-05 @linked @layer:gui @core @role_manager
  Scenario: Clearing the login cache empties the credential fields
    When the user clears the login cache
    Then the email and password fields are empty

  @SC-06-02-06 @GUI-06-04 @linked @layer:gui @edge @role_manager
  Scenario: Empty password is rejected without a request
    When the manager submits the form with an empty password
    Then a validation message is shown
    And no login request is sent

  # Pending: browser coverage for the email delivery and recovery journey.
  @SC-06-02-07 @pending @layer:gui
  Scenario: A password user recovers access by email
    Given a user has a password account and has forgotten the password
    When the user requests a recovery link and sets a new password
    Then the user can sign in with the new password
    And the recovery link and previous sessions are no longer usable

  # Pending: browser coverage for invited account recovery.
  @SC-06-02-08 @pending @layer:gui
  Scenario: An invited user sets their first password through recovery
    Given an invited user has not set a password
    When the user requests a recovery link and sets a new password
    Then the user can sign in with the new password
    And an earlier activation link cannot change the password

  @SC-06-02-09 @layer:backend @linked @edge
  Scenario: A repeated six-digit block is refused as predictable
    Given a user is choosing a password
    When the user enters "123456123456"
    Then the password is refused

  @SC-06-02-10 @layer:backend @linked @edge
  Scenario: A password change to the account name is refused
    Given a signed-in user named "Deniz Kaya"
    When the user changes the password to "deniz kaya"
    Then the change is refused

  @SC-06-02-11 @layer:flutter @linked @edge @role_auditor
  Scenario: An expired session does not carry its page into the next login
    Given a manager's session has expired on a manager page
    When an auditor signs in on the same browser
    Then the auditor sees their home without a restricted-page banner
