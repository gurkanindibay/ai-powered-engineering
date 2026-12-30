@EPIC-10 @STORY-10-04
Feature: Inter-ledger virman from the advance balance
  Surplus operational advance of a unit can be offset against its capital dues.

  @SC-10-04-01 @GUI-10-09 @layer:gui @core @role_manager
  Scenario: Virman dialog offers the real advance balance of the unit
    Given the owner of unit A14 has paid 3500.00 by FAST with description "AHMET YILMAZ AVANS"
    When the site manager opens the virman dialog in dues management
    Then the virman unit list shows an advance of "₺3.500,00"

  @SC-10-04-02 @GUI-09-07 @layer:gui @edge @role_manager
  Scenario: Virman transfer clears a capital due from the advance balance
    Given unit 14 has an advance balance of 3500.00 and an accrued capital due of 2500.00
    When the site manager executes a virman transfer of 2500.00 to the capital project
    Then the advance balance of unit 14 decreases to 1000.00
    And the capital dues liability is fully paid
    And an inter-ledger audit record is stored in collection_transactions

  # Verified by the Flutter network test that refreshes the overview after virman.
  @SC-10-04-03 @layer:api @core @role_manager @linked
  Scenario: The site overview reflects the remaining advance after virman
    Given unit A-2 has an advance balance of 3500.00 and a capital due of 2500.00
    When the site manager completes the virman transfer
    Then the dashboard overview shows an advance balance of 1000.00 for unit A-2
    And the overview total advance balance is 1000.00

  @SC-10-04-04 @layer:flutter @linked @edge @role_manager
  Scenario: The virman form starts empty
    When the site manager opens the virman form
    Then the amount and the note are empty

  @SC-10-04-05 @layer:flutter @linked @edge @role_manager
  Scenario: A virman above the advance is refused in the form
    Given a flat with an advance balance
    When the manager enters a larger amount
    Then the form says the advance balance cannot be exceeded and stays open

  @SC-10-04-06 @layer:flutter @linked @edge @role_manager
  Scenario: A refused virman is shown on the form
    Given the server refuses the transfer
    When the manager confirms the virman
    Then the form stays open with the server's reason

  @SC-10-04-07 @layer:backend @linked @edge @role_manager
  Scenario: Insufficient advance identifies the role in Turkish
    Given a flat has no owner advance
    When the manager transfers from the owner advance
    Then the refusal names the owner in Turkish
