@EPIC-07 @STORY-07-20
Feature: Year-end pack PDF and final per-unit year statements
  Rules FY-3, FY-4, Y2, Y4, SM-5, EC-12:
  The 8-part year-end pack and per-unit year statements are generated solely
  from the immutable fiscal year snapshot. Unpaid prior-year debts stay
  attached to their original months and appear as the opening balance.

  @SC-07-20-01 @layer:backend @linked
  Scenario: FY-3 and Y2 draft year-end pack contains all eight parts and renders PDF
    Given a fiscal year closing with closed months, reserve balances, and a next-year budget draft
    When the Y2 draft year snapshot is captured
    Then the year-end pack PDF is marked "Denetim için taslak" and includes all 8 required parts

  @SC-07-20-02 @layer:backend @linked
  Scenario: SM-5 and EC-12 self-approvals are listed as self-approved ("kendi onayı") in the year-end pack
    Given a site with a self-approved reopen request and a self-approved ledger adjustment
    When the year-end pack is generated from the year snapshot
    Then Part 5 lists each self-approved action tagged with "kendi onayı" and part 8 prints Turkish review status labels, never raw status codes

  @SC-07-20-03 @layer:backend @linked
  Scenario: FY-4 unpaid prior-year debts stay attached to their original month as opening balance
    Given a unit with an unpaid liability from the prior fiscal year
    When the new year snapshot is captured
    Then the prior-year debt appears in opening_balance and carried_forward_debts without moving the original due

  @SC-07-20-04 @layer:backend @linked
  Scenario: Y4 final year-end pack and unit statements are read only from the immutable snapshot
    Given a finalized Y4 year snapshot
    When live dues, adjustments, and operating budgets are later modified
    Then the year-end pack and final per-unit year statements remain unchanged

  @SC-07-20-05 @layer:backend @linked
  Scenario: Year-end pack and unit statement HTTP endpoints return snapshot PDFs and JSON
    Given a captured fiscal year snapshot for a site
    When an authorized caller requests the year-end pack PDF and unit year statements
    Then the endpoints return HTTP 200 with PDF and JSON payloads

  @SC-07-20-06 @layer:backend @linked
  Scenario: Y5 reopen voids the year snapshot even after reloading state from persistence
    Given a closed fiscal year with a captured draft snapshot
    When a month in that year is reopened (Y5) and state is reloaded from persistence
    Then the year-end pack is labelled "Geçersiz (Y5)" and unit statements report VOIDED

  @SC-07-20-07 @layer:backend @linked
  Scenario: TM-8 A year with a mid-term change splits the pack's figures by manager
    Given the management changed on the first of July of the fiscal year
    When the year is closed
    Then the year-end pack has a ninth part with each manager's dates, income and expense
    And the managers' income and expense add up to the year's totals

  @SC-07-20-08 @layer:backend @linked
  Scenario: TM-8 A re-election or joint managers do not split the pack's figures
    Given a manager is re-elected in January, or two managers serve the whole year together
    When the year is closed
    Then the year-end pack keeps its eight parts

  @SC-07-20-09 @layer:flutter @linked
  Scenario: A manager views a unit annual statement and downloads both year-end PDFs
    Given a fiscal year with a captured snapshot
    When the manager downloads the closing pack and opens a unit annual statement
    Then the app shows the statement status and balances
    And the app delivers the closing pack and the unit statement PDF

  @SC-07-20-12 @layer:flutter @linked @core @role_auditor
  Scenario: Yearly flat statements read plainly and add up
    Given a closed fiscal year
    When the auditor opens the yearly flat statements
    Then the list shows the total closing balance and offers a PDF of all flats
    And a statement shows its period as dd.MM.yyyy

  # Pending: not automated in Gherkin yet; covered by unit or integration tests.
  @SC-07-20-10 @pending @role_manager
  Scenario: Carried debt in the year statement is as of year end
    Given a debt of an earlier year gained a late fee after year end
    When the year statement of the flat is opened
    Then the carried amount leaves that late fee out

  @SC-07-20-11 @layer:backend @linked
  Scenario: Year-end pack states a pending audit and names people
    Given a closed fiscal year whose audit report is not signed
    When the manager renders the year-end pack
    Then part 6 says the report awaits signature and never that there is no independent review

  @SC-07-20-13 @layer:backend @linked
  Scenario: Aggregate unit statements remain restricted to finance staff
    Given a finalized year snapshot with unit balances
    When a resident owner or tenant requests the unit statement or its PDF
    Then access is refused because the snapshot combines occupants' liabilities

  @SC-07-20-14 @layer:backend @layer:flutter @linked
  Scenario: Residents read their own year-end statement
    Given a closed fiscal year where the owner and the tenant of a flat have separate debts
    When each of them opens the yearly statement of the flat or its PDF
    Then they see only their own opening balance, charges, late fees, payments and closing balance

  @SC-07-20-15 @layer:backend @linked
  Scenario: Preset receipt allocations use decimal strings for year statements
    Given a preset with principal and penalty allocations
    When the receipt snapshots are built
    Then both allocation amounts are stored as decimal strings

  @SC-07-20-16 @layer:backend @linked @core
  Scenario: The staff unit year statement shows the advance held at year end
    Given a flat holds advance on the last day of the closed year
    When staff open that flat's year statement
    Then the advance balance is shown

  @SC-07-20-17 @layer:flutter @linked @core
  Scenario: The yearly statement is reachable at the top of the account statement
    Given a resident has a closed year
    When the account statement opens
    Then the yearly statement comes before the debt details

  @SC-07-20-18 @layer:backend @layer:flutter @linked
  Scenario: The resident and staff year statements show the same lines
    Given a flat's debt was lowered by a credit note in the closed year
    When the owner and the staff open that flat's year statement
    Then both show the accrual and late fee as charged
    And both show the reduction on a correction line

  @SC-07-20-19 @layer:flutter @linked
  Scenario: The audit report calls what flats owe a debt
    Given the year-end audit report is open
    When the auditor reads its figures
    Then the receivable is labelled "Daire borçları"

  @SC-07-20-20 @layer:backend @linked @edge
  Scenario: A cancellation decided after year end does not change the closed year
    Given a flat's part paid debt was cancelled after the year ended
    When the year is closed
    Then the staff and resident lines show the payment made within the year
    And both close the year with what was owed on the last day

  @SC-07-20-21 @layer:backend @linked
  Scenario: A payment returned by a cancellation is on the resident's advance line
    Given a part-paid debt cancelled within the fiscal year
    When the year is closed
    Then the resident's year line holds the payment as advance balance

  @SC-07-20-22 @layer:backend @linked
  Scenario: A cancelled debt keeps its earlier credit note and write-off on the year lines
    Given a debt with a credit note and a write-off that was later cancelled
    When the year is closed
    Then the unit row and the resident's line show the original charge taken off once
    And the year reports only the written-off amount as income and expense, and no receivable

  @SC-07-20-23 @layer:backend @linked
  Scenario: Staff and resident statements include the entered fee in opening balance
    Given an opening debt with an entered late fee
    And a further late fee booked during the year
    When the year is closed
    Then the staff and resident lines include the entered fee in opening balance
    And both show only the further fee as a late fee for the year

  @SC-07-20-24 @layer:backend @linked
  Scenario: Year-end pack localizes budget categories and governance events
    Given a year snapshot with a cleaning budget line and an approved cancellation
    When the year-end pack is rendered
    Then the budget category and default line label read "Temizlik"
    And the cancellation is shown as "Düzeltme (İptal)"
    And custom budget descriptions remain unchanged

  @SC-07-20-25 @layer:flutter @linked @core @role_resident
  Scenario: The year statement bridges the closing balance to the live total
    Given a resident has a closed year and charges added after the year end
    When the resident opens the year statement
    Then a line names the post-close dues and late fee
    And it ends with the current total debt

  @SC-07-20-26 @layer:flutter @linked @core @role_auditor
  Scenario: The yearly flat statements download all flats as one PDF
    Given a closed fiscal year with flat statements
    When the auditor opens the yearly flat statements and downloads all
    Then the all-flats statement PDF is requested and saved

  @SC-07-20-27 @layer:flutter @linked @core @role_homeowner
  Scenario: The year statement uses one opening-balance term
    Given a resident year statement with a carried opening balance
    When the resident opens their year statement
    Then the opening figure is titled Açılış bakiyesi rather than Devreden bakiye
