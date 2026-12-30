@EPIC-02 @STORY-02-05
Feature: Site-wide announcement broadcasting
  The manager publishes announcements that reach the residents' feeds.

  @SC-02-05-01 @GUI-02-07 @layer:gui @linked @core @role_manager
  Scenario: Manager creates an announcement
    Given the Site Manager taps "Duyuru Yap"
    When entering title "Planlı Su Kesintisi" and details and publishing
    Then an ANNOUNCEMENT notification with that subject is stored

  # Verified in the browser by test_published_announcement_appears_on_the_resident_feed.
  @SC-02-05-02 @GUI-02-07 @layer:gui @linked @core @role_manager
  Scenario: Announcement appears on the resident feed
    Given the manager published "Planlı Su Kesintisi"
    When a resident opens the announcement feed
    Then the announcement is listed

  @SC-02-05-03 @layer:backend @linked @core @role_manager
  Scenario: Manager corrects a published announcement
    Given the manager published an announcement
    When the manager edits its text
    Then the announcement list shows the new text and the change is audited

  @SC-02-05-04 @layer:backend @linked @core @role_manager
  Scenario: Manager withdraws a published announcement
    Given the manager published an announcement
    When the manager withdraws it
    Then residents no longer see it and the record is kept and audited

  @SC-02-05-05 @layer:flutter @linked @edge @role_manager
  Scenario: Leaving an edited announcement asks before discarding
    Given a manager changes a published announcement
    When they press back
    Then the app asks before discarding the change

  @SC-02-05-06 @layer:backend @linked @edge @role_manager
  Scenario: An edited announcement carries the time of the change
    Given a published announcement
    When the manager edits it
    Then readers receive the edit time

  @SC-02-05-07 @layer:backend @linked @edge @role_manager
  Scenario: Saving an announcement without changes is not an edit
    Given a published announcement
    When the manager saves it with the same title and text
    Then readers receive no edit time

  @SC-02-05-08 @layer:flutter @linked @core @role_manager
  Scenario: The edit date of an announcement is shown in full
    Given an edited announcement on a 375 pixel wide screen
    When the resident opens the announcements
    Then the edit date is not truncated

  @SC-02-05-09 @layer:flutter @linked @edge @role_manager
  Scenario: Required announcement errors clear when fields are corrected
    Given the manager submits an empty announcement
    When the manager enters a title and announcement text
    Then the required errors disappear without another submission
