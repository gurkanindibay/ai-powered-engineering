@EPIC-07 @STORY-07-23
Feature: Site mode
  A site is run in simple or standard mode. The mode changes defaults and what is shown,
  never a lock, a check result, a correction path or a year transition.

  @SC-07-23-01 @layer:backend @linked @core @role_manager
  Scenario: SM-1 A site with no accountant is in simple mode
    Given no accountant is assigned to the site
    Then the site is in simple mode
    And automatic close is on

  @SC-07-23-02 @layer:backend @linked @core @role_manager
  Scenario: SM-1 Assigning or removing the accountant switches the mode
    When an accountant is assigned to the site
    Then the site is in standard mode
    When the accountant is removed
    Then the site is in simple mode again

  @SC-07-23-03 @layer:backend @linked @edge @role_manager
  Scenario: SM-1 A manual switch stands until the accountant changes
    When the manager switches the mode by hand
    Then the chosen mode stays
    And it changes again only when the site gains or loses its accountant

  @SC-07-23-04 @layer:backend @linked @edge @role_manager
  Scenario: PM-1 Only the manager switches the mode
    When an accountant or an owner asks to switch the mode
    Then the request is refused

  @SC-07-23-05 @layer:backend @linked @edge @role_manager
  Scenario: SM-2 Switching the mode changes no check result
    Given a month with a waiting expense and an open dispute
    When the mode is switched
    Then every close check has the same result as before

  @SC-07-23-06 @layer:backend @linked @core @role_manager
  Scenario: SM-3 A simple-mode auto-close accepts C7 and C8 with the system reason
    Given a simple-mode month with an expense waiting for approval
    When the auto-close day arrives
    Then the month is closed
    And the closing pack prints the system reason

  @SC-07-23-07 @layer:backend @linked @edge @role_manager
  Scenario: SM-3 An open dispute still stops a simple-mode auto-close
    Given a simple-mode month with an open dispute
    When the auto-close day arrives
    Then the month stays open

  @SC-07-23-08 @layer:backend @linked @edge @role_manager
  Scenario: SM-3 A standard-mode auto-close accepts no warning
    Given a standard-mode month with an expense waiting for approval and automatic close on
    When the auto-close day arrives
    Then the month stays open

  @SC-07-23-09 @layer:backend @linked @edge @role_manager
  Scenario: SM-3 A saved close policy outlives the simple-mode default
    Given the manager has turned automatic close off in simple mode
    When the auto-close day arrives
    Then the month stays open

  @SC-07-23-10 @layer:backend @linked @core @role_manager
  Scenario: FB-1 A simple-mode manager has no period task before the auto-close date
    Given a simple-mode site with automatic close on
    Then the manager has no period task until the auto-close date passes
    And a month still open after that date asks for the manager

  @SC-07-23-11 @layer:backend @linked @edge @role_manager
  Scenario: SM-1 Every switch is written to the audit log
    When the mode changes
    Then one SITE_MODE_CHANGED event names who changed it and from and to which mode

  @SC-07-23-12 @layer:flutter @linked @core @role_manager
  Scenario: SM-4 A simple-mode close wizard lists only failing and warning checks
    Given a simple-mode site
    When the manager opens the close wizard
    Then only the failing and warning checks are listed
    And the passed checks are one line

  @SC-07-23-13 @layer:flutter @linked @edge @role_manager
  Scenario: SM-4 A standard-mode close wizard keeps passed checks collapsed
    Given a standard-mode site
    When the close wizard opens
    Then the passed checks are collapsed
    And can be expanded

  @SC-07-23-14 @layer:flutter @linked @core @role_manager
  Scenario: FB-1 A simple-mode dashboard shows the year, not a period task
    Given a simple-mode site whose auto-close date has not passed
    When the manager opens the dashboard
    Then the year card with its twelve months is shown
    And no close card asks for an action

  @SC-07-23-15 @layer:flutter @linked @core @role_manager
  Scenario: PM-1 The manager switches the mode on the period page
    When the manager picks the other mode
    Then the page follows the new mode

  @SC-07-23-16 @layer:gui @linked @core @role_manager @GUI-07-17
  Scenario: SM-4 Switching to standard mode removes the year card from the dashboard
    Given a manager of a site with no accountant sees the year card
    When the manager picks standard mode on the period page
    Then the dashboard no longer shows the year card
    And the fiscal year status strip with a link to period management stays
    And the switch is in the audit log

  @SC-07-23-17 @layer:backend @linked @edge @role_manager
  Scenario: The site reports an overdue automatic closure waiting for the reminder
    Given an enabled automatic close is due and the previous month is still open
    When fewer than three days have elapsed since the closing reminder was sent
    Then the site reports that the reminder wait is still preventing automatic closure

  @SC-07-23-18 @layer:flutter @linked @core @role_manager
  Scenario: The period page explains why a scheduled automatic closure did not happen
    Given an enabled automatic close is waiting for the required reminder
    When the manager opens the period page
    Then the page explains the reminder wait
    And the manager can open the closing checklist from the notice
