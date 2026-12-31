@EPIC-07 @STORY-07-27
Feature: Usability release gates
  Untrained small-site managers and an accountant finish the slice's period-close tasks unaided, inside the
  friction budget, before the slice reaches real sites. The runnable kit, the participants, the seeded state,
  the pass rule and the finding template live in docs/testing/USABILITY_TEST_PROTOCOL.md (UT-1 through UT-4).

  # Pending: UT-1 task A is a facilitated session on staging; no automated step observes unaided completion yet (manual session, no open tracking issue)
  @SC-07-27-01 @pending @core @role_manager
  Scenario: UT-1 UT-2 RC-1 A manager records a late cash payment for a closed month unaided
    Given Eylül 2026 is closed and holds an unpaid debt
    And today is 19 Kasım 2026, after the close
    When the manager records the cash the resident paid on 28 Eylül
    Then the refusal names RC-1 and offers today's date with the value date kept
    And the manager records it in at most two taps from the refusal without help
    And the debt is settled and Eylül 2026 stays closed

  @SC-07-27-05 @linked @layer:flutter @role_manager
  Scenario: A closed payment date offers a prefilled value-date retry
    Given a manager enters a payment date in a closed period
    When the server refuses the payment with RC-1
    Then the manager can retry with today's booking date and the entered value date

  # Pending: UT-1 task B is a facilitated session on staging; the tap budget and unaided completion need a person (manual session, no open tracking issue)
  @SC-07-27-02 @pending @core @role_manager
  Scenario: UT-1 UT-2 FB-2 FB-6 A manager clears a blocked auto-close and closes the month in one wizard session
    Given Ekim 2026 has ended and is open with one blocking close check
    And Kasım 2026 is the current month and has not ended
    When the manager opens the close wizard and clears the blocking check
    Then the wizard names the blocking check and the RC-10 count before it passes
    And once the check passes the month closes in at most three taps from the dashboard
    And Kasım 2026 offers no close action
    And the closed month shows its next action and owner without a state name

  # Pending: UT-3 is a facilitated session on staging with the UT-1 group; the year close needs a person to run it unaided (manual session, no open tracking issue)
  @SC-07-27-03 @pending @core @role_manager
  Scenario: UT-3 UT-2 FB-4 FB-6 The same group closes a year through the recorded assembly approval
    Given Eylül to Kasım 2026 are closed and Aralık 2026 is open in a closing fiscal year
    When the manager closes the remaining month and the year
    Then the remaining month and the year close in one wizard session
    And the year becomes audited
    And a manager records the assembly decision
    And an accountant is offered no assembly form
    And the year page shows its next action and owner without a state name
    And every participant finishes the parts their role allows without help

  # Pending: FB-1 is observed by the facilitator at a pinned auto-close day in the UT-1 session (manual session, no open tracking issue)
  @SC-07-27-04 @pending @core @role_manager
  Scenario: UT-1 FB-1 A passing month auto-closes with no manager period action
    Given a simple-mode site whose ended month passes every close check and auto-close is on
    When the auto-close day passes
    Then the month closes without a manager period action
    And the dashboard asks the manager for no period action

  @SC-07-27-06 @layer:flutter @linked @edge @role_manager
  Scenario: Filter chips keep a 48 px touch target
    Given the app theme
    When a filter chip is shown
    Then it is at least 48 px high

  @SC-07-27-07 @layer:flutter @linked @edge @role_manager
  Scenario: Labels and actions fit a 320 px phone
    Given a phone 320 px wide
    Then the bottom navigation shows short labels and the header names the site
    And a bar with three actions stacks them

  @SC-07-27-08 @layer:backend @linked @core @role_manager
  Scenario: Reassignment preview is scoped and leaves the ledger unchanged
    Given an eligible receipt and target debtor with open liabilities
    When an authorized manager previews its reassignment
    Then the estimate uses the approval allocation and does not change the ledger
    And foreign-site resources and unauthorized callers are refused

  @SC-07-27-09 @layer:flutter @linked @core @role_manager
  Scenario: A reassignment preview identifies its provisional period allocations
    Given the manager entered a valid reassignment request
    When they preview the allocation
    Then the periods, principal, late fee and advance are displayed with exact money amounts
    And the estimate is identified as subject to change before approval

  @SC-07-27-90 @layer:flutter @linked @edge @role_manager
  Scenario: A contractor payment error clears once its field is valid
    Given required errors on the disbursement form
    When a field is filled
    Then its error clears
