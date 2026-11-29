Feature: Select eligible capacity

  @HSC-02-01-01
  Scenario: Fail over only to healthy qualified capacity
    Given a provider is exhausted
    When dispatch selects another healthy qualified T3 provider
    Then the task proceeds on that provider
    And dispatch parks when remaining targets fall below the risk floor

  @HSC-02-01-02
  Scenario: Reserve budget before dispatch
    Given the requested reservation exceeds the remaining task budget
    When the controller evaluates dispatch
    Then it blocks the worker before execution
