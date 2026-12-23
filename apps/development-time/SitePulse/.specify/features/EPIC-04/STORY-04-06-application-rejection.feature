@EPIC-04 @STORY-04-06
Feature: Application rejection
  The manager rejects an unverified registration request.

  @SC-04-06-01 @GUI-04-04 @layer:gui @linked @core @role_manager
  Scenario: Reject unverified registration
    Given a pending application with unverified tenant claims
    When Site Manager clicks "Reddet"
    Then the application status transitions to "REJECTED"
    And the item is removed from the active approval queue

  @SC-04-06-02 @GUI-04-04 @layer:gui @linked @core @role_manager
  Scenario: Rejection captures and persists the manager's reason
    Given a pending application in the approval queue
    When Site Manager clicks "Reddet" and enters a reason
    Then the reason is sent with the rejection and persisted with the REJECTED application
    And the reason is optional so the rejection can also be confirmed without one

  @SC-04-06-03 @layer:flutter @linked @core @role_manager
  Scenario: Rejecting an application is confirmed
    Given a pending application in the approval queue
    When the manager rejects it
    Then "Başvuru reddedildi." is shown
