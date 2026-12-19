@EPIC-09 @STORY-09-12
Feature: Supplementary charges, effective due dates, and backdated penalty re-evaluation
  Supplementary charges bill missed closed-period days in the open period, effective_due_date
  governs grace and aging, and backdated payments re-evaluate penalties via ledger_adjustments.

  # Pending: Dedicated Gherkin test linkage for V41 penalty re-evaluation, V45 effective_due_date, and V46 supplementary charges.
  @SC-09-12-01 @pending
  Scenario: Backdated move-in posts a supplementary charge with source_period and effective_due_date
    Given a closed prior billing period and an open current billing period
    When a backdated move-in requires billing uncharged days from the closed period
    Then a supplementary charge with source_period is posted in the open period with effective_due_date >= due_date
    And backdated payments trigger PENALTY_REEVALUATION adjustments in ledger_adjustments
