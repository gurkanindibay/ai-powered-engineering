@EPIC-12 @STORY-12-04
Feature: People directory
  The people directory shares responsive paging and restoration behavior with the unit directory.

  @SC-12-04-01 @GUI-12-01 @layer:gui @linked @core
  Scenario: People paging and activation filters use the server query
    Given the people directory contains more than one page
    When the manager opens the next page and filters for pending activation
    Then the requested page and filter are sent to the directory API
    And the matching people are shown through the shared directory scaffold

  @SC-12-04-02 @layer:gui @linked @core
  Scenario: People search and directory position survive restoration
    Given the manager has searched and paged through the people directory
    When the app restores the people directory
    Then the search, filters, page size and page are restored

  @SC-12-04-03 @GUI-12-01 @layer:gui @linked @core
  Scenario: Manager opens the Kişiler sub-tab directly from Sakinler & Malikler
    Given the manager is on the Sakinler & Malikler tab
    When the manager selects the Kişiler sub-tab
    Then the embedded people directory opens without pushing a fullscreen module

  @SC-12-04-04 @GUI-12-01 @layer:gui @linked @core
  Scenario: Manager creates a standalone person from Yeni Kişi Ekle and is offered a next step
    Given the manager is on the Kişiler sub-tab
    When the manager taps Yeni Kişi Ekle and saves a new person
    Then the person is created via the persons API and the directory refreshes
    And the manager is offered to assign the person to a unit or give a role

  @SC-12-04-05 @layer:flutter @linked @core @role_manager
  Scenario: People rows stay readable on phones
    Given the screen is 375 pixels wide
    When the manager opens the people directory
    Then badges sit under the contact lines and roles are shown in Turkish

  @SC-12-04-06 @layer:flutter @linked @core @role_manager
  Scenario: A person row and card name the flat and what that role owes
    Given a tenant of a flat with open tenant debt and owner debt
    When the manager opens the people list and the person card
    Then both show the flat and only the tenant's debt

  @SC-12-04-07 @layer:flutter @linked @core @role_manager
  Scenario: A sold flat's debt stays with the person liable for each charge
    Given a former owner and a buyer each have open debt on the same sold flat
    When the manager opens the people list and both person cards
    Then the buyer shows only their own debt on the flat
    And the former owner shows their own open debt on the ended unit relation

  @SC-12-04-08 @layer:backend @linked @edge @role_accountant
  Scenario: Read-only person cards do not advertise management actions
    Given an accountant can read a person card
    When the accountant opens the card
    Then the allowed actions do not include editing or login removal
