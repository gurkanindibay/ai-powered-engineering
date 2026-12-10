@EPIC-07 @STORY-07-11
Feature: Accrual corrections with cancel, re-issue and credit note
  A wrong liability is corrected with an approved, audited entry; the original is never edited.

  @SC-07-11-01 @layer:backend @linked @core @role_manager
  Scenario: A cancelled liability moves its payment to the advance balance
    Given the owner of unit "A-14" owes 1400.00 for period "2026-10" and has paid 600.00
    When the manager requests a cancellation with reason "duplicate charge"
    And a second manager approves it
    Then the liability is CANCELLED and a reversing entry of 1400.00 is in the ledger
    And 600.00 is credited to the owner's advance balance
    And the receipt of the 600.00 payment is unchanged

  @SC-07-11-02 @layer:backend @linked @core @role_manager
  Scenario: A re-issue replaces the amount and links to the original
    Given the owner of unit "A-14" owes 1800.00 for period "2026-10" instead of 1400.00
    When the manager requests a re-issue for 1400.00 with reason "wrong house type"
    And a second manager approves it
    Then the original liability is CANCELLED
    And a new liability of 1400.00 for period "2026-10" refers to the original

  @SC-07-11-03 @layer:backend @linked @core @role_manager
  Scenario: A credit note reduces the amount and its late fee in proportion
    Given unit "A-14" owes 1400.00 due on "2026-10-15" with a late fee of 23.33
    When a credit note of 700.00 with reason "budget revision" is approved
    Then the liability amount is 700.00
    And the late fee is 11.67

  @SC-07-11-04 @layer:backend @linked @edge @role_manager
  Scenario: The requester cannot approve their own correction
    Given the manager requested a cancellation of a liability
    When the same manager tries to approve it
    Then the approval is rejected with status 403
    And the liability is unchanged

  @SC-07-11-05 @layer:backend @linked @core @role_homeowner
  Scenario: The resident statement shows the correction
    Given a credit note of 700.00 on period "2026-10" of unit "A-14" was approved
    When the resident of unit "A-14" opens the account statement
    Then the statement shows the original charge and the credit note with its reason

  @SC-07-11-06 @layer:backend @linked @core @role_manager
  Scenario: EC-6 Bulk tariff correction posts credit notes and re-issues in the open month under four-eyes
    Given a closed period "2026-11" whose operational dues used the wrong tariff and an open period "2026-12"
    When a manager requests bulk tariff correction and a second manager approves
    Then pending four-eyes correction requests are created and approved without modifying the closed snapshot

  @SC-07-11-07 @layer:flutter @linked @core @role_manager
  Scenario: CR-1 CR-2 CR-3 CR-4 CR-5 EC-6 Correction path guidance offers only allowed paths for a closed-month debt
    Given a debt in a closed billing period
    When allowed correction paths are computed for unpaid, paid, and cancelled states
    Then only the paths valid for that debt state are offered

  @SC-07-11-08 @layer:flutter @linked @core @role_manager
  Scenario: CR-6 CR-7 Locked fiscal year disables period reopen in correction path guidance
    Given a closed-month debt inside a locked fiscal year
    When the correction guidance sheet is opened
    Then CR-6 period reopen is hidden and CR-7 open-month guidance is displayed

  @SC-07-11-09 @layer:flutter @linked @core @role_manager
  Scenario: UT-4 RC-5 Move-out dated in a closed month guides to CR-3 responsibility transfer
    Given a manager records a move-out dated in a closed month
    When the RC-5 refusal is returned
    Then the UI displays the Turkish RC-5 message with the CR-3 responsibility transfer action
