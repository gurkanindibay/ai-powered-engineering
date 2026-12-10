@EPIC-07 @STORY-07-17
Feature: Period reopen approvals and auditor precedence
  An assigned auditor approves period reopens; sole-manager self-approval requires step-up.

  @SC-07-17-01 @layer:backend @linked @role_auditor
  Scenario: RL-2 auditor views reopen requests only for the assigned site
    Given a site has a pending billing period reopen request
    When its auditor lists reopen requests
    Then the request is visible to the auditor
    And an auditor for another site cannot see the request
    And a resident cannot list reopen requests

  @SC-07-17-02 @layer:backend @linked @role_auditor
  Scenario: T5 only the auditor approves a reopen when an auditor is assigned
    Given a site has an auditor and a pending reopen request
    When the requesting manager tries to approve the request
    Then the manager is forbidden
    And the auditor can approve the request

  @SC-07-17-03 @layer:backend @linked @role_manager
  Scenario: SM-5 sole manager self-approval requires step-up
    Given a site has one manager and no auditor or accountant
    And the manager has requested a reopen
    When the manager approves without recent password verification
    Then the approval is forbidden
    And the manager can approve after recent password verification

  @SC-07-17-04 @layer:backend @linked @role_manager
  Scenario: RC-8 a locked fiscal year refuses a reopen request
    Given a closed billing period belongs to a locked fiscal year
    When the manager requests a reopen
    Then the request is refused
    And no reopen request is created

  @SC-07-17-05 @layer:backend @linked @role_manager
  Scenario: RO-2 only one reopen request is pending per site
    Given a site already has a pending reopen request
    When a manager requests a different closed period
    Then the second request is refused
    And the original request remains pending

  # Pending: accountant roles and site assignments are tracked by issue 998.
  @SC-07-17-06 @layer:backend @pending @role_manager
  Scenario: EC-17 accountant requests and manager approves with step-up
    Given a site has one manager, an accountant and no auditor
    When the accountant requests a reopen
    Then the manager can approve after recent password verification
    And the manager cannot approve their own reopen request

  # Pending: unit statements and changed-unit identification are tracked by issue 1004.
  @SC-07-17-07 @layer:flutter @pending @role_manager
  Scenario: RO-7 reopen request previews affected statements
    Given a reopen would change previously sent unit statements
    When the manager prepares a reopen request
    Then the affected units are displayed
    And the manager is warned when the site threshold is exceeded
