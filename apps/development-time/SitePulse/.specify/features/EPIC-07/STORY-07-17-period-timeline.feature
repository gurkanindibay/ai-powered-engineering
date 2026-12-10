@EPIC-07 @STORY-07-17
Feature: Period timeline
  Every month and year shows its state, its one next step and who takes it.

  @SC-07-17-01 @layer:flutter @linked @core @role_manager
  Scenario: UX-1 FB-6 Every month names one next step and its owner
    Given months that are draft, open, closed, reviewed, reopened, locked and awaiting a reopen decision
    Then each shows exactly one next step
    And names its owner whenever something is due

  @SC-07-17-02 @layer:flutter @linked @edge @role_manager
  Scenario: UX-2 An unavailable action stays visible with its reason and the allowed alternative
    Given a month on which an action is not allowed
    Then the action is disabled
    And the row says why and what to do instead

  @SC-07-17-03 @layer:flutter @linked @core @role_manager
  Scenario: SM-4 The period list shows the simple state labels and none for a draft
    Given months in every state
    Then only Açık, Kapalı, Kilitli and Düzeltiliyor are shown
    And a draft month has no state label

  @SC-07-17-05 @layer:backend @linked @core @role_manager
  Scenario: UX-8 A debt on a statement carries its month and the state of that month
    Given an open debt whose billing month is closed
    When the statement is read
    Then the debt names the month and reports it as closed
