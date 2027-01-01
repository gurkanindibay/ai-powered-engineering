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
    And the flat appears under "Geciken" and is excluded from "Borcu Kalmayan"

  @SC-02-02-08 @layer:flutter @linked @core @role_manager
  Scenario: Each status filter chip counts exactly the rows it lists
    Given a month with paid, overdue, older-debt and unbilled flats
    When the Site Manager switches between the "Tümü", "Borcu Kalmayan" and "Geciken" chips
    Then the "Tümü" count stays the number of flats in the month
    And each chip's count equals the number of rows listed under it
    And "Borcu Kalmayan" lists every row marked "BORÇ YOK", a vacant flat included

  @SC-02-02-09 @layer:flutter @linked @core @role_manager
  Scenario: The two collection rates of a month name their basis
    Given a month whose period carries a recorded late fee
    When the Site Manager opens the dues screen
    Then the collection card labels its rate and total as principal without the late fee
    And the period figures label their rate as including the recorded late fee

  @SC-02-02-10 @layer:flutter @linked @core @role_manager
  Scenario: The dues card says its unit counts are for the selected period only
    Given a flat that paid the selected month but still owes older debt
    When the Site Manager opens the dues screen
    Then the card counts it under "Bu Dönemi Ödeyen"
    And the "Borcu Kalmayan" filter chip does not count it

  @SC-02-02-11 @layer:flutter @linked @edge @role_manager
  Scenario: A filter with no matching flat keeps bulk accrual available
    Given a month in which no flat has paid
    When the Site Manager selects the "Borcu Kalmayan" filter
    Then the bulk dues accrual button still opens the accrual dialog

  @SC-02-02-12 @layer:flutter @linked @core @role_manager
  Scenario: On a phone the selected tab's list sits above the month summaries
    Given a phone-sized dues screen with unmatched bank transfers
    When the Site Manager views the dues list and then the unmatched tab
    Then the overdue filter appears above the collection performance summary
    And the unmatched transfers appear directly under the tabs, above the summaries

  @SC-02-02-13 @layer:flutter @linked @core @role_manager
  Scenario: A flat with older debt shows its total owed
    Given a flat that owes this period and earlier periods
    When the Site Manager views the dues list
    Then the amount column shows the sum of both
    And the older part is labelled as included

  # Pending: no widget or GUI test drives this screen path yet.
  @SC-02-02-14 @layer:flutter @pending @role_manager
  Scenario: A reminder sent today is marked on the row and in the bulk preview
    Given a flat that was reminded today
    When the Site Manager views the dues list or the bulk reminder preview
    Then that flat is marked "Bugün hatırlatıldı"

  @SC-02-02-15 @layer:flutter @linked @core @role_manager
  Scenario: On desktop the month summaries appear only on the flats tab
    Given a desktop-sized dues screen
    When the Site Manager switches from the flats tab to the aging tab and back
    Then the collection performance summary is shown on the flats tab and hidden on the aging tab

  @SC-02-02-16 @layer:flutter @linked @core @role_manager
  Scenario: A flat that owes a charge outside the selected month is not shown as debt-free
    Given flats that paid the selected month but have an open capital charge, one of them past due
    When the Site Manager views the dues list
    Then neither flat shows "BORÇ YOK" and both offer "Tahsilat Gir"
    And the not-yet-due one is shown as open and the past-due one counts under "Geciken"
    And the all-periods open receivable includes both charges

  @SC-02-02-91 @layer:flutter @linked @edge @role_manager
  Scenario: Collection percentages are rounded one way
    Given 3.770,26 collected of 6.308,78
    When the dues overview is shown
    Then the month and the total both read %59,8

  @SC-02-02-92 @layer:flutter @linked
  Scenario: The all-periods card says which debt it leaves out
    Given the site has opening debt and billed periods
    When the manager reads the all-periods figures
    Then the card says opening and non-period debts are not included

  # Pending: A widget test for this navigation placement has not been implemented.
  @SC-02-02-17 @pending @core @role_manager
  Scenario: The dues list precedes expanded summaries
    Given a manager has a populated dues period on a wide screen
    When the manager opens the dues status segment
    Then the unit list appears before the expanded period summaries

  @SC-02-02-18 @layer:flutter @linked @core @role_manager
  Scenario: Dues filter chips stay in one scrollable row on a phone
    Given the manager opens the dues flats at 375 px
    When the filter chips are shown
    Then they stay on one row that scrolls sideways
