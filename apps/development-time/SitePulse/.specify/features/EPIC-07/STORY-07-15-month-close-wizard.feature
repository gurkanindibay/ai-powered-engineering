@EPIC-07 @STORY-07-15
Feature: Month close wizard
  A manager closes a month through checklist, warnings, confirmation and result.

  @SC-07-15-01 @layer:e2e @linked @core @role_manager
  Scenario: FB-2 A clean month closes in three taps from the dashboard
    Given September has ended, is still open and passes every close check
    When the manager chooses to close it on the dashboard, continues and confirms
    Then the month is closed and the wizard shows the result

  @SC-07-15-02 @layer:flutter @linked @edge @role_manager
  Scenario: FB-2 The dashboard does not offer a month that has not ended
    Given the oldest open month has not ended
    Then the dashboard shows no close action

  @SC-07-15-03 @layer:flutter @linked @edge @role_manager
  Scenario: UX-4 A blocked month shows its checklist and cannot be confirmed
    Given a close check blocks the month
    When the manager opens the wizard
    Then the blocking check is listed and the wizard cannot continue

  @SC-07-15-04 @layer:flutter @linked @core @role_manager
  Scenario: CL-8 Each accepted warning needs a reason before confirmation
    Given the month has a warning
    When the manager continues without a reason
    Then the wizard stays on the warning step
    And a written reason is kept when the manager goes back and forth

  @SC-07-15-05 @layer:flutter @linked @core @role_manager
  Scenario: CL-3 CL-4 Closing through earlier open months scopes each warning reason to its month
    Given an earlier month is still open
    When the manager closes the later month and accepts its warning
    Then both months are submitted in order with the reason on the month that raised it

  @SC-07-15-06 @layer:flutter @linked @edge @role_manager
  Scenario: UX-4 A failed close is reported on the result step
    Given the close request fails
    When the manager confirms
    Then the result step says the month was not closed

  @SC-07-15-07 @layer:flutter @linked @core @role_manager
  Scenario: UX-4 Each check is worded by its result and without internal codes
    Given the month passes every close check
    When the manager opens the passed checks in the wizard
    Then each one says what is in order, never the failure text or a check code

  @SC-07-15-08 @layer:flutter @linked @core @role_manager
  Scenario: UX-4 A closed month offers its closing pack as the next step
    Given the manager has just closed a month
    When the result step is shown
    Then the manager can download that month's closing pack
    And the wizard's download retrieves the latest PDF without requiring a version

  @SC-07-15-09 @layer:flutter @linked @edge @role_manager
  Scenario: A deferred earlier-month check is excluded from the passed count
    Given a later month's prerequisite check depends on a month in the same close sequence
    When the manager reviews and expands the later month's checklist summary
    Then the passed count excludes that prerequisite from its numerator
    And the checklist shows it will be checked again after the earlier month closes

  @SC-07-15-10 @layer:flutter @linked @edge @role_accountant
  Scenario: The accountant is told why the automatic close did not run
    Given an assigned accountant and a month past its automatic close day
    When the accountant opens the site
    Then a card says the automatic close did not complete and why

  # Pending: not automated in Gherkin yet; covered by unit or integration tests.
  @SC-07-15-11 @pending @role_accountant
  Scenario: A statement receipt of the closing day is counted once
    Given a bank statement line dated today is approved
    When the month is closed the same day
    Then nothing is shown as collected after the close

  @SC-07-15-12 @layer:flutter @linked @core @role_accountant
  Scenario: Re-closing a month shows the previous version figures before closing
    Given a reopened month has a previous closing snapshot
    When the accountant reaches the re-close confirmation
    Then the card shows the previous version and the new accrued, collected and open amounts

  @SC-07-15-13 @layer:flutter @linked @edge @role_accountant
  Scenario: The automatic close card names the retry date and the reason
    Given an automatic close waiting out the three-day reminder notice
    When the accountant reads the automatic close card
    Then the card says the waiting period is the reason
    And it names the date the automatic close will be retried

  @SC-07-15-14 @layer:flutter @linked @core @role_manager
  Scenario: The close confirmation lists its rules as short bullets
    Given the manager reaches the close confirmation step
    When the reopening rules are shown
    Then each rule is a separate bullet line
