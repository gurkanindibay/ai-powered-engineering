@EPIC-07 @STORY-07-07
Feature: Monthly dues periodic accrual and duplicate prevention
  Accrual runs from the scheduler or the manager UI and never charges a period twice.

  @SC-07-07-01 @GUI-07-10 @layer:gui @linked @smoke @role_manager
  Scenario: Manager accrues a period once and the completed action is blocked
    Given the site has units and the period "Ekim 2026" is not yet accrued
    When the manager runs the monthly accrual for period "Ekim 2026"
    Then a liability is created for every unit
    And the period row shows "Tüm daireler tahakkuk edildi" instead of an accrual button
    And the total number of liabilities is unchanged

  @SC-07-07-02 @layer:backend @linked @core
  Scenario: Scheduler batch accrues and prevents duplicate accrual
    Given the scheduler batch runs for a period
    When the batch runs a second time for the same period
    Then the second run accrues nothing

  @SC-07-07-03 @layer:flutter @linked @core @role_manager
  Scenario: Accrual confirmation dialog shows the duplicate prevention note
    Given the manager opens the dues management view
    When the manager opens the Toplu Aidat Tahakkuku dialog
    Then the confirmation dialog shows the duplicate prevention note

  @SC-07-07-04 @GUI-07-10 @layer:gui @linked @core @role_manager
  Scenario: Manual accrual charges each unit its tariff, not a fixed amount
    Given no operating budget is in force for the site
    And unit "B Blok 3" is a "3+1" with a tariff of 1800.00 and unit "A Blok 14" is a "2+1" with a tariff of 1400.00
    When the manager runs the monthly accrual for period "Ekim 2026" from the dues management view
    Then "B Blok 3" is charged 1800.00 and "A Blok 14" is charged 1400.00
    And a unit without a tariff is skipped and reported instead of being charged an invented amount

  @SC-07-07-05 @layer:unit @linked @core @role_manager
  Scenario: Period row explains completed accrual and disables its repeat action
    Given an open billing period with all 12 units already accrued
    When the manager views the period status row
    Then the row shows "Tahakkuk edildi" and "12/12 daire"
    And the accrual action is disabled

  @SC-07-07-06 @layer:unit @linked @role_manager
  Scenario: Skipped units are reported without leaving a completed period actionable
    Given an open billing period with 11 accrued units and 1 skipped unit out of 12
    When the manager views the period status row
    Then the row shows "Tahakkuk edildi" and "1 daire atlandı"
    And the accrual action is disabled

  # Pending: not automated in Gherkin yet; covered by unit or integration tests.
  @SC-07-07-07 @pending @role_manager
  Scenario: Scheduled accrual and collections run in production
    Given a production backend without an override
    When the service starts
    Then the monthly accrual and daily collections jobs are enabled

  @SC-07-07-08 @layer:flutter @linked @edge @role_manager
  Scenario: The accrual dialog proposes the next due date and warns on a past one
    Given today is after the 15th of the selected month
    When the site manager opens the accrual dialog
    Then the due date is the 15th of the following month
    And a past due date is shown with a warning

  @SC-07-07-09 @layer:flutter @linked @edge @role_manager
  Scenario: The accrual dialog measures dates from the site date
    Given the device date differs from the site date
    When the site manager opens the accrual dialog
    Then the period and past-due warning follow the site date

  @SC-07-07-10 @layer:flutter @linked @core
  Scenario: Bulk accrual starts after the opening date
    Given the opening balances are confirmed for a date
    When the manager opens the bulk accrual
    Then earlier months are not offered and the screen says why

  @SC-07-07-11 @layer:backend @linked @core @role_manager
  Scenario: A vacant flat that was skipped is counted once
    Given flats that are vacant and also skipped by the accrual
    When the period card is built
    Then each flat is counted only as vacant

  @SC-07-07-12 @layer:flutter @linked @core @role_manager
  Scenario: Zero-accrual bulk attempt shows a warning instead of success
    Given a bulk accrual attempt accrues zero units
    When the manager submits the accrual dialog
    Then the result snackbar uses the warning style rather than green success

  @SC-07-07-13 @layer:backend @linked @core @role_manager
  Scenario: Ownerless flats are checked before tariffs and leave an empty attempt accruable
    Given a site has ownerless flats that also lack a tariff
    When the manager runs the monthly accrual for the period
    Then the ownerless flats are reported as lacking an owner instead of a missing tariff
    And when all flats are ownerless no period is recorded so the month can be accrued once owners and tariffs exist

  @SC-07-07-14 @layer:backend @linked @core
  Scenario: Scheduled accrual applies an existing advance under the scheduler identity
    Given a unit with an existing owner advance balance
    When the monthly accrual runs under the dues-scheduler service identity
    Then the existing advance is applied to the newly accrued liability
    And non-offset writes remain rejected by the scheduler audit trigger guard

  @SC-07-07-15 @layer:flutter @linked @edge @role_manager
  Scenario: A second accrual previews only the flats not billed yet
    Given a month with one flat already billed
    When the manager opens the bulk accrual again
    Then the estimated total counts only the other flats

  @SC-07-07-16 @layer:backend @linked @edge @role_manager
  Scenario: A sale split preview names the late fee the seller keeps
    Given an overdue sale month due with a late fee
    When the manager previews a mid-month sale
    Then the seller's share of the late fee is stated
