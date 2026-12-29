@EPIC-06 @STORY-06-03
Feature: Google ID token authentication and account linking
  Sign in with Google links an existing account by email or provisions a new one.

  @SC-06-03-01 @layer:backend @linked
  Scenario: Sign in with Google links existing account
    Given an existing user registered with email "ahmet.yilmaz@gmail.com"
    When they authenticate using a verified Google ID token with matching email
    Then the Google subject ID and avatar URL are linked to their account
    And an authenticated session is returned with auth_provider "GOOGLE"

  @SC-06-03-02 @GUI-06-11 @linked @layer:gui @edge
  Scenario: Google sign-in button starts the provider flow
    Given the login screen is shown
    When the user taps the Google sign-in button
    Then the browser is sent to the Google sign-in host

  @SC-06-03-03 @layer:flutter @linked @edge
  Scenario: An unknown Google account is told it needs an invitation link
    Given a Google account whose e-mail belongs to no SitePulse user
    When it is used to sign in without an invitation
    Then the message says there is no account and an invitation link is needed

  @SC-06-03-04 @layer:flutter @linked @edge
  Scenario: A password account is told to sign in with its password
    Given a password account with no linked Google identity
    When Google sign-in is used with the same e-mail
    Then the message says to sign in with the e-mail and password
