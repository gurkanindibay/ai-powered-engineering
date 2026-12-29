@EPIC-07 @STORY-07-21
Feature: Period timeline
  Every month and year shows its state, its one next step and who takes it.

  @SC-07-21-01 @layer:flutter @linked @core @role_manager
  Scenario: UX-1 FB-6 Every month names one next step and its owner
    Given months that are draft, open, closed, reviewed, reopened, locked and awaiting a reopen decision
    Then each shows exactly one next step
    And names its owner whenever something is due

  @SC-07-21-02 @layer:flutter @linked @edge @role_manager
  Scenario: UX-2 An unavailable action stays visible with its reason and the allowed alternative
    Given a month on which an action is not allowed
    Then the action is disabled
    And the row says why and what to do instead

  @SC-07-21-03 @layer:flutter @linked @core @role_manager
  Scenario: SM-4 The period list shows the simple state labels and none for a draft
    Given months in every state
    Then only Açık, Kapalı, Kilitli and Düzeltiliyor are shown
    And a draft month has no state label

  @SC-07-21-04 @layer:backend @linked @core @role_manager
  Scenario: UX-3 The year overview includes the running year, newest first
    Given a year waiting for its year close and a newer year with an open month
    When the year timeline is read
    Then the running year is listed first as open with its 12 months

  @SC-07-21-05 @layer:backend @linked @core @role_manager
  Scenario: UX-8 A debt on a statement carries its month and the state of that month
    Given an open debt whose billing month is closed
    When the statement is read
    Then the debt names the month and reports it as closed

  @SC-07-21-06 @layer:backend @linked @core @role_manager
  Scenario: CL-3 A site with an assigned accountant says so on its periods
    Given a site with an assigned accountant
    When the manager lists its billing periods
    Then each period says the accountant closes it

  @SC-07-21-07 @layer:flutter @linked @edge @role_manager
  Scenario: CL-3 UX-2 The manager is not offered a close the accountant owns
    Given an open month on a site with an assigned accountant
    Then the next step names the accountant as owner
    And closing is disabled with the rule beside it
    And the accountant signing in for that site is still offered the close

  @SC-07-21-08 @layer:flutter @linked @core @role_manager
  Scenario: UX-1 UX-2 A closed month on the period list names its next step and its refused action
    Given a closed month that has not been reviewed
    When the manager opens period management
    Then the month asks the auditor to review it
    And says that no charge can be added to it

  @SC-07-21-09 @layer:flutter @linked @core @role_manager
  Scenario: UX-1 UX-3 FY-6 A year shows its state, next step, owner and 12 months
    Given billing months in two fiscal years
    Then each month is listed under its year, newest year first
    And each year names its next step and owner above a 12-month strip

  @SC-07-21-10 @layer:backend @linked @core @role_manager
  Scenario: UX-8 Every debt list the server returns names the state of each debt's month
    Given open debts whose billing month is closed
    When the resident dashboard, the sale clearance and the collections workspace are read
    Then each debt and each month amount reports the month as closed

  @SC-07-21-11 @layer:flutter @linked @core @role_manager
  Scenario: UX-8 SM-4 The resident debt screens write each debt's month with its state label
    Given an open debt in a closed month
    When the resident opens the balance card, the debt details and the payment dialog
    Then the month is shown with the label KAPALI
    And a draft month or one with no record is shown without a label

  @SC-07-21-91 @layer:flutter @linked @edge @role_manager
  Scenario: The month strip reads in calendar order
    Given a fiscal year of twelve months
    When its header is shown
    Then January comes first and December last

  @SC-07-21-92 @layer:flutter @linked @core
  Scenario: A width change keeps the accountant's open year page
    Given the accountant opened the year page of a site
    When the window becomes phone narrow
    Then no second page is opened over it
