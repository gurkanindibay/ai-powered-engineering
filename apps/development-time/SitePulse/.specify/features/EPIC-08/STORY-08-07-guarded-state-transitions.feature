@EPIC-08 @STORY-08-07
Feature: Guarded state transitions
  Illegal occupancy commands are rejected with the current state and change no data.

  @SC-08-07-01 @GUI-08-11 @layer:backend @linked @edge @role_manager
  Scenario: move-out is rejected on a VACANT unit
    Given a unit in state VACANT
    When the Site Manager requests move-out
    Then the request is rejected and the unit remains in state VACANT
    And no occupancy or ownership row is inserted or modified

  @SC-08-07-02 @GUI-08-11 @layer:backend @linked @edge @role_manager
  Scenario: tenant move-in is rejected on a OWNER_OCCUPIED unit
    Given a unit in state OWNER_OCCUPIED
    When the Site Manager requests tenant move-in
    Then the request is rejected and the unit remains in state OWNER_OCCUPIED
    And no occupancy or ownership row is inserted or modified

  @SC-08-07-03 @GUI-08-11 @layer:backend @linked @edge @role_manager
  Scenario: owner move-in is rejected on a OWNER_OCCUPIED unit
    Given a unit in state OWNER_OCCUPIED
    When the Site Manager requests owner move-in
    Then the request is rejected and the unit remains in state OWNER_OCCUPIED
    And no occupancy or ownership row is inserted or modified

  @SC-08-07-04 @GUI-08-11 @layer:backend @linked @edge @role_manager
  Scenario: tenant move-in is rejected on a TENANT_OCCUPIED unit
    Given a unit in state TENANT_OCCUPIED
    When the Site Manager requests tenant move-in
    Then the request is rejected and the unit remains in state TENANT_OCCUPIED
    And no occupancy or ownership row is inserted or modified

  @SC-08-07-05 @GUI-08-11 @layer:backend @linked @edge @role_manager
  Scenario: owner move-in is rejected on a TENANT_OCCUPIED unit
    Given a unit in state TENANT_OCCUPIED
    When the Site Manager requests owner move-in
    Then the request is rejected and the unit remains in state TENANT_OCCUPIED
    And no occupancy or ownership row is inserted or modified

  @SC-08-07-06 @GUI-08-11 @layer:backend @linked @edge @role_manager
  Scenario: tenant move-in is rejected on a UNOWNED, VACANT unit
    Given a unit in state UNOWNED, VACANT
    When the Site Manager requests tenant move-in
    Then the request is rejected and the unit remains in state UNOWNED, VACANT
    And no occupancy or ownership row is inserted or modified

  @SC-08-07-07 @GUI-08-11 @layer:backend @linked @edge @role_manager
  Scenario: owner move-in is rejected on a UNOWNED, VACANT unit
    Given a unit in state UNOWNED, VACANT
    When the Site Manager requests owner move-in
    Then the request is rejected and the unit remains in state UNOWNED, VACANT
    And no occupancy or ownership row is inserted or modified

  @SC-08-07-08 @layer:backend @linked @edge @role_manager
  Scenario: Registration approval respects the unit state
    Given Unit "A Blok D:4" is TENANT_OCCUPIED with Tenant "Selin Demir"
    When a resident registration request for the same unit is approved as tenant
    Then the approval is rejected with the reason that the unit is occupied
    And Selin Demir remains the active tenant

  @SC-08-07-09 @layer:flutter @linked @core @role_manager
  Scenario: Resident details cannot change occupancy
    Given an existing unit with an active tenant and household members
    When the manager opens resident details
    Then occupancy is displayed as read-only with guidance to use unit actions
    And owner and tenant person cards remain accessible
    And there is no occupancy selector or general save action
    When the manager closes resident details
    Then occupancy, ownership and household members are unchanged
    And the unit workspace still offers tenant replacement and owner return

  @SC-08-07-10 @layer:flutter @linked @core @role_manager
  Scenario Outline: Owner details preserve owner-occupied and vacant states
    Given an owned unit in state <state> with no tenant
    When the manager opens owner details
    Then the current occupancy is read-only and the owner person card is accessible
    And no tenant card or occupancy save action is shown
    When the manager closes owner details
    Then ownership and occupancy remain unchanged

    Examples:
      | state          |
      | OWNER_OCCUPIED |
      | VACANT         |

  @SC-08-07-11 @layer:flutter @linked @edge @role_manager
  Scenario: Manager sees what to do when tenant registration approval is refused
    Given a pending tenant application the server refuses because the unit has no registered owner
    When the manager tries to approve it
    Then the manager sees Turkish guidance to check the unit and register its owner first
    And the application stays in the approval queue

  @SC-08-07-12 @layer:backend @linked @edge @role_manager
  Scenario: Tenant registration approval reports a missing owner
    Given a pending tenant application for a unit with no registered owner
    When the manager tries to approve it
    Then the API returns a conflict with code REGISTRATION_OWNER_REQUIRED
    And the application remains pending

  @SC-08-07-13 @layer:backend @linked
  Scenario: A newly approved tenant sees none of the owner's debt
    Given a vacant flat whose owner still owes dues
    When the manager approves a tenant for the flat and the tenant opens the statement
    Then only the tenant's own section is returned
