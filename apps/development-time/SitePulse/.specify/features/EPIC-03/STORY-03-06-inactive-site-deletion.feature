@EPIC-03 @STORY-03-06
Feature: Deletion of inactive or action-free sites
  A site can be deleted only when it has no units, dues or registration requests.

  @SC-03-06-01 @GUI-03-06 @layer:gui @linked @core @role_saas
  Scenario: Delete site without any related actions
    Given a site has zero units, zero dues collection, and zero registration requests
    When SaaS Admin confirms deletion of the site by typing its name
    Then the site is permanently removed from the system
    And the tenant portfolio is updated

  @SC-03-06-02 @GUI-03-07 @layer:gui @linked @core @role_saas
  Scenario: Invariant prevents deletion of active site with transactions
    Given a site has active units or dues records
    When SaaS Admin attempts to delete the site
    Then the deletion request is blocked
    And an explanatory invariant violation error is returned

  @SC-03-06-03 @layer:flutter @linked @role_saas
  Scenario: Deleting a site requires typing its name
    Given a site has no related actions
    When SaaS Admin asks to delete the site without typing its exact name
    Then the site is kept and an inline error is shown
    And the confirmation lists the site, its blocks and the manager account

  @SC-03-06-04 @layer:flutter @linked @core @role_saas_admin
  Scenario: Platform admin opens overdue money per site and sees site totals
    Given sites with and without an accrual exist
    When the platform admin opens the overdue KPI, a site edit form and the delete screen
    Then the overdue sites are listed with their open receivable
    And a card without accrual says there is no accrual yet
    And the edit header repeats the site totals
    And the delete screen says the site has no financial records
