Feature: Prove the live execution path

  @HSC-08-01-01
  Scenario: Complete an authorized live run
    Given an operator-owned pilot uses a qualified live provider and transport
    When a representative authorized task is dispatched
    Then the worker returns a validated result within its gates and budget

  @HSC-08-01-02
  Scenario: Recover a real interrupted run
    Given an operator-owned pilot run is interrupted
    When a qualified replacement resumes the preserved candidate
    Then one verified result is produced

  @HSC-08-01-03
  Scenario: Validate the assigned worker pipeline in the adapter
    Given a deterministic T3 adapter assigns implementation and tester roles
    When each worker returns a validated result and the integrated gates pass
    Then the candidate reaches review readiness with an auditable result
