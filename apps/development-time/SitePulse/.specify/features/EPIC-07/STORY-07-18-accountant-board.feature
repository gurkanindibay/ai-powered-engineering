@EPIC-07 @STORY-07-18
Feature: Accountant board across sites
  An accountant sees every assigned site in one place and finds the work that is due.

  @SC-07-18-01 @layer:backend @linked @core @role_manager
  Scenario: UX-7 The board has one row per assigned site only
    Given an accountant is assigned to two sites
    Then the board lists those two sites and no other
    And a manager is refused the board

  @SC-07-18-02 @layer:backend @linked @core @role_manager
  Scenario: UX-7 The oldest open month shows its checklist and deadlines
    Given a month past its close day is open
    Then the row shows its checklist status, days overdue and automatic close date
    And a running month is shown as in progress

  @SC-07-18-03 @layer:backend @linked @edge @role_manager
  Scenario: UX-7 A site waits for the auditor only when it has one
    Given a closed month is unreviewed or a closed year is unsigned
    Then the site waits for the auditor only when an auditor is assigned

  @SC-07-18-04 @layer:backend @linked @edge @role_manager
  Scenario: UX-7 A year that ended without closing is due
    Given a fiscal year has ended and is not closed
    Then the row names that year as year-end due

  @SC-07-18-05 @layer:backend @linked @edge @role_manager
  Scenario: UX-7 RL-1 The board route answers only the accountant
    Then the accountant gets the board and the manager gets a refusal

  @SC-07-18-06 @layer:flutter @linked @core @role_manager
  Scenario: UX-7 The board filters sites and opens one
    Given the board lists sites with different states
    When the accountant picks a filter and opens a site
    Then only matching sites show and the session moves to the opened site

  @SC-07-18-07 @layer:gui @linked @core @role_manager
  Scenario: UX-7 An accountant works from the board
    Given an accountant is assigned to two sites
    When the accountant signs in and opens a site
    Then the site's year page opens for that site

  @SC-07-18-08 @layer:flutter @linked @core @role_accountant
  Scenario: The accountant home does not show unrelated navigation
    Given a resident has switched to an accountant profile
    When the dashboard opens with an earlier tab selected
    Then the accountant board is shown
    And resident management and platform administration are not shown

  @SC-07-18-09 @layer:backend @linked @core @role_accountant
  Scenario: UX-7 The board shows the money of assigned sites only
    Given an assigned site has paid and unpaid dues
    And another site the accountant is not assigned to has debt
    Then the row shows the open debt and flats in debt of the assigned site
    And the month figures match the close wizard
    And nothing of the other site is listed

  @SC-07-18-10 @layer:backend @linked @core @role_accountant
  Scenario: UX-7 The board lists sites by urgency
    Given two sites are equally overdue
    Then the site with the larger open debt comes first

  @SC-07-18-11 @layer:flutter @linked @core @role_accountant
  Scenario: UX-7 The board shows the figures that matter at a glance
    Given the accountant's sites have open debt, an overdue month and a blocked month
    Then a summary shows the total open debt, months waiting to close and blocked sites
    And each site shows its open debt, flats in debt, collection of the month and what is overdue
    And a wide screen with many sites compares them in one table

  @SC-07-18-12 @layer:flutter @linked @core @role_accountant
  Scenario: UX-7 The accountant closes a month from the board
    Given a site has a month that can be closed
    When the accountant picks "Ayı kapat" on the board
    Then the month close wizard opens for that month

  @SC-07-18-13 @layer:backend @linked @edge @role_accountant
  Scenario: UX-7 The board marks sites with an open auditor finding
    Given the auditor raised a finding on a closed month
    Then the site row names that month and the board can filter on it

  # Pending: not automated yet; specified from PR review notes.
  @SC-07-18-14 @pending @role_accountant
  Scenario: The accountant sees the details of the selected month
    Given an accountant opened an assigned site with several months
    When the accountant selects a month
    Then that month's details and closing checks are shown
    And a failed check load offers a retry

  @SC-07-18-15 @layer:flutter @linked @edge @role_accountant
  Scenario: A missed automatic close names the unmet checks
    Given an open month is past its automatic closing date with a blocked close check
    When the accountant opens the board
    Then the site says automatic closing did not happen and names the unmet check
    And no past date is announced as a coming automatic close

  @SC-07-18-16 @layer:backend @linked @core @role_accountant
  Scenario: The board row names every month that waits to be closed
    Given an assigned site has ended months that are still open
    When the accountant loads the board
    Then the row lists those months, oldest first

  @SC-07-18-17 @layer:flutter @linked @core @role_accountant
  Scenario: Opening a site lands on the month to close next
    Given a site has several open months and more than one is waiting
    When the accountant reads the board and opens the site
    Then the card names every waiting month
    And the oldest open month is selected

  @SC-07-18-18 @layer:flutter @linked @edge @role_accountant
  Scenario: Close checks state their result and the narrow header keeps the site name
    Given an open month with a passing and a blocking check on a 375 px screen
    When the accountant opens the site
    Then each check says Tamam or Engel and blocking checks come first
    And the year and finance actions are below the app bar

  @SC-07-18-19 @layer:flutter @linked @core @role_accountant
  Scenario: A closed month shows the corrections that wait for a decision
    Given a correction of a closed month is pending
    When the accountant opens that month
    Then the month names the flat, the kind and the pending amount

  @SC-07-18-20 @layer:backend @linked @edge @role_accountant
  Scenario: Heating shares list flats in number order
    Given flats numbered past nine
    When the heating shares are listed
    Then the flats are ordered by number

  @SC-07-18-21 @layer:flutter @linked @core @role_accountant
  Scenario: The accountant reads the heating split
    Given the accountant opens the finance desk
    When the accountant opens a draft heating period
    Then dates are shown the Turkish way
    And no action that changes the period is offered

  @SC-07-18-22 @layer:backend @linked @core
  Scenario: The board advance matches the manager's figure
    Given a site holds advance for a departed resident
    When the accountant reads the board
    Then the advance balance includes the held amount

  @SC-07-18-23 @layer:backend @linked @core
  Scenario: The open total includes the late fee up to today
    Given an unpaid charge past its due date
    When the accountant reads the board
    Then the open total includes the late fee evaluated up to today

  @SC-07-18-24 @layer:flutter @linked @core
  Scenario: Collection rates use a Turkish decimal comma
    Given 300.00 of 1700.00 is collected
    When the rate is shown
    Then it reads "%17,6"

  # Pending: A widget test for this navigation placement has not been implemented.
  @SC-07-18-25 @pending @core @role_accountant
  Scenario: Accountant site page exposes approval queues before period details
    Given the accountant has opened an assigned site with a pending exit refund
    When the accountant views the site page
    Then the exit advance and payment reassignment approval links appear before the period details
    And the exit advance link opens its approval queue

  @SC-07-18-26 @layer:backend @linked @core @role_accountant
  Scenario: The board counts only exit requests the accountant may decide
    Given pending and decided exit advance requests at an assigned site
    When the waiting requests are counted
    Then only pending requests the accountant may approve are counted

  @SC-07-18-27 @layer:flutter @linked @core @role_accountant
  Scenario: Waiting exit requests open from the accountant home
    Given an assigned site has pending exit advance requests
    When the accountant selects the waiting row on the home screen
    Then that site's approval queue opens

  @SC-07-18-28 @layer:flutter @linked @core @role_accountant
  Scenario: Pending corrections and payment reassignments are counted on the accountant home
    Given an assigned site has pending accrual corrections and payment reassignment requests
    When the accountant opens the home screen
    Then the waiting list counts them per site
    And the waiting list is hidden when no site has a pending request

  @SC-07-18-29 @layer:flutter @linked @role_accountant
  Scenario: Empty board filters are unavailable
    Given the accountant board has no sites matching a filter
    When the accountant views the board filters
    Then that filter is disabled while the current filter remains selectable

  @SC-07-18-30 @layer:flutter @linked @core @role_accountant
  Scenario: The accountant board shows open debt broken down by month
    Given assigned sites have open debt in several months
    When the accountant opens the board summary
    Then the open amount per month is listed under the total

  @SC-07-18-31 @layer:flutter @linked @core @role_accountant
  Scenario: The board labels its finding filter in plain Turkish
    Given the accountant opens the site board filters
    When the finding filter is shown
    Then it reads Denetim bulgusu rather than Bulgu

  @SC-07-18-32 @layer:flutter @linked @core @role_accountant
  Scenario: The board filter chips are exposed as a radio group
    Given the accountant opens the board filters
    When assistive technology reads the chips
    Then they are marked as a mutually exclusive checked group
