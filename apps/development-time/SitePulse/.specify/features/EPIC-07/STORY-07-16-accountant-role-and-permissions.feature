@EPIC-07 @STORY-07-16
Feature: Accountant role, multi-site access, and KVKK contact grants
  An external accountant closes periods and years across assigned sites with redacted resident contacts unless granted per collection case.

  @SC-07-16-01 @layer:backend @linked @role_manager
  Scenario: RL-1 an accountant accesses only assigned sites
    Given an accountant is assigned to three sites
    When the accountant switches between assigned sites
    Then finance access is available at each assigned site
    And finance access to an unassigned site is refused

  @SC-07-16-02 @layer:backend @linked @role_manager
  Scenario: RL-4 contact data requires a current case-specific grant
    Given an accountant has finance access to a site
    When the accountant reads resident information without a case grant
    Then names and units are visible and contact data is hidden
    And a current audited case grant permits contact data only for that case

  @SC-07-16-03 @layer:backend @linked @role_manager
  Scenario: CL-3 the accountant closes periods and managers are fallback
    Given a site has an assigned accountant
    When a monthly close is requested
    Then the accountant can close the month
    And the manager can close only when no accountant is assigned

  @SC-07-16-04 @layer:backend @linked @role_manager
  Scenario: PM-1 accountant period and permission boundaries follow the table
    Given an accountant is assigned to a site
    When the accountant closes a month or invokes the close-authority gate
    Then close authorization succeeds for the accountant
    And site setup, fiscal-year start, and payment reversal remain forbidden

  @SC-07-16-05 @layer:backend @linked @role_resident
  Scenario: The tenant reads the receipt of a debt the owner paid for them
    Given the flat's owner pays the tenant's joint debt
    When the tenant opens that receipt
    Then the receipt is shown to the tenant

  @SC-07-16-06 @layer:backend @linked @role_manager
  Scenario: The accountant picks a debt to correct
    Given a flat of the accountant's site has open debts
    When the accountant picks the flat for an accrual correction
    Then its debts are listed with their open amounts and without receipts

  @SC-07-16-07 @layer:backend @linked @role_manager
  Scenario: The accountant reads a flat's account history
    Given a flat of the accountant's assigned site
    When the accountant opens the flat from the residents list
    Then its statement is shown read-only and the view is access logged
    And a flat of another site is refused

  @SC-07-16-08 @layer:flutter @linked @core @role_accountant
  Scenario: The accountant requests contact access from the residents list
    Given an assigned accountant viewing the site residents list
    When the accountant clicks İletişim erişimi talep et and submits a valid reason
    Then the site manager is notified and the accountant sees a confirmation message
