@EPIC-03 @STORY-03-07
Feature: Temporary password renewal and recovery for site managers
  The SaaS admin reissues a temporary password for a manager who lost theirs.

  @SC-03-07-01 @GUI-03-08 @layer:gui @linked @core @role_saas
  Scenario: SaaS Admin renews temporary password for a site manager
    Given a registered site with a site manager
    When SaaS Admin triggers "Şifre Yenile" for the site
    Then a new cryptographically secure temporary password (pattern: SP-[A-Z0-9]{4}-PASS) is generated
    And the site admin record is updated with mustChangePassword = true
    And the credentials dialog is presented to the SaaS Admin for delivery to the site manager

  @SC-03-07-02 @layer:api @linked
  Scenario: Password renewal fails for non-existent site
    When SaaS Admin requests password renewal for an invalid site_id
    Then the request fails with 404 Not Found

  @SC-03-07-03 @layer:api @linked
  Scenario: A manager's temporary password expires after 72 hours and can be reissued
    Given a site manager holds a temporary password issued 72 hours ago
    When the manager signs in, refreshes a session or changes the password with it
    Then the request is refused
    And the SaaS admin site card reports the temporary password as expired
    When the SaaS admin renews the temporary password
    Then the manager can sign in with the new one and choose a password

  @SC-03-07-91 @layer:flutter @linked @edge @role_saas_admin
  Scenario: The renewed password explanation is shown in full on a phone
    Given a renewed manager password
    When the result screen is shown at 375px
    Then the whole explanation is readable
