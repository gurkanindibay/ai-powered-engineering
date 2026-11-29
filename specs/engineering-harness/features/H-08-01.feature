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
