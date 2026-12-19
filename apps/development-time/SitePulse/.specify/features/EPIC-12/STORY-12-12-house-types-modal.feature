@EPIC-12 @STORY-12-12
Feature: House types and dues tariffs manager
  Site managers create, list, and delete house types and default monthly tariffs via HouseTypesModal.

  # Pending: Dedicated Gherkin test linkage for HouseTypesModal house type CRUD endpoints.
  @SC-12-12-01 @pending
  Scenario: Site manager creates and deletes a house type in HouseTypesModal
    Given the site manager opens HouseTypesModal from the dashboard or units workspace
    When creating or deleting a house type with a monthly tariff
    Then the house types API persists the change and refreshes the list
