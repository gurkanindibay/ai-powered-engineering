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
