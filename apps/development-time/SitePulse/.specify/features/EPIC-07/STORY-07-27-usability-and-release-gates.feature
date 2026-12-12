@EPIC-07 @STORY-07-27
Feature: Usability release gates
  Untrained small-site managers and an accountant finish the slice's period-close tasks unaided, inside the
  friction budget, before the slice reaches real sites. The runnable kit, the participants, the seeded state,
  the pass rule and the finding template live in docs/testing/USABILITY_TEST_PROTOCOL.md (UT-1 through UT-4).

  # Pending: UT-1 task A is a facilitated session on staging; no automated step observes unaided completion yet (#1003)
  @SC-07-27-01 @pending @core @role_manager
  Scenario: UT-1 UT-2 RC-1 A manager records a late cash payment for a closed month unaided
    Given Kasım 2026 is closed and holds an unpaid debt
    And today is 10 Aralık 2026, after the close
    When the manager records the cash the resident paid on 28 Kasım
    Then the refusal names RC-1 and offers today's date with the value date kept
    And the manager records it in at most two taps from the refusal without help
    And the debt is settled and Kasım 2026 stays closed

  # Pending: UT-1 task B is a facilitated session on staging; the tap budget and unaided completion need a person (#1003)
  @SC-07-27-02 @pending @core @role_manager
  Scenario: UT-1 UT-2 FB-2 FB-6 A manager clears a blocked auto-close and closes the month in one wizard session
    Given Aralık 2026 is open with one failing close check
    When the manager opens the close wizard and follows the failing check to its fix screen
    Then the RC-10 message names the failing check
    And once the check passes the month closes in at most three taps from the dashboard
    And the closed month shows its next action and owner without a state name

  # Pending: UT-3 is a facilitated session on staging with the UT-1 group; the year close needs a person to run it unaided (#1009)
  @SC-07-27-03 @pending @core @role_manager
  Scenario: UT-3 UT-2 FB-4 FB-6 The same group closes a year through the recorded assembly approval
    Given every month of 2026 is closed and the assembly decision is not recorded
    When the manager starts the year close from the year page
    Then the remaining months and the year close in one wizard session
    And the assembly decision is recorded
    And the year page shows its next action and owner without a state name
    And every participant finishes without help
