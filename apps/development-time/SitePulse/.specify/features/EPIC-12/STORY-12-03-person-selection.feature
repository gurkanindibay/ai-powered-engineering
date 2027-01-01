@EPIC-12 @STORY-12-03
Feature: Shared person selection components
  Person-aware flows reuse a searchable picker and one card form.

  @SC-12-03-01 @layer:flutter @linked @core
  Scenario: Search through more than one hundred people
    Given the site has more than one hundred people
    When the manager pages through the person picker
    Then people beyond the first one hundred can be selected

  @SC-12-03-02 @layer:flutter @linked @core
  Scenario: Explain why a person cannot take a role
    Given a matching person is ineligible for the selected unit role
    When the person appears in search results
    Then the row is disabled and explains the eligibility reason

  @SC-12-03-03 @layer:flutter @linked @core
  Scenario: Explain duplicate candidates before creating a person
    Given the manager enters details matching an existing person
    When duplicate detection returns candidate reasons
    Then the form lists those reasons and requires explicit confirmation to create a distinct person

  @SC-12-03-04 @GUI-12-03 @layer:gui @linked @core @role_manager
  Scenario: Choose an existing person through the live search API
    Given Unit "A Blok D:14" has an owner and another unit's owner exists in the same site
    When the manager starts a title transfer from the unit workspace and searches the picker for that person
    Then the picker's paged search request succeeds against the running backend
    And choosing the person makes them the owner without creating a new person card

  @SC-12-03-05 @layer:flutter @linked @core
  Scenario: Say in Turkish why a person cannot be chosen
    Given a person who is not eligible for the unit
    When the picker lists that person
    Then the reason is a Turkish sentence and never an internal code

  @SC-12-03-06 @layer:flutter @linked @edge
  Scenario: A person who will get a login needs an e-mail
    Given a new person opened from a flat assignment
    When it is saved without an e-mail
    Then the form marks the e-mail as required and saves nothing

@SC-12-03-07 @layer:flutter @linked @core @role_manager
  Scenario: An existing active person assigned to a flat gets no activation message
    Given the server returns no new activation for an existing active person
    When the manager saves the assignment
    Then the dialog confirms the assignment only
    And no account or activation message is shown
