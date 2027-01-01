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

  @SC-03-02-04 @layer:flutter @linked @role_saas
  Scenario: The site edit form starts with the site's saved plan
    Given a SaaS administrator manages a site on the STANDARD plan
    When the administrator opens the site's edit form
    Then the plan field shows the Standart plan
    When the administrator selects Premium and saves
    Then the site's plan is PREMIUM
    And the address field does not repeat the city

  @SC-03-02-05 @layer:flutter @linked @role_saas
  Scenario: SaaS Admin finds and inspects problem sites
    Given the platform has a site without units
    When the administrator searches or filters the site list to sites needing attention
    Then only matching sites are listed with warning badges
    When the administrator opens a site card
    Then the site's health summary is shown

  @SC-03-02-06 @layer:flutter @linked @role_saas
  Scenario: The Sites tab and the site forms have their own views and URLs
    Given a user with SAAS_ADMIN role
    When the administrator opens the Sites tab
    Then only the site directory is shown, without the platform totals
    When the administrator opens a site's edit form
    Then the URL names that form

  @SC-03-02-90 @layer:flutter @linked @core @role_saas
  Scenario: The site card shows the whole manager contact on a phone
    Given a phone-width screen
    When the admin reads a site card
    Then the manager phone and e-mail wrap under the name

  @SC-03-02-91 @layer:flutter @linked @core @role_saas
  Scenario: The sign-out question names the platform admin in Turkish
    Given the platform admin is signed in
    When they choose to sign out
    Then the question uses the Turkish role name

  @SC-03-02-92 @layer:flutter @linked @core @role_saas
  Scenario: A site whose manager password expired needs attention
    Given a site manager's temporary password has expired
    When the administrator filters to sites needing attention
    Then the site is listed with an expired password warning
    And the number of sites needing attention is shown with the platform totals

  @SC-03-02-93 @layer:flutter @linked @core @role_saas
  Scenario: The site health summary leads to the action
    Given the administrator opened a site's health summary
    Then the overdue amount is emphasised and the collection rate is shown
    And the administrator can renew the manager password or edit the site from there

  @SC-03-02-97 @layer:flutter @linked @edge @role_saas
  Scenario: The selected site sort label is shown in full
    Given the site directory
    When the admin sorts by overdue receivable
    Then the whole label is visible

  @SC-03-02-98 @layer:backend @linked @core @role_saas
  Scenario: A manager email change preserves the login account
    Given a registered site with a manager
    When the platform administrator changes the manager email
    Then the new email signs in and permits a password change after reload
    And a failed update leaves the site and login unchanged

  @SC-03-02-99 @layer:backend @linked @core @role_saas
  Scenario: A site address change is visible in the audit
    Given a registered site with an address
    When the platform administrator changes its address
    Then the site audit contains the previous and new addresses
    And unrelated personal addresses remain excluded

  @SC-03-02-07 @layer:flutter @linked @core @role_saas
  Scenario: The site attention KPI omits parenthetical list wording
    Given a SaaS admin dashboard with a site needing attention
    When the dashboard KPI is shown
    Then its label reads Dikkat gerektiren site without Listede

  @SC-03-02-08 @layer:flutter @linked @core @role_saas
  Scenario: SaaS results appear above the KPI card on a phone with filters behind Filtreler
    Given the SaaS admin opens the dashboard at 375 px
    When the search and directory are shown
    Then the directory is above the KPI card
    And the filters open from a Filtreler button

  @SC-03-02-09 @layer:flutter @linked @core @role_saas
  Scenario: The delete dialog identifies a site by city, creation date and e-mail
    Given a site with a city, creation date and manager e-mail
    When the SaaS admin opens its delete confirmation
    Then all three identifying details are shown

  @SC-03-02-10 @layer:flutter @linked @core @role_saas
  Scenario: Audit record filters collapse behind Filtreler on a phone
    Given the platform admin opens the audit records at 375 px
    When the screen loads
    Then the filters open from a Filtreler button

@SC-03-02-11 @layer:flutter @linked @core @role_saas
  Scenario: A refused site edit shows one inline error without duplicate punctuation
    Given the edit form refuses a manager e-mail already in use
    When the administrator saves the site
    Then the e-mail field shows the refusal once
    And no global error toast or double punctuation is shown
