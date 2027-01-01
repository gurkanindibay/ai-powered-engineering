@EPIC-04 @STORY-04-04
Feature: Site manager real-time approval queue
  The manager sees pending applications with a counter badge.

  @SC-04-04-01 @GUI-04-02 @layer:gui @linked @smoke @role_manager
  Scenario: Site manager views pending applications
    Given 2 pending registration requests
    When the site manager views the dashboard
    Then the header badge displays "2 Bekliyor"
    And applicant cards display block, unit, contact info, and submission age

  @SC-04-04-02 @layer:flutter @linked @edge
  Scenario: Pending queue cards warn about duplicate, missing, and occupied flats
    Given pending registration requests for a duplicate application, a missing flat, and an occupied flat
    When the site manager views the approval queue
    Then the duplicate card warns that another pending application exists for that email and flat
    And the missing-flat card warns that the flat does not exist at the site
    And the occupied-flat card warns that a resident is already registered and names them

  @SC-04-04-06 @layer:flutter @linked @edge @role_manager
  Scenario: Queue cards show the submission age
    Given an application submitted 3 hours ago
    When the site manager views the approval queue
    Then its card reads "3 saat önce" instead of a raw timestamp

  @SC-04-04-03 @layer:flutter @linked @role_manager
  Scenario: Returning to the manager home tab reloads the queue
    Given the site manager left the home tab while the queue was empty
    And an application was submitted in the meantime
    When the site manager returns to the home tab
    Then the queue and its badge show the new application

  @SC-04-04-04 @layer:flutter @linked @role_manager
  Scenario: Closing a page over the manager home reloads the queue
    Given a page covers the manager home
    And an application was submitted in the meantime
    When the page is closed
    Then the queue shows the new application

  @SC-04-04-05 @layer:flutter @linked @role_manager
  Scenario: Returning to the app reloads the queue
    Given the site manager switched away from the app on the home tab
    And an application was submitted in the meantime
    When the site manager returns to the app
    Then the queue shows the new application

  @SC-04-04-07 @layer:flutter @linked
  Scenario: An owner application for an owned flat is not offered for approval
    Given a pending owner application for a flat that already has an owner
    When the manager looks at the approval queue
    Then the card points to the title transfer and offers only rejection

  @SC-04-04-08 @layer:flutter @linked @edge @role_manager
  Scenario: A flat known only by its owner is not reported as occupied
    Given a tenant application for a flat whose only registered party is the owner
    When the site manager views the approval queue
    Then the card says the flat has a registered owner
    And it does not say a resident is already registered

  @SC-04-04-09 @layer:api @linked @core @role_manager
  Scenario: Decided applications stay readable with who decided and why
    Given an application the Site Manager rejected with a reason
    When the Site Manager opens the application history
    Then it lists the decision, the date, the decider and the stored reason
    And it carries no contact details

  # Pending: no widget or GUI test drives this screen path yet.
  @SC-04-04-10 @layer:flutter @pending @role_manager
  Scenario: A waiting applicant is visible at the top of the manager home
    Given pending registration requests
    When the Site Manager opens the dashboard
    Then a banner near the top states how many applications wait
    And the queue names each flat as "A Blok D:4" whatever the applicant typed

  @SC-04-04-11 @layer:flutter @linked @core @role_manager
  Scenario: The application warning says what approval will change
    Given a tenant application for a flat with a registered owner
    When the manager reads the application warning
    Then it says the person will be recorded as the tenant and the owner stays

  @SC-04-04-12 @layer:flutter @linked @core @role_manager
  Scenario: An application for a flat with a resident says approval grants a login
    Given an application for a flat with a registered resident
    When the manager reads the application warning
    Then it says approval gives this person a login account
