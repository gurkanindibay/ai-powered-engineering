Feature: Dispatch one review per eligible round

  @HSC-06-01-01
  Scenario: Wait for green checks and use a healthy reviewer
    Given a review event arrives while CI is red
    When the same review round later becomes eligible
    Then it dispatches once through a healthy reviewer

  @HSC-06-01-02
  Scenario: Open another round after a new submission
    Given a reviewer has submitted a verdict
    When the author submits new commits on the same head branch
    Then another review round opens
