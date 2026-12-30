@EPIC-12 @STORY-12-09
Feature: Person import from Excel
  A site manager registers many owners from an Excel (.xlsx) or CSV file and starts from a downloadable template.

  @SC-12-09-01 @layer:flutter @linked @core @role_manager
  Scenario: The Excel template matches the import columns
    Given the manager opens the person import page
    When the manager downloads the Excel template
    Then the workbook holds the import columns in order and one example row

  @SC-12-09-02 @layer:flutter @linked @core @role_manager
  Scenario: A file that is not an Excel workbook is rejected
    Given the manager picks a file named like an Excel workbook that is not one
    When the file is read
    Then the import page shows an error and keeps the previous content

  @SC-12-09-03 @layer:backend @linked @core @role_manager
  Scenario: Owners are imported into flats created in bulk
    Given a site whose flats were created in bulk and are vacant
    When the manager imports owners and tenants for those flats
    Then each person is attached to the flat, no flat is added
    And each flat keeps its house type, monthly due, floor and land share

  @SC-12-09-04 @layer:backend @linked @core @role_manager
  Scenario: Values given in the file apply to a vacant flat
    Given a vacant flat created in bulk
    When the imported row gives a floor, a land share or a monthly due
    Then the flat takes the given values and keeps its house type
    And a flat the import creates takes floor 0 as the ground floor

  @SC-12-09-05 @layer:backend @linked @core @role_manager
  Scenario: An occupied flat is still rejected
    Given a file that was already imported
    When the manager imports it again
    Then every row is reported as already imported
    And a row naming another person for an occupied flat is rejected

  @SC-12-09-06 @layer:backend @linked @core @role_manager
  Scenario: A flat number missing from an existing block is warned before commit
    Given a block whose flats were created in bulk
    When the manager checks a file naming a flat number the block does not have
    Then the row carries a warning that a new flat would be added

  @SC-12-09-07 @layer:flutter @linked @core
  Scenario: The flats list reloads after an import
    Given a manager imports people and flats from a file
    When the import is saved and the manager returns to the directory
    Then the flats list shows the imported flats and residents without signing in again

  @SC-12-09-08 @layer:backend @linked @edge
  Scenario: A flat created by an import takes the block's type
    Given a block whose flats are all "3+1"
    When a row names a flat number the block does not have
    Then the preview names the type and monthly dues the new flat will get
    And the import creates it with that type

  @SC-12-09-09 @layer:backend @linked @edge @role_manager
  Scenario: An imported owner needs no phone number
    Given a file whose row has no owner phone
    When the manager imports the file
    Then the owner is registered without a phone, as a person card allows

  @SC-12-09-10 @layer:flutter @linked @edge
  Scenario: Turkish letters written as XML character references are read
    Given a workbook that stores non-ASCII letters as numeric references
    When the file is read
    Then the names and yes-no values carry the Turkish letters

  # Pending: not automated in Gherkin yet; covered by unit or integration tests.
  @SC-12-09-11 @pending @role_manager
  Scenario: An owner of two flats imports as one person
    Given a file lists the same owner name and e-mail on two flats
    When the file is imported
    Then one person owns both flats and warnings read as Turkish sentences

  @SC-12-09-12 @layer:backend @linked @core @role_manager
  Scenario: The preview names an own amount for a new flat
    Given an import row for a new flat whose amount differs from the flat type tariff
    When the manager previews the import
    Then the note names it as the flat's own amount next to the type tariff

  @SC-12-09-13 @layer:backend @linked @edge @role_manager
  Scenario: An imported flat without a tariff is reported as unconfigured
    Given a flat with no configured type tariff
    When the manager imports its owner without a monthly due
    Then the result reports the missing tariff and no amount is available for tariff-based accrual
