@EPIC-08 @STORY-08-11
Feature: Actions-first unit workspace
  A unit is operated from a workspace that separates actions from information.

  @SC-08-11-01 @GUI-08-15 @layer:flutter @linked @core @role_manager
  Scenario: Workspace actions follow the unit's allowed commands
    Given Unit "B Blok 24" is TENANT_OCCUPIED with Owner "Kemal Ev Sahibi"
    When the Site Manager opens the unit workspace in actions mode
    Then the workspace offers replace tenant, owner takes back, move-out and title transfer
    And the workspace offers no tenant move-in and no owner rents out action

  @SC-08-11-02 @layer:flutter @linked @core @role_manager
  Scenario: Workspace information keeps the operating and capital ledgers separate
    Given Unit "B Blok 24" is TENANT_OCCUPIED with Owner "Kemal Ev Sahibi"
    When the Site Manager opens the unit workspace in information mode
    Then the operating dues balance and the capital balance are shown as separate rows
    And the manager returns to the unit list with the return button

  @SC-08-11-03 @layer:flutter @linked @core @role_manager
  Scenario: Returning from unit workspace restores directory context and focus
    Given the Site Manager has filtered the unit directory
    When the manager opens the unit workspace from a directory row and returns
    Then the directory filter and search query are preserved
    And focus is restored to the initiating row action

  @SC-08-11-04 @layer:flutter @linked @core @role_manager
  Scenario: Unowned vacant unit offers owner registration with pre-filled unit details
    Given Unit "A Blok 15" is VACANT with no owner on record
    When the Site Manager opens the unit workspace in actions mode and selects "Kat Maliki Tanımla"
    Then the owner registration form opens with "A Blok" and unit "15" pre-filled and locked
    And when an owner is already on record, the workspace does not offer "Kat Maliki Tanımla"
    And when the unit has a tenant but no owner, the workspace does not offer "Kat Maliki Tanımla" so the tenant is never archived

  @SC-08-11-05 @layer:api @linked @core @role_manager
  Scenario: Home-owners endpoint returns an empty owner name for an unowned unit
    Given a unit has no owner on record
    When the Site Manager requests the home-owners list for the site
    Then the unowned unit reports an empty owner_full_name and null owner_person_id

  @SC-08-11-06 @layer:flutter @linked @core @role_manager
  Scenario: Deleting a unit names the flat and everyone detached from it
    Given Unit "B Blok 24" is TENANT_OCCUPIED with Owner "Kemal Ev Sahibi"
    When the Site Manager chooses delete in the unit workspace
    Then the confirmation says the flat "B Blok Daire 24" itself will be deleted
    And the confirmation lists the owner and the tenant who will be detached
    And a different household resident who shares the owner's name is still listed

  @SC-08-11-07 @layer:backend @linked @core @role_manager
  Scenario: Deleting a flat never removes another flat that shares a number with a user
    Given a vacant flat whose identifier equals the user identifier of another flat's owner
    When the Site Manager deletes the vacant flat
    Then only that flat is removed and the other flat keeps its charges

  # Pending: no widget or GUI test drives this screen path yet.
  @SC-08-11-08 @layer:flutter @pending @role_manager
  Scenario: The workspace of an owing flat offers collection and reminder
    Given a flat with overdue debt
    When the Site Manager opens its workspace
    Then "Tahsilat Gir" and "Hatırlat" are offered
    And a flat without debt offers neither

  @SC-08-11-09 @layer:flutter @linked @core @role_manager
  Scenario: Ownership transfer appears before unit history
    Given a unit permits an ownership transfer
    When the manager opens its actions
    Then the ownership transfer action appears before the unit history action
    And on a phone it is visible above the fixed navigation when the workspace opens

  @SC-08-11-90 @layer:flutter @linked @edge @role_manager
  Scenario: The house type of an existing flat can be changed
    Given a flat opened in information mode
    When the manager picks another house type
    Then the flat carries that type
