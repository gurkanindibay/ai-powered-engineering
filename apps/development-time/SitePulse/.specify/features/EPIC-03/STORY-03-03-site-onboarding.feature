@EPIC-03 @STORY-03-03
Feature: New site onboarding and tenant provisioning workflow
  A freshly signed site and its primary site admin are registered in one flow.

  @SC-03-03-01 @GUI-03-02 @layer:gui @linked @smoke @role_saas
  Scenario: SaaS Admin creates new site and provisions first Site Admin
    Given SaaS Admin fills onboarding form for "Palmiye Evleri Sitesi" (Kadıköy, İstanbul, 40 Daire, Pro Paket)
    And provides Primary Site Admin details ("Murat Yıldırım", "murat@palmiyesitesi.com", "0532 444 55 66")
    When submitting the registration
    Then a new site record is created with active status and unique slug "palmiye-evleri-sitesi"
    And a new user is created with role "SITE_MANAGER" bound to this site_id
    And the new site card appears in the SaaS admin portfolio list

  @SC-03-03-02 @layer:backend @linked @edge
  Scenario: House-type tariff reads stay current across backend instances
    Given two backend instances share the PostgreSQL database
    When instance A creates a house-type tariff
    Then instance B reads the committed tariff without reloading its process state

  @SC-03-03-03 @layer:api @linked @edge
  Scenario: Database-backed finance readers calculate with house-type tariffs
    Given a PostgreSQL-backed application state has no house-type tariff cache
    When it creates a budget using HOUSE_TYPE allocation and calculates collection analytics
    Then the budget shares and forecast use the site's persisted house-type tariffs

  @SC-03-03-04 @layer:flutter @linked @edge
  Scenario: Blank manager contacts are not invented
    Given a platform admin registers a site with only the site and manager names
    When the site is saved
    Then no phone number is stored for the manager
    And the form has announced the generated login before saving

  @SC-03-03-05 @layer:flutter @linked @edge
  Scenario: Turkish letters are kept readable in the generated login
    Given a site name with Turkish letters
    When the login is derived from it
    Then the letters are transliterated instead of dropped

  @SC-03-03-06 @layer:flutter @linked @edge @role_saas
  Scenario: A taken manager e-mail is marked once, on its field
    Given an account that already uses the manager's e-mail address
    When the platform admin saves a new site with that address
    Then the e-mail field says the account already exists
    And no second message is shown for the same refusal

  @SC-03-03-07 @layer:flutter @linked @core @role_saas
  Scenario: The one-time password screen says when the password expires
    Given a site has just been registered
    When its manager credentials are shown
    Then the screen states the temporary password's expiry date and time
    And the confirmation message does not repeat the word "sitesi" after the name

  @SC-03-03-08 @layer:backend @linked @edge @role_saas
  Scenario: Malformed manager email addresses are refused
    Given a platform administrator creates or edits a site
    When the manager email is "kotu@"
    Then the server refuses the change before saving any data

  @SC-03-03-09 @layer:backend @layer:flutter @linked @edge @role_saas
  Scenario: Manager email with consecutive local dots is refused
    Given a SaaS administrator is registering a site
    When the manager email contains consecutive dots before the at sign
    Then the form and server reject the email
