@EPIC-04 @STORY-04-05
Feature: One-tap approval and resident credential provisioning
  Approving an applicant activates the account and issues a resident password.

  @SC-04-05-01 @GUI-04-03 @layer:gui @linked @smoke @role_manager
  Scenario: Approve applicant and provision account
    Given pending application for "Kerem Yılmaz" (B Blok D:18)
    When Site Manager taps "✓ Onayla & Şifre Üret"
    Then account is activated with generated password "SP-SAKIN-XXXX"
    And confirmation dialog displays credentials
    And Kerem Yılmaz appears in the site dues ledger
    And pending badge decrements from 2 to 1

  @SC-04-05-02 @GUI-04-05 @layer:gui @linked @core @role_resident
  Scenario: Approved resident signs in with the issued password
    Given the applicant "Kerem Yılmaz" was approved with a generated password
    When the resident logs in with the issued password
    Then a password change is forced
    And the dashboard for B Blok D:18 is shown

  @SC-04-05-04 @layer:backend @linked @edge
  Scenario: Approving a registration uses the existing flat
    Given "A Blok" contains flat 14 and there is no block named "Z"
    And older applications refer to "A" flat 14 and "Z" flat 99
    When the manager approves the application for "A" flat 14
    Then the applicant is linked to the existing flat
    And the manager cannot approve the application for "Z" flat 99
    And approval creates no blocks or flats

  @SC-04-05-03 @layer:flutter @linked @role_manager
  Scenario: Manager can copy the temporary password after approval
    Given a successful registration approval with a temporary password
    When the site manager views the confirmation
    Then the confirmation states that the temporary password was not sent by SMS or email
    And the manager can copy the displayed temporary password for manual sharing

  @SC-04-05-05 @layer:backend @linked @edge
  Scenario: A tenant approval starts on the move-in date the manager gives
    Given a pending tenant application for a vacant flat
    When the manager approves it with a move-in date
    Then the tenant's occupancy starts on that date
    And a move-in date in the future is refused
    And a move-in date before the flat became vacant is refused

  @SC-04-05-06 @layer:flutter @linked @role_manager
  Scenario: Approving a tenant application asks for confirmation first
    Given a pending tenant application for an owner-occupied flat
    When the manager taps the approval button
    Then the current and the new occupancy are shown with a move-in date
    And nothing is approved until the manager confirms

  @SC-04-05-07 @layer:backend @linked @edge
  Scenario: A recorded tenant receives a login through a matching application
    Given a manager recorded a tenant without an email or login
    And the tenant submits an application with the same name for that flat
    When the manager approves the application
    Then the login belongs to the existing tenant person
    And the occupancy and ownership records remain unchanged
    And the tenant can sign in with the temporary password

  @SC-04-05-08 @layer:flutter @linked @role_manager
  Scenario: Approving an owner application asks for confirmation first
    Given a pending owner application for a flat
    When the manager taps the approval button
    Then the current and expected owner and occupancy are shown
    And nothing is approved until the manager confirms
