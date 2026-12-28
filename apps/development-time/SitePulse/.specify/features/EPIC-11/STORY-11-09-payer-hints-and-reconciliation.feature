@EPIC-11 @STORY-11-09
Feature: Payer hints and daily bank reconciliation
  Payer hints and daily bank reconciliation.

  @SC-11-09-01 @layer:backend @linked
  Scenario: Transfer bypassing the virtual IBAN is ranked by phone and block-unit hints
    Given a transfer outside the virtual IBAN
    When hints are evaluated
    Then phone and block/unit hints rank the candidate units

  @SC-11-09-02 @layer:backend @linked
  Scenario: Daily reconciliation stores differences and unmatched lines
    Given a bank statement with differences
    When the daily reconciliation runs
    Then differences and unmatched lines are stored

  @SC-11-09-03 @layer:ui @linked
  Scenario: Manager syncs a selected bank feed
    Given the bank matching workspace lists a configured feed
    When the manager confirms a sync
    Then the workspace syncs the selected feed

  # Pending: the browser suite needs a deterministic Kuveyt Türk sandbox fixture.
  @SC-11-09-04 @layer:ui @pending
  Scenario: Browser users test a configured Kuveyt Türk sandbox connection
    Given a platform administrator has configured the sandbox credentials
    When the administrator verifies their password and tests the connection
    Then the connection result is displayed

  @SC-11-09-05 @layer:backend @linked
  Scenario: A line assigned by hand names its flat after approval
    Given an unmatched bank line assigned to a flat
    When the line is approved
    Then its queue card carries the flat and the payer instead of "Belirlenemedi"

  @SC-11-09-06 @layer:flutter @linked
  Scenario: The manual assignment dialog sends no message unless asked
    Given the manual assignment confirmation
    Then it speaks of the flat and the resident, not of the home owner
    And the information message is unchecked

  @SC-11-09-07 @layer:flutter @linked
  Scenario: A pending line assigned by hand does not read as unmatched
    Given an unmatched bank line assigned to a flat and not yet approved
    Then its queue card says "Elle eşleştirildi" instead of "Daire Bulunamadı"

  @SC-11-09-90 @layer:flutter @linked @core
  Scenario: An earlier error message does not stay over a later step
    Given a refused step left an error message
    When the user succeeds or opens another page
    Then the old message is gone

  @SC-11-09-91 @layer:flutter @linked @core
  Scenario: Changing the width keeps the open screen
    Given a user is working on a wide screen
    When the window becomes narrow
    Then the content keeps its place

  @SC-11-09-92 @layer:flutter @linked @core
  Scenario: An auditor does not request the reconciliation queue
    Given an auditor is signed in
    When a screen refreshes its data
    Then the reconciliation queue is not requested
