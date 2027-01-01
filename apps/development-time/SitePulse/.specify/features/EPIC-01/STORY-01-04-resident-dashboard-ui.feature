@EPIC-01 @STORY-01-04
Feature: Material 3 resident dashboard screens
  Hero balance card, overdue badge and quick actions.

  @SC-01-04-01 @GUI-01-01 @layer:gui @linked @smoke @role_homeowner
  Scenario: Render resident hero balance with overdue amount
    Given an overdue dues liability of 1400.00 that is 10 days past due
    When the resident launches the app
    Then the Hero Balance Card displays the backend total

  @SC-01-04-02 @GUI-01-02 @layer:gui @linked @smoke @role_homeowner
  Scenario: Render zero balance without overdue badge
    Given a resident with no dues
    When the resident launches the app
    Then the Hero Balance Card displays 0.00 and no overdue badge is shown

  @SC-01-04-03 @layer:gui @linked @core @role_homeowner
  Scenario: Action buttons meet touch target size and unapproved features are hidden
    When the resident launches the app
    Then all action buttons meet the 48dp touch target accessibility requirement
    And unapproved sub-meter features "Sayaç Gir" and "Rezervasyon" are hidden

  @SC-01-04-04 @layer:gui @linked @role_homeowner
  Scenario: Resident issue form text controls have accessible names
    When the resident opens the request form from the dashboard
    Then the issue description field exposes its visible label to assistive technology

  # Pending: backend persistence is covered by integration tests; GUI e2e step not automated yet.
  @SC-01-04-05 @pending @core @role_homeowner
  Scenario: Resident issue report is stored by the backend and answered with its real reference
    When the resident submits a request with a category and a description
    Then the backend stores the report for the unit and the confirmation shows the server-issued reference

  # Pending: widget tests cover it; GUI e2e step not automated yet.
  @SC-01-04-06 @pending @core @role_homeowner
  Scenario: Announcements badge and list come from real site announcements
    Given the site has published no announcement
    When the resident opens the announcements page
    Then an empty state is shown, the badge is hidden, and no fabricated announcement appears

  @SC-01-04-07 @layer:flutter @linked @core @role_resident
  Scenario: The home card totals every unpaid month
    Given the resident's oldest month is paid and two later months are overdue
    When the resident opens the home screen
    Then the card shows the sum of the two overdue months with a pay button
    And a tenant sees no owner responsibility badge

  @SC-01-04-08 @layer:flutter @linked @core @role_resident
  Scenario: An unpaid charge is never shown as settled
    Given a tenant charge that is open and has no delay fee yet
    When the tenant opens the home screen
    Then the card says the payment is awaited or overdue, without the owner responsibility tag

  @SC-01-04-09 @layer:flutter @linked @core @role_resident
  Scenario: Filed fault reports can be read back
    Given a resident has filed a fault report
    When the resident opens the report form, or the manager opens the requests section
    Then the report is listed with its category, description and reference

  @SC-01-04-10 @layer:backend @linked @core @role_manager
  Scenario: Management answers a resident's fault report
    Given a resident filed a fault report
    When the manager sets its status and writes a note
    Then the resident reads the new status and the note on the report

  @SC-01-04-11 @layer:flutter @linked @edge @role_manager
  Scenario: The fault report screen shows the whole description
    Given a long fault report
    When the manager opens its status screen
    Then the description is in the body and is not cut

  @SC-01-04-12 @layer:flutter @linked @edge @role_manager
  Scenario: The manager home counts open fault reports
    Given one open and one resolved fault report
    When the manager home is shown
    Then a card names one open report

  # Pending: A widget test for this navigation placement has not been implemented.
  @SC-01-04-13 @pending @core @role_resident
  Scenario: A resident can reach the statement before the balance cards
    Given an owner has a capital debt on the active unit
    When the owner opens the home screen
    Then the account statement entry appears before the balance cards
    And the entry opens the active unit statement

  @SC-01-04-14 @layer:flutter @linked @edge @role_resident
  Scenario: Issue reports communicate the description minimum and category selection
    When a resident opens the issue report form
    Then the description minimum is visible before submission
    And the category choices expose mutually exclusive selection semantics

  @SC-01-04-15 @layer:flutter @linked @core @role_homeowner
  Scenario: Dairem shows one labelled IBAN block with a named copy button
    Given the resident opens the Dairem tab with a virtual IBAN
    When the IBAN sections are shown
    Then only one IBAN block is shown
    And its copy button has a text label

  @SC-01-04-16 @layer:flutter @linked @core @role_homeowner
  Scenario: A home action badge sits outside the tile icon
    Given the resident has an unread announcement count
    When the home action tiles are shown on a phone
    Then the count badge does not cover the tile icon

@SC-01-04-17 @layer:flutter @linked @core @role_homeowner
  Scenario: The owner's joint liability uses one Turkish term on the home screen
    Given an owner's home screen shows a jointly liable tenant amount
    When the statement entry and its chip are read
    Then both use müşterek sorumluluk and never müteselsil
