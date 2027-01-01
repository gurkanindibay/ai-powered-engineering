@EPIC-04 @STORY-04-03
Feature: Resident public self-registration submission API
  A prospective resident submits a registration through a valid invitation link.

  @SC-04-03-01 @layer:flutter @linked @core
  Scenario: Home owner submits online registration
    Given a valid site invitation link
    When the home owner fills "Kerem Yılmaz", "B Blok D:18", "kerem.yilmaz@gmail.com"
    And submits the form
    Then return 201 Created with status "PENDING"
    And assign a unique requestId

  @SC-04-03-02 @layer:gui @linked @core
  Scenario: Unauthenticated resident opens public site invitation link and submits registration
    Given an unauthenticated visitor opens "/join/begonya-sitesi?token=SP-INV-XXXX"
    When the visitor chooses an occupancy role, enters unit and contact details, and submits
    Then the registration is sent to the public submission endpoint without prior login
    And a pending approval confirmation screen with the request id is shown

  @SC-04-03-03 @layer:gui @linked @edge
  Scenario: Invalid or expired invite token displays an unusable link state
    Given a visitor opens a site or unit invitation link whose token is invalid or expired
    When the registration request is rejected for an invalid or expired token
    Then an invalid-link guidance card is shown instead of a generic error
    And the visitor can return to login or retry with another token

  @SC-04-03-06 @layer:backend @linked @edge
  Scenario: Persisted site invitation token is validated, counted and revocable
    Given a site manager has generated a 7-day site invitation link whose SHA-256 digest is stored with its site and expiry
    When a visitor submits a registration with a valid, an unknown, an expired or a revoked token
    Then only the valid token creates a pending registration and its use is counted
    And the unknown, expired and revoked tokens are rejected with HTTP 400 INVALID_INVITATION

  @SC-04-03-04 @layer:flutter @linked @edge
  Scenario: Self-registration form blocks invalid applicant or unit inputs client-side
    Given a visitor opens the public self-registration form
    When required fields, unit number, email, or phone fail validation
    Then field-level validation errors are displayed
    And no registration request is dispatched

  @SC-04-03-05 @layer:flutter @linked @core
  Scenario: Unauthenticated co-resident opens public unit invitation link and registers
    Given an unauthenticated visitor opens "/join/begonya-sitesi/units/d-14?token=SP-HANE-XXXX"
    When the co-resident selects a household relationship, enters contact details, and submits
    Then the registration is sent to the unit-resident registration endpoint without prior login
    And the unit-scoped registration confirmation and temporary password are shown

  @SC-04-03-07 @layer:backend @linked @edge
  Scenario: A site invitation requires an existing flat
    Given a valid site invitation and an existing flat 14 in "A Blok"
    When an applicant supplies an unknown block or flat number
    Then the application is refused and the invitation usage count stays unchanged

  @SC-04-03-08 @layer:backend @linked @edge
  Scenario: Repeated pending application for the same email and flat is refused
    Given a pending registration already exists for an email and flat at the site
    When the same email applies again for the same flat using a valid site invitation
    Then the repeated application is refused with HTTP 409 Conflict
    And the invitation usage count is not consumed

  @SC-04-03-09 @layer:flutter @linked @edge
  Scenario: A dead invitation link is reported when it is opened
    Given a visitor opens an invitation link whose token is no longer valid
    Then the invalid-link guidance card is shown before any field is filled in

  @SC-04-03-10 @layer:flutter @linked @core
  Scenario: The applicant form names the site and hides the invite code
    Given a visitor opens a valid invitation link for "Begonya Sitesi"
    Then the form shows the site name instead of the site slug
    And no invite code field is shown, unless the link carries no code

  @SC-04-03-11 @layer:backend @linked @edge
  Scenario: Checking an invitation does not consume it
    Given a live site or unit invitation
    When the link is checked before submission
    Then the site name, and the flat for a unit link, are returned
    And the invitation can still be used afterwards
    And a wrong token is rejected with HTTP 400 INVALID_INVITATION

  @SC-04-03-12 @layer:flutter @linked @edge
  Scenario: The optional floor field is readable on a phone
    Given the public self-registration form
    Then the floor field is labelled "Kat" with "İsteğe bağlı" below it

  @SC-04-03-13 @layer:flutter @linked
  Scenario: The waiting screen says who sends the outcome
    Given an applicant has submitted a registration
    When the waiting screen is shown
    Then it says the site manager sends the sign-in details or the rejection reason
    And it says to ask the manager about the status with the application number

  @SC-04-03-14 @layer:flutter @linked @role_applicant
  Scenario: Resubmitting a pending application explains its status
    Given the applicant has a pending application for the flat
    When the applicant submits the same application again
    Then the form explains that the application is waiting for approval
    And it does not instruct the applicant to sign in

  @SC-04-03-15 @layer:backend @linked @edge
  Scenario: A recorded person without a login can submit an application
    Given a manager has recorded a person for the site without opening a login
    When that person submits a valid site application with the same name and email
    Then the application is accepted for review
    And approval links the login to the existing person card

  @SC-04-03-16 @layer:backend @linked @edge
  Scenario: An existing tenant activates their own account
    Given a tenant without a login has an active occupancy for the flat
    When their valid application is approved
    Then the login is linked to the tenant's existing person card
    And the active occupancy remains unchanged

  @SC-04-03-17 @layer:backend @linked @edge
  Scenario: A person card with a different name requires correction
    Given an application email matches a recorded person with a different name
    When the manager approves without selecting a person
    Then approval explains that the person name does not match
    And no login or occupancy is created

  @SC-04-03-18 @layer:flutter @linked @edge @role_applicant
  Scenario: Registration field errors clear when corrected
    Given an applicant has submitted incomplete registration details
    When the applicant corrects a field
    Then that field's error clears while other invalid fields remain marked

  @SC-04-03-19 @layer:flutter @linked @edge @role_applicant
  Scenario: Registration roles are mutually exclusive radio choices
    Given an applicant opens a site registration
    When the applicant selects the resident role
    Then the owner role is unselected
    And both roles are exposed as radio choices
