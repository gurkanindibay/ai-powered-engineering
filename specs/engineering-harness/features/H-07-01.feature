Feature: Control dispatch and inspect safe telemetry

  @HSC-07-01-01
  Scenario: Pause dispatch until operator controls clear
    Given a run is paused or its approval gate is closed
    When the coordinator attempts dispatch
    Then dispatch remains blocked until the condition clears

  @HSC-07-01-02
  Scenario: Exclude message content from usage telemetry
    Given usage is collected from a provider session
    When telemetry is recorded
    Then message content is absent from the recorded data
