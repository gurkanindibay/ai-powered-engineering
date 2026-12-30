@EPIC-12 @STORY-12-11
Feature: Bulk block and unit creation UI
  Site managers create a block and a contiguous range of units in one step via BlockUnitsCreatePage.

  @SC-12-11-01 @layer:gui @linked @core @role_manager
  Scenario: Site manager creates a block and multiple units via BlockUnitsCreatePage
    Given the site manager opens BlockUnitsCreatePage from the units directory
    When submitting block name, starting unit number, unit count, floors, house type, and optional monthly dues
    Then POST /api/v1/site-admin/blocks creates the block and units and confirms with a toast

  @SC-12-11-02 @layer:backend @linked @edge @role_manager
  Scenario: A block name without the word Blok matches the existing block
    Given a site with a block named "C Blok"
    When flats are added with the block name "c"
    Then they go into "C Blok" and no second block is created

  @SC-12-11-03 @layer:flutter @linked
  Scenario: A refused house type is explained on screen and can be picked from a list
    Given a house type already exists with its monthly amount
    When the manager enters a different amount for it and creates the block
    Then the reason is scrolled into view
    And the existing house type can be picked, filling its amount

  @SC-12-11-04 @layer:flutter @linked @edge @role_manager
  Scenario: Duplicate flat refusal names the occupied numbers
    Given a block already contains flats 1 and 2
    When the manager tries to create those flats again
    Then the refusal names both occupied numbers
