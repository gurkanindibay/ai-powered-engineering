@EPIC-09 @STORY-09-01
Feature: Unified payment inflow stream and multi-channel ledger
  The site manager sees the payments of every channel in one stream and filters it
  by period, unit, debtor type, channel and settlement status.

  @SC-09-01-01 @GUI-09-01 @layer:gui @smoke @role_manager @linked
  Scenario: Filter payment stream by tenant payments for current month
    Given the site manager opens the "Ödeme Takibi" payment tracking module
    When filtering by period "Ekim 2026" and debtor type "TENANT"
    Then the system lists all verified tenant payments
    And the total collected amount, collection rate and channel distribution breakdown are displayed
    And clicking any payment opens the detailed allocation breakdown dialog

  @SC-09-01-02 @GUI-09-06 @layer:gui @edge @role_manager @linked
  Scenario: Debt aging buckets total the overdue sum
    Given the unit has overdue dues in several delay ranges
    When the site manager opens the debt aging report
    Then the aging buckets add up to the total overdue sum

  @SC-09-01-03 @GUI-09-08 @layer:flutter @edge @role_manager @linked
  Scenario: Opening payment tracking requests the payment stream once
    Given the site manager is in the dues management view
    When the site manager opens the payment tracking module
    Then exactly one payment stream request is sent
    And the stream shows the data of that request, not a superseded response

  # Verified by the Flutter test for out-of-order overview and pending-registration responses.
  @SC-09-01-04 @layer:api @edge @role_manager @linked
  Scenario: A superseded site overview response cannot replace the latest period
    Given the site manager has overview requests for October 2026 and November 2026 in flight
    When the November 2026 overview response arrives before October 2026
    And an older overview waits for pending registrations while a newer overview completes
    Then November 2026 remains selected in the dashboard overview
    And the older October response does not replace its paid status or totals

  # Verified by the Flutter network test that keeps a selected period during payment refresh.
  @SC-09-01-05 @layer:api @edge @role_manager @linked
  Scenario: A payment refresh preserves a period selection that is still loading
    Given the manager has selected November 2026 while its overview request is pending
    When a confirmed payment refreshes the overview
    Then the payment refresh requests November 2026
    And the older pending response cannot replace the paid November overview

  # Verified by the Flutter network test that supersedes a request during bank-account loading.
  @SC-09-01-06 @layer:api @edge @role_manager @linked
  Scenario: A superseded overview stops starting ancillary requests
    Given an October overview has started loading ancillary site data
    When a newer overview for another site completes
    Then the older request does not start reconciliation or other ancillary requests

  # Verified by the Flutter network test that releases an older bank-account response after a newer site loads.
  @SC-09-01-07 @layer:api @edge @role_manager @linked
  Scenario: A late ancillary response cannot replace newer site data
    Given a site overview has started loading its bank account
    When a newer overview for another site finishes loading
    And the older bank-account response arrives
    Then the newer site's bank account remains displayed

  # Verified by the Flutter network test that delays the old site's resident directory response.
  @SC-09-01-08 @layer:api @edge @role_manager @linked
  Scenario: A late resident-directory response cannot replace the current site directory
    Given a site overview has started loading its resident directory
    When a newer overview for another site begins loading its directory
    Then the directory shows its loading state without old-site residents
    And the newer site's residents remain displayed after the older response arrives

  @SC-09-01-09 @layer:ui @role_manager @linked
  Scenario: Refreshing a populated directory keeps its rows and filter state visible
    Given the owner directory has loaded and a search filter is active
    When the same site's directory refresh is in progress
    Then the filtered rows remain visible
    And the directory shows a refresh indicator

  @SC-09-01-10 @layer:flutter @role_manager @linked
  Scenario: An empty directory provides a retry after a superseded first load
    Given a first owner-directory request was superseded before returning rows
    When the directory is idle and empty
    Then the empty state offers an action to retry loading the directory

  @SC-09-01-11 @layer:flutter @role_manager @linked
  Scenario: Switching managed sites clears the previous directory error
    Given the current site's owner-directory request failed
    When the manager switches to another site without ancillary refreshes
    Then the previous site's directory error is cleared

  @SC-09-01-12 @layer:backend @linked @edge @role_auditor
  Scenario: The auditor and accountant trace payments without changing them
    Then they can read the payment stream and a receipt of their site
    And a resident is refused and the auditor cannot record a payment

  @SC-09-01-13 @layer:flutter @linked @core @role_auditor
  Scenario: The auditor traces a payment from bank line to receipt
    Then each payment shows its channel, bank reference, payer, settled months and receipt
