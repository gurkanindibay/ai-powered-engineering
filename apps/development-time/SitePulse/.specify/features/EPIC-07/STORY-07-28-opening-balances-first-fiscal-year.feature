@EPIC-07 @STORY-07-28
Feature: Opening balances and first fiscal year of a site that joins mid-year
  Rules OB-1 to OB-16 in .specify/specs/010-opening-balances-first-fiscal-year/spec.md.
  The backend and the screens are built, including corrections and the year-end block.

  @SC-07-28-01 @layer:backend @linked
  Scenario: OB-2 and OB-3 the first fiscal year starts on the opening date
    Given a new site with fiscal start month 1 and no billed month
    When the manager confirms opening balances with opening date 2026-05-01
    Then fiscal year 2026 runs from 2026-05-01 to 2026-12-31
    And billing April 2026 is refused

  @SC-07-28-02 @layer:backend @linked
  Scenario: OB-5 and OB-10 opening balances are not income or expense
    Given a draft with cash 1500.00, bank 42000.00 and one flat debt of 900.00
    When the manager confirms it
    Then cash, bank and receivables hold those amounts against the opening account
    And the income and expense of fiscal year 2026 are 0.00

  @SC-07-28-03 @layer:backend @linked
  Scenario: OB-7 and OB-9 an opening debt is payable and new late fee starts on the opening date
    Given an opening debt of 900.00 due 2026-02-10 with an earlier late fee of 90.00
    When the debt is read on the opening date
    Then it owes 900.00 principal and 90.00 late fee
    And later late fee is calculated on 900.00 from the opening date only

  @SC-07-28-04 @layer:backend @linked
  Scenario: OB-8 an opening credit is used like any advance
    Given a flat with an opening credit of 600.00
    When the flat is billed 500.00
    Then the advance pays the bill and 100.00 credit remains

  @SC-07-28-05 @layer:backend @linked
  Scenario: OB-10 a draft changes nothing
    Given a saved draft with a flat debt
    Then the flat shows no debt and the ledger has no opening line

  @SC-07-28-06 @layer:backend @linked
  Scenario: OB-11 opening balances are refused once a month is billed
    Given a site that has billed a month
    When the manager confirms opening balances
    Then the request is refused and nothing is posted

  @SC-07-28-07 @layer:backend @linked
  Scenario: OB-12 a correction reverses and replaces with a reason
    Given confirmed opening balances and the first month already closed
    When the manager corrects a flat debt from 900.00 to 700.00 with a reason
    Then a reversal and a new line are posted today
    And the closed month snapshot is unchanged

  @SC-07-28-08 @layer:backend @linked
  Scenario: OB-14 and OB-15 the year-end pack shows opening balances separately
    Given confirmed opening balances in a year ready to close
    When the year snapshot is captured
    Then the pack has an opening balances block
    And each flat shows opening debt in its opening balance and not in accrued

  @SC-07-28-09 @layer:backend @linked
  Scenario: OB-16 the yearly account report follows the fiscal year
    Given a first fiscal year from 2026-05-01
    When the account report of that year is read
    Then it starts on 2026-05-01
    And opening cash plus money in minus money out equals closing cash

  @SC-07-28-10 @layer:backend @linked
  Scenario: OB-10 only a finance manager can confirm
    Given a saved draft
    When the accountant tries to confirm it
    Then the request is forbidden

  @SC-07-28-11 @layer:flutter @linked
  Scenario: OB-1 and OB-10 the manager enters, reviews and confirms on a phone
    Given a manager on the opening balances screen of a site with no billed month
    When they enter the date, money and a flat debt and confirm the review
    Then the draft is saved, confirmed once and shown read-only

  @SC-07-28-12 @layer:flutter @linked
  Scenario: OB-6 a CSV of debts and credits is previewed before it is taken
    Given a CSV with a wrong row
    When the manager previews it
    Then the row error is shown and nothing can be taken until it is fixed

  @SC-07-28-13 @layer:flutter @linked
  Scenario: OB-13 the manual journal form offers no opening kind
    When the manager opens a new journal entry
    Then the kind choices do not include the opening kind

  @SC-07-28-14 @layer:flutter @linked
  Scenario: OB-7 a carried-over debt is labelled on the statement
    Given a confirmed opening debt
    When the flat statement is shown
    Then the open item is labelled "Devir borcu"

  @SC-07-28-15 @layer:flutter @linked
  Scenario: OB-10 the auditor and accountant only read the opening balances
    Given saved or confirmed opening balances
    When a reader without finance management opens them
    Then totals and flat lines are shown with no entry actions

  @SC-07-28-16 @layer:flutter @linked
  Scenario: the setup list offers opening balances until they are confirmed
    Given a site that has billed no month
    Then the opening balances step is offered while unconfirmed only

  @SC-07-28-17 @layer:flutter @linked
  Scenario: an opening date moved before a debt is flagged before saving
    Given a draft with a flat debt
    When the manager moves the opening date to the debt's month
    Then the flat is named in a hint and the flat step does not save

  @SC-07-28-18 @layer:flutter @linked
  Scenario: OB-12 the manager corrects a confirmed figure with a reason
    Given confirmed opening balances with a flat debt
    When the manager corrects the debt and gives a reason
    Then the correction is sent once and listed in the history

  @SC-07-28-19 @layer:flutter @linked
  Scenario: OB-12 a refused correction tells the manager why
    Given confirmed opening balances with a flat debt
    When the server refuses a correction
    Then the reason is shown in Turkish

  @SC-07-28-20 @layer:backend @linked @core
  Scenario: An opening debt for a flat without an owner names the flat
    Given a flat has no owner on record
    When the opening balances with its debt are confirmed
    Then the refusal names that flat and what is missing

  @SC-07-28-21 @layer:flutter @linked @core
  Scenario: The setup checklist stays until the first accrual
    Given opening debts are confirmed and no month was billed
    When the manager opens the home screen
    Then the checklist still offers the first accrual

  @SC-07-28-22 @layer:flutter @linked @core
  Scenario: A never billed site does not read as having no debt
    Given no month was ever billed
    When the manager opens the dues screen
    Then it says nothing has been billed yet

  @SC-07-28-30 @layer:backend @layer:flutter @linked @core
  Scenario: Opening debts show before the first accrual
    Given opening balances with a flat debt are confirmed
    And no month was accrued
    When the manager returns to the home screen
    Then the overview is reloaded and the flat shows the opening debt
