@EPIC-11 @STORY-11-11
Feature: Heating costs split by meter readings and area
  Heating costs split by meter readings and area.

  @SC-11-11-01 @layer:backend @linked
  Scenario: Approved heating period shares add up and the occupant is billed
    Given a heating period with meter readings and areas
    When the period is approved
    Then the shares add up to the total and the occupant is billed

  @SC-11-11-02 @layer:ui @linked
  Scenario: Manager records a fractional meter reading
    Given a manager opens a draft heating period
    When the manager saves a reading for a unit
    Then the full fractional reading is saved against the selected period and unit

  @SC-11-11-04 @layer:backend @linked
  Scenario: m² split names units without a floor area and otherwise sums exactly
    Given units without a recorded floor area
    When the heating split is previewed by m²
    Then the units are named, and once areas are recorded the unit shares add up to the total

  @SC-11-11-05 @layer:ui @linked
  Scenario: Manager records floor areas and previews the split per unit
    Given a manager adds a heating period
    When the cost, consumption share and allocation key are filled in
    Then each unit's amount is previewed and floor areas can be recorded

  # Pending: the browser suite needs a draft heating period with meter shares.
  @SC-11-11-03 @layer:ui @pending
  Scenario: Browser users approve a period and view posted shares
    Given a draft heating period has readings and calculated shares
    When a finance manager approves the period
    Then the period is approved and its shares remain visible

  @SC-11-11-90 @layer:backend @linked
  Scenario: The heating explanation shows no developer note
    Given a heating allocation period
    Then its explanation carries no internal "(verify)" marker

  @SC-11-11-06 @layer:ui @linked
  Scenario: A current meter reading below the previous one is refused on the field
    Given a manager records a meter reading
    When the current index is lower than the previous one
    Then the current index field says why and nothing is saved

  @SC-11-11-07 @layer:ui @linked
  Scenario: Approval waits for every reading and confirms per-flat charges
    Given a draft heating period where one flat has no meter reading
    When the manager opens the period
    Then the unread flat shows as waiting with its fixed share and approval is disabled
    And once every flat is read the confirmation lists each charge before approval

  @SC-11-11-08 @layer:backend @linked @edge
  Scenario: A flat with nobody registered blocks heating approval
    Given a draft heating period includes a flat with no owner and no tenant
    When the manager approves the period
    Then the approval is refused naming the flat and no charge is posted

  @SC-11-11-09 @layer:backend @linked @edge
  Scenario: A payment due date before the period ends is refused
    Given a heating period that ends on a given day
    When the manager enters an earlier payment due date
    Then the period is refused with a Turkish message

  # Pending: not automated in Gherkin yet; covered by unit or integration tests.
  @SC-11-11-91 @pending @role_manager
  Scenario: A heating split names flats that have nobody to bill
    Given a flat with a heating share has no owner or tenant
    When the manager approves the period
    Then nothing is posted and a Turkish message names the flat

  @SC-11-11-92 @layer:flutter @linked @edge @role_manager
  Scenario: A heating date can be typed the Turkish way
    Given a manager adds a heating period
    When a date is typed as GG.AA.YYYY
    Then it is accepted and the expected format stays visible

  @SC-11-11-93 @layer:flutter @linked @edge @role_manager
  Scenario: A heating form names flats without an area
    Given a flat has no floor area
    When the manager types a heating cost split by m²
    Then the flats without an area are named instead of a split

  @SC-11-11-12 @layer:flutter @linked @role_manager
  Scenario: A manager enters readings for several flats together
    Given a manager opens a draft heating period
    When the manager enters readings for several flats in the table
    Then valid readings are saved together and blank flats are skipped
    And a reading below the previous index prevents saving

  @SC-11-11-10 @layer:flutter @linked @core @role_manager
  Scenario: The heating approval titles the action once and tucks the rule behind Mevzuat
    Given a draft heating period with its shares ready
    When the manager opens the heating period and its approval form
    Then the split rule is summarized with the long legal note behind Mevzuat
    And the approval title and button do not repeat the same action phrase

  @SC-11-11-11 @layer:backend @linked @core @role_manager
  Scenario: A heating period label that already names heating is not prefixed again
    Given a heating period whose label already mentions heating
    When the period is approved into dues
    Then each flat's due period keeps that label without repeating the debt type

  @SC-11-11-13 @layer:flutter @linked @core @role_manager
  Scenario: Heating reading fields have 12 px spacing between them
    Given the manager opens the heating readings form on a phone
    When the previous, current and area fields are shown
    Then each field has 12 px of space before the next one
