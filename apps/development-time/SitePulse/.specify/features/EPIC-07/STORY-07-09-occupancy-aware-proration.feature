@EPIC-07 @STORY-07-09
Feature: Occupancy-aware accrual and proration
  Operational dues for a month are shared between its occupants by the days each was responsible.

  @SC-07-09-01 @layer:backend @linked @core @role_manager
  Scenario: A mid-month move-in splits the month between owner and tenant
    Given proration is enabled for the site
    And unit "A-14" has monthly dues of 1400.00 and is vacant
    And a tenant moves into unit "A-14" on "2026-10-11"
    When period "2026-10" is accrued
    Then the owner owes 451.61 for period "2026-10"
    And the tenant owes 948.39 for period "2026-10"
    And the two shares add up to 1400.00

  @SC-07-09-02 @layer:backend @linked @core @role_manager
  Scenario: A unit created mid-month is charged from its creation date
    Given proration is enabled for the site
    And unit "C-2" with monthly dues of 1800.00 is created on "2026-11-16"
    When period "2026-11" is accrued
    Then unit "C-2" owes 900.00 for period "2026-11"

  @SC-07-09-03 @layer:backend @linked @edge @role_manager
  Scenario: A move-out recorded after accrual re-splits the open liability
    Given proration is enabled for the site
    And the tenant of unit "A-14" owes 1400.00 for period "2026-10" and has paid 1400.00
    When a move-out of the tenant is recorded on "2026-10-21"
    Then a split correction is requested for the open liability
    When a different manager approves the split correction
    Then the tenant's share of period "2026-10" is corrected to 903.23 and is paid
    And 496.77 is held as the departed tenant's own advance
    And the owner owes 496.77 for period "2026-10"

  @SC-07-09-04 @layer:backend @linked @edge @role_manager
  Scenario: With proration switched off the occupant on the accrual date owes the whole month
    Given proration is disabled for the site
    And a tenant moves into unit "A-14" on "2026-10-11"
    When period "2026-10" is accrued on "2026-10-20"
    Then the tenant owes 1400.00 for period "2026-10"
    And the owner owes nothing for period "2026-10"

  @SC-07-09-05 @layer:backend @linked @edge @role_manager
  Scenario Outline: A scheduler retry after move-in does not add another monthly liability
    Given proration is <setting>
    And unit "A-14" with monthly dues of 1400.00 is vacant
    And the scheduler accrues period "2026-10" to the owner
    When a tenant moves into unit "A-14" on "2026-10-11"
    And the scheduler retries period "2026-10"
    Then unit "A-14" still has exactly one 1400.00 operational liability for period "2026-10"

    Examples:
      | setting  |
      | disabled |
      | enabled  |

  @SC-07-09-06 @layer:backend @linked @edge @role_manager
  Scenario Outline: A manual accrual retry after move-in does not add another monthly liability
    Given proration is <setting>
    And unit "A-14" with monthly dues of 1400.00 is vacant
    And manual accrual records period "2026-10" to the owner
    When a tenant moves into unit "A-14" on "2026-10-11"
    And the manager manually retries period "2026-10"
    Then unit "A-14" still has exactly one 1400.00 operational liability for period "2026-10"

    Examples:
      | setting  |
      | disabled |
      | enabled  |

  @SC-07-09-07 @layer:backend @linked @core @role_manager
  Scenario: A back-dated start date in an open accrued month posts a supplementary charge there
    Given proration is enabled
    And period "2026-10" is open and unit "A-3" with monthly dues of 1500.00 was not billed for it
    When the manager assigns an owner to unit "A-3" effective "2026-10-11" on "2026-11-19"
    Then period "2026-10" holds a supplementary charge of 1016.13 for the owner, which is 21 of 31 days
    And the charge refers to period "2026-10" and keeps that period's due date

  @SC-07-09-08 @layer:backend @linked @core @role_manager
  Scenario: A back-dated start date in a closed month posts supplementary charges in the open period
    Given proration is enabled
    And period "2026-10" is closed and period "2026-11" is open, and unit "A-3" was billed for neither
    When the manager assigns an owner to unit "A-3" effective "2026-10-11" on "2026-11-19"
    Then period "2026-11" holds two supplementary charges for the owner
    And one refers to period "2026-10" with 1016.13 and one refers to period "2026-11" with 1500.00
    And period "2026-10" gains no liability and its snapshot is unchanged

  @SC-07-09-09 @layer:backend @linked @edge @role_manager
  Scenario: Days already billed to someone are not charged again
    Given proration is enabled
    And unit "A-3" already has an operational liability for period "2026-10"
    When the manager assigns an owner to unit "A-3" effective "2026-10-11" on "2026-11-19"
    Then no supplementary charge is posted and the split goes through a four-eyes correction

  @SC-07-09-10 @layer:backend @linked @edge @role_manager
  Scenario: FIFO settles the charge that refers to the oldest month first
    Given unit "A-3" owes a supplementary charge for "2026-10" and its own charge for "2026-11"
    When 1016.13 is received for unit "A-3"
    Then the charge that refers to "2026-10" is paid and the "2026-11" charge is untouched

  @SC-07-09-11 @layer:flutter @linked @core @role_manager
  Scenario: Manager toggles occupancy proration policy from accrual settings
    Given the site's proration policy is disabled
    When the manager opens accrual settings and enables occupancy proration
    Then PUT /api/v1/site-admin/proration-policy updates the policy and shows the active badge

  @SC-07-09-12 @layer:backend @linked @core
  Scenario: A same-day move-in replaces the pending move-out split
    Given a tenant moved out and the split correction is pending
    When a new tenant moves in on the same day
    Then the pending split is rejected
    And one pending correction gives the new tenant their share

  @SC-07-09-13 @layer:backend @linked @core @role_manager
  Scenario: A correction never pays the next person's charge with the previous person's money
    Given a person paid a charge and no longer holds that role on the unit
    When a split, cancellation or sale correction of that charge is approved
    Then the payment first settles the payer's own share
    And the rest is held in the payer's name, where only they can claim it
    And the person who holds the role now still owes their own share
