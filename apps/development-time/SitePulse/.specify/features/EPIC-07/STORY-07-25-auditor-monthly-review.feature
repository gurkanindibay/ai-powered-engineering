@EPIC-07 @STORY-07-25
Feature: Auditor monthly review
  Closed months await independent review, and a review does not change the month state.

  @SC-07-25-01 @layer:flutter @linked @core @role_auditor
  Scenario: UX-6 Every closed month awaiting review appears in the inbox
    Given a site has closed months awaiting review and an open month
    When the auditor opens the inbox
    Then every closed month awaiting review is listed
    And the open month is not listed

  @SC-07-25-02 @layer:flutter @linked @core @role_auditor
  Scenario: FB-5 A clean month is reviewed in one tap
    Given a clean closed month is in the auditor inbox
    When the auditor marks the month reviewed from the inbox
    Then the month is reviewed and no longer awaits review

  @SC-07-25-03 @layer:backend @linked @core @role_auditor
  Scenario: T3 An auditor raises a finding with a comment
    Given a closed month awaiting review
    When its auditor raises a finding with a comment
    Then the finding and review are recorded
    And the closer and manager are notified
    And the finding appears in the closing pack and year-end pack

  @SC-07-25-04 @layer:backend @linked @edge @role_auditor
  Scenario: LC-2 Resolving a finding leaves the month closed
    Given a closed month with a finding raised
    When the auditor resolves the finding
    Then the review status is finding resolved
    And the month remains closed

  @SC-07-25-05 @layer:backend @linked @edge @role_auditor
  Scenario: T3 Review is refused for a month that is not closed
    Given a month that is not closed
    When the auditor attempts to review it
    Then the review is refused and the month is unchanged

  @SC-07-25-06 @layer:backend @linked @edge @role_auditor
  Scenario: RO-6 A reopened and reclosed month needs a new review
    Given a reviewed closed month
    When the month is reopened and closed again
    Then the earlier review no longer applies
    And the month awaits review in the inbox

  @SC-07-25-07 @layer:backend @linked @core @role_manager
  Scenario: RL-6 The review interval defaults to quarterly
    Given a site has no configured review interval
    When its year close checks the auditor reviews
    Then the quarterly review interval is used

  @SC-07-25-08 @layer:backend @linked @edge @role_manager
  Scenario: RL-6 Year close uses the site's configured review interval
    Given a site has configured monthly auditor review
    When a month in the fiscal year has no review
    Then the year close warns that a review is missing
    And the missing review appears in the year-end pack

  @SC-07-25-09 @layer:backend @linked @edge @role_auditor
  Scenario: RL-5 A three-person audit board reviews a month by majority
    Given a closed month on a site with a three-person audit board
    When one member marks it reviewed
    Then the month still awaits review and the board round holds one vote
    When a second member marks it reviewed
    Then the month is reviewed and the round is over
    And the first written note is recorded as the review comment

  @SC-07-25-10 @layer:backend @linked @edge @role_auditor
  Scenario: RL-5 A unanimity site needs every audit board member to review the month
    Given a closed month on a site whose audit board requires unanimity
    When two of three members mark it reviewed
    Then the month still awaits review
    When the third member marks it reviewed
    Then the month is reviewed

  @SC-07-25-11 @layer:backend @linked @edge @role_auditor
  Scenario: RL-5 A monthly finding needs its own board majority and keeps its dissent note
    Given a three-person audit board has one review vote for a closed month
    When one member raises a finding and a second member raises a finding
    Then the month shows the finding raised
    And the note that started the finding is recorded

  @SC-07-25-12 @layer:backend @linked @edge @role_auditor
  Scenario: RL-5 Concurrent votes on one round are serialized and both count
    Given a closed month on a site with a three-person audit board
    When two members vote from two application instances at the same time
    Then exactly one call sees the majority and the month is reviewed
    And both votes are stored and the applied round is over after a reload

  @SC-07-25-13 @layer:flutter @linked @core @role_auditor
  Scenario: UX-6 The auditor reviews a month from its detail screen
    Given a closed month awaiting review is open in detail
    When the auditor marks it reviewed there
    Then the month shows as reviewed

  # Pending: not automated yet; specified from PR review notes.
  @SC-07-25-14 @pending @role_auditor
  Scenario: Auditor sub-view deep links open the same view after sign-in
    Given a signed-out auditor follows a link to the ledger sub-view
    When the auditor signs in
    Then the ledger sub-view opens and its address is kept

  @SC-07-25-15 @layer:backend @linked @edge @role_auditor
  Scenario: A finding names the signed-in auditor, never a person with the same number
    Given a resident of another site has the person number equal to the auditor's account number
    When the auditor reports a finding on a closed month
    Then the finding names the auditor

  @SC-07-25-16 @layer:flutter @linked @core @role_auditor
  Scenario: Audit records read in words and filter by picking
    Given an auditor opens the audit records
    When sign-ins and record changes are listed
    Then every action has a Turkish label and no internal path or id is shown
    And the user and record type filters are chosen from a list

  @SC-07-25-17 @layer:backend @linked @core @role_auditor
  Scenario: The auditor reads the receipt behind a journal entry
    Given an auditor of the site
    When the auditor asks for a receipt or its PDF
    Then the receipt and PDF are available for that site
    And receipts belonging to another site remain unavailable

  @SC-07-25-18 @layer:backend @linked @core @role_auditor
  Scenario: The only auditor's finding applies at once
    Given one auditor account with a person card of the same role
    When the auditor raises a finding on a closed month
    Then the month shows the finding

  @SC-07-25-19 @layer:flutter @linked @edge @role_auditor
  Scenario: Months of a locked year stay in the auditor's list
    Given closed months of an open year and locked months of an approved year
    When the auditor reads the closed periods
    Then both are listed by year and locked months offer no review actions

  @SC-07-25-20 @layer:flutter @linked @edge
  Scenario: A deleted site is marked in the audit records
    Given an audit event of a deleted site
    When the audit records name its site
    Then the site is marked as deleted and no internal id is shown

  @SC-07-25-21 @layer:flutter @linked @core @role_auditor
  Scenario: The audit records name what a month review did
    When a finding is raised, resolved or a month is reviewed
    Then each record and vote is titled by the status it set

  @SC-07-25-22 @layer:flutter @linked
  Scenario: Audit records show the date and time of an event
    When a recent audit record is read
    Then its date and clock time are shown beside the relative time

  @SC-07-25-23 @layer:flutter @linked @edge @role_auditor
  Scenario: An unavailable closed month link says so
    Given an auditor opens a link to a month they cannot read
    Then a not found message is shown and the address returns to the home page

  @SC-07-25-24 @layer:flutter @linked @edge @role_auditor
  Scenario: A closing pack has one file name wherever it is downloaded
    When the pack is downloaded from the closed month list or the month screen
    Then the file name carries the version of the closing record

  @SC-07-25-25 @layer:backend @linked @edge
  Scenario: The audit list says whether the event's site was deleted
    Given a site that was deleted
    When its audit events are listed
    Then each of them is flagged as belonging to a deleted site

  @SC-07-25-26 @layer:flutter @linked @edge
  Scenario: Sites that share a name are told apart in the site filter
    Given audit events of two sites with the same name
    When the site filter lists its choices
    Then both choices carry their site number

  @SC-07-25-32 @layer:flutter @linked @role_auditor
  Scenario: The journal can filter to a recent month
    Given an auditor opens journal entries
    When the auditor chooses a recent month
    Then the whole month is applied as the journal date range

  @SC-07-25-27 @layer:backend @linked @core @role_auditor
  Scenario: Closing a finding needs a note and records who closed it
    Given a closed month with a raised finding
    When the auditor resolves it
    Then a resolution note and a confirmation are required
    And the month shows who resolved it, when and why

  @SC-07-25-28 @layer:backend @linked @core @role_auditor
  Scenario: A former auditor cannot use an old token to read site receipts
    Given an auditor has signed in and the site has a receipt
    When the account is changed to a resident and the old token requests the receipt
    Then both the receipt and its PDF are denied

  @SC-07-25-29 @layer:flutter @linked @core @role_auditor
  Scenario: Audit screens label late fees, month totals and invoice limits
    Given a closed month has a flat late fee and a pending finding
    When the auditor opens the per-flat card and the finding form
    Then the late fee sits on its own line
    And the finding form shows the month totals to confirm against
    And the invoice approval limit is labelled with its amount

  @SC-07-25-30 @layer:flutter @linked @edge @role_auditor
  Scenario: An unavailable period link explains the access boundary
    Given an auditor opens a period link outside the assigned site or an absent period
    When the period is unavailable
    Then the message explains the period is absent or access is unavailable without distinguishing them

  @SC-07-25-31 @layer:flutter @linked @core @role_auditor
  Scenario: An auditor is told a foreign role URL is not open to the auditor role
    Given the auditor opens a manager URL
    When the app returns the auditor to their own page
    Then the notice says the page is not open to the auditor role

  @SC-07-25-33 @layer:flutter @linked @core @role_auditor
  Scenario: Journal date ranges are checked while editing
    Given an auditor enters a journal start and end date
    When the end date is earlier than the start date
    Then the range error appears before submitting and the filter cannot be applied
    And correcting the date clears the error and enables the filter
