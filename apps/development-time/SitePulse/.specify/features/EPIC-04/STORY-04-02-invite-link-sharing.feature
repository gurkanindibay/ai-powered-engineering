@EPIC-04 @STORY-04-02
Feature: Quick action and modal bottom sheet link sharing
  The manager shares the invitation link by copying it or through WhatsApp.

  @SC-04-02-01 @GUI-04-01 @layer:gui @linked @core @role_manager
  Scenario: Site Admin copies or shares invite link
    Given the Site Manager taps "Davet Linki"
    When the modal opens
    Then display the invitation URL with copy and WhatsApp share buttons
    And tapping "Linki Kopyala" copies the URL to the clipboard with confirmation

  @SC-04-02-02 @GUI-04-08 @layer:gui @linked @edge @role_manager
  Scenario: Empty approval queue shows an empty state
    Given no pending registration requests
    When the site manager views the dashboard
    Then "Onay Bekleyen Başvuru Bulunmuyor" is displayed

  @SC-04-02-03 @GUI-04-01 @layer:flutter @linked @core @role_manager
  Scenario: Site Admin shares the invite link through WhatsApp
    Given the invite link modal is open
    When the manager taps "WhatsApp ile Paylaş"
    Then a wa.me link carrying the invitation URL is opened in the external app

  @SC-04-02-04 @layer:flutter @linked @edge @role_manager
  Scenario: The invite sheet stays open after copying the link
    Given the invite link modal is open
    When the manager copies the link
    Then a copy confirmation is shown
    And the modal stays open so the link can also be shared through WhatsApp

  @SC-04-02-05 @layer:flutter @linked @core @role_manager
  Scenario: The WhatsApp message names the site and the expiry
    Given an invitation link for "Begonya Sitesi" valid until "30.12.2026"
    When the manager shares it through WhatsApp
    Then the message contains the site name, the expiry date and the invitation URL

  @SC-04-02-06 @layer:flutter @linked @edge @role_manager
  Scenario: The invite sheet subtitle is readable on a phone
    Given a phone-sized screen
    When the invite link modal opens
    Then its subtitle wraps onto a second line instead of being cut off

  @SC-04-02-07 @layer:flutter @linked @edge @role_manager
  Scenario: A created site invitation is not reported as failed
    Given the screen consumes the invitation as soon as it is published
    When the manager generates a site invitation link
    Then the action succeeds and no error message is set

  # Pending: A widget test for this navigation placement has not been implemented.
  @SC-04-02-08 @pending @core @role_manager
  Scenario: Invitation link is available near the top of the manager home
    Given a site manager can invite residents
    When the manager opens the home screen
    Then the invitation link action appears before the setup checklist and finance desk
    And the action opens the invitation sharing flow
