@EPIC-06 @STORY-06-07
Feature: Self-service account activation, password recovery, and email-change confirmation
  Invited and registered users redeem single-use SHA-256 token links via AccountLinkScreen
  to activate accounts, reset forgotten passwords, or confirm login email changes.

  @SC-06-07-01 @layer:gui @linked @core
  Scenario: User activates account or resets password through AccountLinkScreen
    Given a user receives a single-use activation or password-reset token
    When the user visits /activate or /reset-password in AccountLinkScreen and submits a valid new password
    Then the backend verifies the SHA-256 token hash, updates the credential, and marks the token as used
    And active sessions and prior recovery links are invalidated

  # Pending: Dedicated Gherkin test linkage for email-change confirmation and recovery trigger invalidation.
  @SC-06-07-02 @pending
  Scenario: Confirming an email change invalidates prior sessions and open password-reset tokens
    Given an authenticated user requested an email change and holds a single-use confirmation token
    When the token is redeemed at /confirm-email via POST /api/v1/auth/confirm-email
    Then the user's login email is updated and previous sessions and open recovery links are invalidated

  @SC-06-07-03 @layer:flutter @linked @edge
  Scenario: Opening a second activation link resets the form
    Given the first account was activated in the browser
    When another activation token is opened in the same tab
    Then the password form is shown for the new token
