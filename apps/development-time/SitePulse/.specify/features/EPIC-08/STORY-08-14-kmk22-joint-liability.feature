@EPIC-08 @STORY-08-14
Feature: KMK Art. 22 owner joint liability tracking
  Open tenant operational dues track the titled owners jointly liable under KMK Art. 22/1
  in dues_liability_joint_owners without duplicating dues_liabilities rows.

  # Pending: Dedicated Gherkin test linkage for dues_liability_joint_owners interval tracking.
  @SC-08-14-01 @pending
  Scenario: Tenant operational liability records jointly liable owner intervals without duplicating debt
    Given a unit with an active tenant and one or more titled owners during the billing month
    When operational dues accrue to the tenant
    Then dues_liability_joint_owners records each owner's liable_from and liable_through interval
    And no duplicate dues_liabilities rows are created for the owner
