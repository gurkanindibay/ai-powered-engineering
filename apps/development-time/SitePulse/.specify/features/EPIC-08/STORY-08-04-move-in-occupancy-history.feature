@EPIC-08 @STORY-08-04
Feature: Move-in and historical occupancy audit trail
  A move-in opens a new occupancy session and the history lists all occupants.

  @SC-08-04-01 @GUI-08-05 @layer:gui @linked @core @role_manager
  Scenario: New tenant moves in and past occupancy history is retrievable
    Given Unit "B Blok D:12" is VACANT with past tenant "Zeynep Kaya"
    When the Site Manager registers new Tenant "Mehmet Demir" starting 2026-11-01
    Then a new active occupancy session is opened for Mehmet Demir
    And Unit "B Blok D:12" status transitions to TENANT_OCCUPIED
    When the Site Manager views the occupancy history timeline
    Then the timeline lists Zeynep Kaya "Left with 1500.00" followed by Mehmet Demir "Active"

  @SC-08-04-02 @GUI-08-01 @layer:gui @linked @smoke @role_manager
  Scenario: Tenant move-in opens an active tenant session
    Given Unit "B Blok D:3" is VACANT of tenant
    When the Site Manager registers new Tenant "Selin Demir"
    Then an active TENANT occupancy session is opened for Selin Demir

  @SC-08-04-03 @layer:flutter @linked @role_manager
  Scenario: A move-in refusal is explained and dated by the server's day
    Given the server's today is earlier than the device's date
    When the manager opens a move-in or move-out form
    Then the date defaults to the server's today
    And a refused future date is explained in Turkish next to the date field

  @SC-08-04-04 @layer:flutter @linked @role_manager
  Scenario: A manager can share a site registration invitation after tenant move-in
    Given the manager has completed a tenant move-in
    When the manager creates an application invitation
    Then the site registration link is available to share
    And the invitation explains that registration requires manager approval

  @SC-08-04-05 @layer:flutter @linked @role_manager
  Scenario: Tenant move-in records the chosen move-in date
    Given a flat with no tenant
    When the Site Manager moves a tenant in with a move-in date in the past
    Then the tenant session starts on that date

  @SC-08-04-06 @layer:backend @linked @role_resident
  Scenario: The flat owner sees who the tenant is and nothing more
    Given a flat rented to a tenant
    When the flat owner opens the household screen
    Then the tenant name and move-in date are shown without contact details or payments
    And the read is recorded in the financial access log
    And the tenant and other residents are refused

  # Pending: Browser journey needs a completed tenant move-in fixture.
  @SC-08-04-99 @layer:gui @pending @role_manager
  Scenario: The site invitation opens once after a tenant move-in
    Given a manager completes a tenant move-in
    When the manager creates an application invitation
    Then only the site invitation dialog opens
    And no error toast appears

  @SC-08-04-09 @layer:backend @layer:flutter @linked @core
  Scenario: A moved-out tenant keeps their own receipts and refunds
    Given a tenant moved out with nothing open
    When they sign in
    Then their past flat is offered
    And they read only their own receipts and refunds

  @SC-08-04-10 @layer:flutter @linked @edge @role_resident
  Scenario: A former occupant opens their historical statement directly
    Given a former tenant has an outstanding charge on a past flat
    When the tenant signs in
    Then the historical statement is loaded without requesting the current dashboard
