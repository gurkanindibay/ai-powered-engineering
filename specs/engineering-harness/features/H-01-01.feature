Feature: Run and recover a candidate

  @HSC-01-01-01
  Scenario: Integrate and verify in isolation
    Given the controller has assigned all required stages
    When the workers finish their stages
    Then the controller integrates and verifies the candidate in isolation
    And the user's checkout remains untouched

  @HSC-01-01-02
  Scenario: Recover after competing claims and a worker crash
    Given two workers attempt to claim the same stage
    When the winning worker crashes and its lease expires
    Then recovery preserves one claim and reconciles the expired attempt
