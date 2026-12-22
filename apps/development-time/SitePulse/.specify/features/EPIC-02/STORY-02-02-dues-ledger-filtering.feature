@EPIC-02 @STORY-02-02
Feature: Flat-by-flat dues ledger and filtering
  The ledger lists every flat and can be filtered by overdue status.

  @SC-02-02-01 @GUI-02-02 @layer:gui @linked @core @role_manager
  Scenario: Overdue filter lists every overdue flat
    Given flats with overdue dues and a flat that paid
    And the Site Manager is on the dues center
    When the "Geciken" filter is selected
    Then only the overdue flats are listed and the filter count equals their number

  # Verified in the browser by test_overdue_badge_shows_the_exact_days_overdue.
  @SC-02-02-02 @GUI-02-02 @layer:gui @linked @core @role_manager
  Scenario: Overdue flats show the exact days overdue in a red badge
    Given the flat A Blok D:14 is 14 days overdue and B Blok D:3 is 8 days overdue
    When the "Geciken" filter is selected
    Then each overdue flat shows its exact days overdue with a red badge

  @SC-02-02-03 @layer:flutter @linked @core @role_manager
  Scenario: Unpaid flat that is not yet overdue shows 'Ödeme Bekliyor' in an amber badge
    Given an unpaid flat with 0 days overdue
    And the Site Manager is on the dues center
    Then the flat shows "Ödeme Bekliyor" in a warning badge instead of a red overdue badge


  @SC-02-02-04 @layer:flutter @linked @core @role_manager
  Scenario: Dues rows prioritize unpaid flats and identify the selected month
    Given paid, unpaid, and overdue flats in a selected billing month
    When the manager views the dues ledger
    Then overdue flats appear before other unpaid flats and paid flats
    And the ledger identifies the selected billing month

  @SC-02-02-05 @layer:flutter @linked @core @role_manager
  Scenario: A row shows the unit's debt from earlier periods
    Given a flat that owes for the selected month and for an earlier one
    When the manager views the dues ledger
    Then the row shows the older amount separately
    And choosing it opens the unit's statement

  @SC-02-02-06 @layer:flutter @linked @core @role_manager
  Scenario: A flat without a registered resident shows an empty state
    Given a flat nobody is registered in
    When the manager views the dues ledger
    Then the row shows "Kayıtlı sakin yok" instead of a generated name

  @SC-02-02-07 @layer:flutter @linked @core @role_manager
  Scenario: Older-period debt is surfaced in the summary banner and overdue filter
    Given a flat that paid the selected month but still owes debt from an earlier period
    When the Site Manager views the home or dues summary and switches between the overdue and paid filters
    Then the open receivable banner shows the all-periods total and debtor count
    And the flat appears under "Geciken" and is excluded from "Ödeyen"
