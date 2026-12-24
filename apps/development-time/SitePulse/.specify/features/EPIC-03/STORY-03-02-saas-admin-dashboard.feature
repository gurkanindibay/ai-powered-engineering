@EPIC-03 @STORY-03-02
Feature: SaaS super admin management dashboard
  The SaaS administrator sees the whole portfolio with cumulative statistics.

  @SC-03-02-01 @GUI-03-01 @layer:gui @linked @smoke @role_saas
  Scenario: SaaS Admin views portfolio overview
    Given a user with SAAS_ADMIN role
    When accessing the SaaS Super Yönetici dashboard
    Then display active site cards for every registered site

  @SC-03-02-02 @GUI-03-01 @layer:api @linked @smoke @role_saas
  Scenario: Portfolio statistics agree with the site list
    Given a user with SAAS_ADMIN role
    When accessing the SaaS Super Yönetici dashboard
    Then the totals for sites, units and monthly dues equal the sum of the site list

  @SC-03-02-03 @layer:unit @linked
  Scenario: Dashboard shows live platform metrics and an honest empty state
    Given a user with SAAS_ADMIN role
    And the platform has no registered sites
    When accessing the SaaS Super Yönetici dashboard
    Then the site, unit and monthly dues totals are zero
    And no hardcoded uptime or platform volume figure is shown

  @SC-03-02-05 @layer:flutter @linked @core @role_saas
  Scenario: Unassigned sites disable password reset with guidance and route redirects unwind pushed pages
    Given a SaaS admin viewing a site without an assigned manager and an open imperative subpage
    When checking the Şifre Yenile action
    Then it is disabled with an explanatory tooltip and ignores taps
    And navigating to a restricted route redirects home and unwinds the pushed subpage stack

  @SC-03-02-04 @layer:flutter @linked @role_saas
  Scenario: The site edit form starts with the site's saved plan
    Given a SaaS administrator manages a site on the STANDARD plan
    When the administrator opens the site's edit form
    Then the plan field shows STANDARD
    When the administrator selects PREMIUM and saves
    Then the site's plan is PREMIUM
