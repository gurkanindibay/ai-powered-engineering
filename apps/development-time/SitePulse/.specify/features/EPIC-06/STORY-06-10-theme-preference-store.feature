@EPIC-06 @STORY-06-10
Feature: Persisted dark and light theme preference via ThemeStore
  ThemeStore manages light, dark, and system theme preferences in an isolated
  ValueNotifier persisted under theme_mode without rebuilding unrelated controllers.

  # Pending: Dedicated Gherkin test linkage for ThemeStore persistence and profile toggle.
  @SC-06-10-01 @pending
  Scenario: Toggling theme mode in profile sheet updates ThemeStore and persists theme_mode
    Given an authenticated user opens the profile and role sheet
    When the user toggles dark mode or selects follow-system theme
    Then ThemeStore updates its ValueNotifier and persists theme_mode without notifying DashboardController
