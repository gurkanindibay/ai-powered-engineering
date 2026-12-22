@EPIC-12 @STORY-12-06
Feature: Unit actions choose people through person cards
  Unit action pages hold no free-text person inputs. People are chosen or created through the shared person field.

  @SC-12-06-01 @layer:flutter @linked @core
  Scenario: Register a unit with people chosen from person cards
    Given the manager opens the new unit registration
    When the manager chooses the owner, the tenant and a household member through the person field
    Then the registration request carries person references and no inline name, phone or email

  @SC-12-06-02 @layer:flutter @linked @core
  Scenario: Edit a unit without retyping a person's identity
    Given the manager opens a unit for editing
    When the edit page is shown
    Then owner and tenant identity is read-only and opens the person card
    And the page has no person text inputs
    And occupancy changes are performed through the dedicated unit actions

  @SC-12-06-03 @layer:flutter @linked @core
  Scenario: Choose the primary contact by person id
    Given a unit has an active owner on record
    When the manager chooses that owner as the primary contact
    Then the contact request carries the owner's person id

  # REQ-042, acceptance criterion 16: the legacy residents tab no longer has its own person dialogs.
  @SC-12-06-04 @layer:gui @linked @core
  Scenario: Unit actions started from the residents tab choose people through the person picker
    Given the manager opens the residents tab of the manager cockpit
    When the manager starts a title transfer on a unit from its row
    Then the action runs in the unit workspace of the owners and residents module
    And the new owner is chosen or created through the person picker
    And the page has no name, phone or email input

  # Issue #1486: assigning a person must not reprice the flat.
  @SC-12-06-05 @layer:flutter @linked @core
  Scenario: Choosing an existing flat shows its own house type
    Given a vacant 3+1 flat
    When the manager enters that flat on the registration form and saves without touching the house type
    Then the form shows the 3+1 type and tariff, the request names no house type
    And the message does not report a new flat

  @SC-12-06-06 @layer:flutter @linked @core
  Scenario: Changing an existing flat's house type is confirmed first
    Given a vacant 3+1 flat
    When the manager picks another house type and saves
    Then nothing is sent until the manager confirms the change

  @SC-12-06-07 @layer:backend @linked @core
  Scenario: Assigning a resident keeps the flat's type and monthly due
    Given a vacant 3+1 flat
    When the manager assigns an owner without naming a house type or dues
    Then the flat is still 3+1 with the same monthly due and tariff override

  @SC-12-06-08 @layer:backend @linked @core
  Scenario: An explicit house type change keeps the type and its reference together
    Given a vacant 3+1 flat
    When the manager assigns an owner and changes the flat to 2+1
    Then the flat's house type and house type reference both name 2+1
