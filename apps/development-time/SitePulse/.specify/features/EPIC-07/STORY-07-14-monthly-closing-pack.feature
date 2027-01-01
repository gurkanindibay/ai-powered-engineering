@EPIC-07 @STORY-07-14
Feature: Monthly closing pack
  Every close yields a PDF pack, revised with a version difference after a re-close.

  @SC-07-14-01 @layer:backend @linked @core @role_manager
  Scenario: T2 CL-8 Closing a month yields a closing pack that prints each accepted warning with its reason
    Given period "2026-10" has an open dispute on one of its debts
    When the manager closes the month and accepts the C9 warning with a reason
    Then a closing pack for version 1 is available with no further step
    And the pack shows the month totals, the per-unit figures and the accepted reason

  @SC-07-14-02 @layer:backend @linked @core @role_manager
  Scenario: T2 An automatic close yields a closing pack with no manual step
    Given the site closes months automatically
    When the automatic close closes period "2026-10"
    Then a closing pack is available and names the automatic close as the closer

  @SC-07-14-03 @layer:backend @linked @core @role_manager
  Scenario: T6 Re-closing a month yields a revised pack with the difference from the previous version
    Given period "2026-10" was closed, reopened for an approved reason and given another debt
    When the manager closes the month again
    Then the pack is marked "Revize v2" and prints the reopen reason
    And it lists the changed totals, unit figures and journal entries from v1 to v2
    And the version 1 pack is still available unchanged

  @SC-07-14-04 @layer:backend @linked @edge @role_manager
  Scenario: T2 A closing pack exists only for a closing record of the caller's site
    Given period "2026-10" is open
    Then no closing pack is available before the first close
    And after the close neither an unknown version nor another site can read a pack

  @SC-07-14-05 @layer:backend @linked @edge @role_manager
  Scenario: CL-8 Accepted warning reasons are stored with the closing record
    Given a month closed with an accepted warning against PostgreSQL
    When the closing records are reloaded from the database
    Then the accepted warning and its reason are still on the record

  @SC-07-14-06 @layer:flutter @linked @core @role_manager
  Scenario: T6 The closed month page offers the closing pack of every closing record
    Given period "2026-01" has closing records v1 and v2
    When the manager opens the closed month
    Then each version has its own closing pack download

  @SC-07-14-07 @layer:backend @linked @edge @role_manager
  Scenario: CL-8 A closing record without a stored reason does not claim the close had no warnings
    Given a closing record that holds no accepted warning reason
    When the manager downloads its closing pack
    Then the pack says the record holds no written reason

  @SC-07-14-08 @layer:flutter @linked @core @role_auditor
  Scenario: An auditor downloads a closing pack from a closed month
    Given an auditor has a closed month in their site
    When the auditor opens the month and downloads a closing pack
    Then the pack for the selected closing version is requested

  @SC-07-14-09 @layer:backend @linked @edge @role_auditor
  Scenario: An auditor cannot download another site's closing pack
    Given an auditor and a closed month in a different site
    When the auditor requests that month's closing pack
    Then the request is refused without returning a PDF

  @SC-07-14-10 @layer:backend @linked @core @role_manager
  Scenario: T6 Closing a reopened month again requires a what-changed note
    Given a closed month that was reopened
    When the manager closes it again without a note, or with a note under ten characters
    Then the close is refused and the month stays reopened

  @SC-07-14-11 @layer:backend @linked @core @role_manager
  Scenario: T6 The what-changed note is stored on the new closing record and listed in the month history
    Given a reopened month
    When the manager closes it again with a what-changed note
    Then the new closing record holds the trimmed note
    And the month history shows the note on that version and none on the first close

  @SC-07-14-12 @layer:backend @linked @edge @role_manager
  Scenario: T6 A first close needs no what-changed note
    Given an open month that was never closed
    When the manager closes it
    Then the closing record carries no note

  @SC-07-14-13 @layer:flutter @linked @core @role_manager
  Scenario: T6 The close wizard asks for the note only for a reopened month and sends it
    Given a reopened month and an open month
    When the manager walks through the close wizard of each
    Then only the reopened month asks for a note of at least ten characters
    And the entered note is sent with the close request

  @SC-07-14-14 @layer:flutter @linked @core @role_auditor
  Scenario: T6 The month history shows the what-changed note of a re-close
    Given a month closed twice with a note on the second close
    When an auditor opens the month
    Then the history lists the note under the second version

  @SC-07-14-90 @layer:backend @linked @core @role_auditor
  Scenario: The closing pack reads as Turkish without codes or database ids
    Given a closed month with accruals
    When the closing pack is rendered
    Then journal rows say "Tahakkuk" and "Tahsilat" without database ids
    And the month reads as "Eylül 2026" and a negative balance as "-₺1.500,00"

  @SC-07-14-91 @layer:flutter @linked @edge @role_accountant
  Scenario: Money rows stay readable on a phone
    Given a flat row at 375 px width
    When it is shown
    Then the open amount is aligned right and each other figure has its own line

  @SC-07-14-92 @layer:backend @linked @core @role_auditor
  Scenario: The closing pack reads as evidence and can be reconciled
    Given a closed month with a late fee, an uncharged flat and a resolved finding
    When the closing pack is rendered
    Then the late fee is shown apart from the dues with a note on the trial balance
    And the uncharged flat reads "Tahakkuk yok"
    And the finding shows its reporter, date and state without any e-mail address
    And the trial balance rows carry account names and a reconciliation to the open amount

  @SC-07-14-15 @layer:backend @linked
  Scenario: A month pack retains a debt cancelled after month end
    Given a December debt with a payment and a January cancellation decision
    When December is closed
    Then its pack includes the charge and payment without the January correction

  # Pending: A widget test for this navigation placement has not been implemented.
  @SC-07-14-16 @pending @core @role_accountant
  Scenario: Closed month provides a direct link to its history
    Given a closed month has a closing record
    When the accountant opens the month details
    Then a closing history action appears near the top
    And activating it scrolls to the closing history

  # Pending: the unit regression is covered; end-to-end pack evidence is not automated.
  @SC-07-14-17 @pending @edge @role_auditor
  Scenario: Reconciliation explains only a nonzero difference
    Given a closing pack with an account 120 balance and the flat open total
    When the pack is rendered
    Then a nonzero difference shows its arithmetic and explanation
    And a zero difference is shown without an explanation of discrepancies

  @SC-07-14-93 @layer:backend @linked @core @role_accountant
  Scenario: The closing pack breaks down the reconciliation difference
    Given the receivable balance differs from the open amount of the flats
    When the accountant renders the closing pack
    Then the reconciliation section splits the 120 balance into opening and monthly movements
    And the difference stays traceable to its sources

  @SC-07-14-18 @layer:flutter @linked @core @role_accountant
  Scenario: The closing period shows its frozen and live figures in labelled cards
    Given a closed month with figures after closing
    When the accountant reads the closing page on a phone
    Then both figure blocks are cards with right-aligned amounts
