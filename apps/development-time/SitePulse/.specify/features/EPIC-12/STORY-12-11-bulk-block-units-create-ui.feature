@EPIC-12 @STORY-12-11
Feature: Bulk block and unit creation UI
  Site managers create a block and a contiguous range of units in one step via BlockUnitsCreatePage.

  # Pending: Dedicated Gherkin test linkage for BlockUnitsCreatePage bulk block and unit creation form.
  @SC-12-11-01 @pending
  Scenario: Site manager creates a block and multiple units via BlockUnitsCreatePage
    Given the site manager opens BlockUnitsCreatePage from the units directory
    When submitting block name, starting unit number, unit count, floors, house type, and optional monthly dues
    Then POST /api/v1/site-admin/blocks creates the block and units and confirms with a toast
