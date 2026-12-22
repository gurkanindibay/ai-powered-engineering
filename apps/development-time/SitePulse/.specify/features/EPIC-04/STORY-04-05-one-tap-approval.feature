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

  # Pending: The browser journey does not verify the delivery notice or clipboard contents.
  @SC-04-05-03 @layer:gui @pending @role_manager
  Scenario: Manager can copy the temporary password after approval
    Given a pending registration application
    When the site manager approves the application
    Then the confirmation states that the temporary password was not sent by SMS or email
    And the manager can copy the displayed temporary password for manual sharing
