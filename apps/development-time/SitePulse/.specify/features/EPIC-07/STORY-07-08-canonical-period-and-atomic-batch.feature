@EPIC-07 @STORY-07-08
Feature: Canonical billing period and atomic accrual batch
  A period is one YYYY-MM key, a month is charged once whatever it is called, and a site's
  accrual commits completely or not at all.

  @SC-07-08-01 @layer:backend @linked @core @role_manager
  Scenario: Another spelling of an accrued month is a duplicate
    Given the site has 12 units and period "2026-10" is accrued
    When the manager accrues the period "ekim 2026"
    Then the request resolves to period "2026-10"
    And no liability is created and the response reports already_accrued
    And the period is shown as "Ekim 2026"

  @SC-07-08-02 @layer:backend @linked @edge @role_manager
  Scenario: A due date outside the period is rejected
    Given the site has units and period "2026-10" is not accrued
    When the manager accrues period "2026-10" with due date "2026-12-15"
    Then the request is rejected with status 400
    And no liability and no period row is created

  @SC-07-08-03 @layer:backend @linked @core
  Scenario: A failure partway through a batch writes nothing
    Given the site has 12 units and period "2026-10" is not accrued
    And the database fails while the 7th liability is written
    When the accrual for period "2026-10" runs
    Then no liability for period "2026-10" exists in the database or in memory
    And running the accrual again creates 12 liabilities linked to the period row

  @SC-07-08-04 @layer:backend @linked @core @role_manager
  Scenario: Skipped units are reported with their reason
    Given the site has no operating budget and unit "A-3" has no house type
    When the manager accrues period "2026-10"
    Then every other unit is charged its house-type tariff
    And the response lists unit "A-3" as skipped with the reason "no tariff"

  @SC-07-08-05 @layer:backend @linked @core @role_manager
  Scenario: A newly set up site is charged without a server restart
    Given residents were just assigned to flats and a tenant was added by editing a flat
    When the manager accrues period "2026-10"
    Then every flat is charged to its own owner or tenant
    And the server holds the same parties a restart would load

  @SC-07-08-06 @layer:backend @linked @edge @role_manager
  Scenario: A flat with no owner and no tenant is never charged
    Given a site without proration has a flat with no owner and no tenant
    When the manager accrues the month
    Then the response lists that flat as without owner and no liability is created for it
    And the other flats are charged

  @SC-07-08-07 @layer:backend @linked @core @role_manager
  Scenario: An accrual that skips every flat does not record the month
    Given a site whose flats have no tariff
    When the manager accrues a month
    Then no billing period is stored
    And after the tariffs are set the same month is accrued
