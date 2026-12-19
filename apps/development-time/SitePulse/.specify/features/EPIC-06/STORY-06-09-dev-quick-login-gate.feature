@EPIC-06 @STORY-06-09
Feature: Developer quick-login handoff gate
  DevQuickLoginGate exposes fragment-based persona login only in non-production builds
  and structurally blocks handoff when DevQuickLoginGate.isProduction is true.

  # Pending: Dedicated Gherkin test linkage for DevQuickLoginGate production guard.
  @SC-06-09-01 @pending
  Scenario: Developer quick-login route is blocked in production builds
    Given a Flutter build where DevQuickLoginGate.isProduction is true
    When the router evaluates /quick-login
    Then quick-login handoff is structurally refused regardless of test overrides
