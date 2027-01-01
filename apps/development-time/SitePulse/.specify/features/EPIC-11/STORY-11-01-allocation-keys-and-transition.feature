@EPIC-11 @STORY-11-01
Feature: Allocation keys and the 90-day transition
  Allocation keys and the 90-day transition.

  @SC-11-01-01 @layer:backend @linked
  Scenario: Budget line split by house type or meter weights
    Given a budget line allocated by house type and meter keys
    When the budget is approved and dues are generated
    Then each unit share follows the configured weights and the shares add up to the line total

  @SC-11-01-02 @layer:backend @linked
  Scenario: Site in transition accrues the tariff and reports it without basis
    Given a site that requires a budget but is still within the 90-day transition
    When dues are accrued from the tariff
    Then the accrual is reported as without a budget basis

  @SC-11-01-03 @layer:backend @linked
  Scenario: Per-unit split previewed before the draft is saved
    Given the typed lines of a draft budget
    When the split is previewed
    Then each unit share matches the saved draft, the shares add up to the total and nothing is stored

  @SC-11-01-04 @layer:backend @linked
  Scenario: Heating line split by m² needs every unit's floor area
    Given a draft budget with a heating line split by m²
    When a unit has no floor area
    Then the split is refused and names the unit

@SC-11-01-05 @layer:flutter @linked @core @role_manager
  Scenario: A smaller budget draft is shown as a decrease with a positive rate
    Given a draft budget whose annual amount is smaller than the baseline
    When the manager views the budget card
    Then the change reads azalış with a positive percentage
