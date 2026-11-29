Feature: Transfer an interrupted task

  @HSC-05-01-01
  Scenario: Keep one owner when sessions race
    Given multiple sessions claim the same issue
    When the claims are reconciled
    Then one winning claim remains
    And no stray owner label remains

  @HSC-05-01-02
  Scenario: Require child cancellation before candidate export
    Given a checkpointed candidate is ready for export
    And its original child has not been confirmed cancelled
    When the operator requests export
    Then export is refused
