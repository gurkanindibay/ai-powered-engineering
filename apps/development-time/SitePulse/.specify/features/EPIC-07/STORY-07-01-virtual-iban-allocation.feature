@EPIC-07 @STORY-07-01
Feature: Flat-specific virtual IBAN allocation
  Every unit gets a unique virtual IBAN under the site's collection account,
  stored immutably and shown on the resident dashboard.

  @SC-07-01-01 @layer:backend @linked @core @role_manager
  Scenario: Automated allocation of a virtual IBAN upon unit setup
    Given a new flat "A Blok Daire 14" is registered in "Begonya Sitesi"
    When the virtual IBAN generation service is triggered
    Then a valid 26-character TR virtual IBAN with correct check digits is generated
    And the IBAN is unique and stored against the unit

  @SC-07-01-02 @layer:backend @linked @core @role_homeowner
  Scenario: Resident dashboard includes the allocated virtual IBAN
    Given unit "A Blok D:14" has an allocated virtual IBAN
    When the resident dashboard is queried
    Then the dashboard contains the dedicated virtual IBAN of the unit

  @SC-07-01-03 @layer:flutter @linked @edge @role_homeowner
  Scenario: A flat without a virtual IBAN shows none
    Given a flat has no virtual IBAN
    When the resident opens its payment details
    Then no IBAN number and no copy button are shown, only that none is allocated

  @SC-07-01-91 @layer:flutter @linked @edge @role_manager
  Scenario: The whole virtual IBAN is readable on a phone
    Given a flat with a virtual IBAN
    When the card is shown at 375px
    Then no digit is clipped

  @SC-07-01-92 @layer:backend @linked @core
  Scenario: A flat with no stored IBAN has none
    Given a flat has no IBAN stored
    When the site data is loaded
    Then no IBAN is generated for it
