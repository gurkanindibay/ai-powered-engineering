@EPIC-07 @STORY-07-19
Feature: Period reopen approvals and auditor precedence
  An assigned auditor approves period reopens; sole-manager self-approval requires step-up.

  @SC-07-19-01 @layer:backend @linked @role_auditor
  Scenario: RL-2 auditor views reopen requests only for the assigned site
    Given a site has a pending billing period reopen request
    When its auditor lists reopen requests
    Then the request is visible to the auditor
    And an auditor for another site cannot see the request
    And a resident cannot list reopen requests

  @SC-07-19-02 @layer:backend @linked @role_auditor
  Scenario: T5 only the auditor approves a reopen when an auditor is assigned
    Given a site has an auditor and a pending reopen request
    When the requesting manager tries to approve the request
    Then the manager is forbidden
    And the auditor can approve the request

  @SC-07-19-03 @layer:backend @linked @role_manager
  Scenario: SM-5 sole manager self-approval requires step-up
    Given a site has one manager and no auditor or accountant
    And the manager has requested a reopen
    When the manager approves without recent password verification
    Then the approval is forbidden with code STEP_UP_REQUIRED
    And the manager can approve after recent password verification

  @SC-07-19-04 @layer:backend @linked @role_manager
  Scenario: RC-8 a locked fiscal year refuses a reopen request
    Given a closed billing period belongs to a locked fiscal year
    When the manager requests a reopen
    Then the request is refused
    And no reopen request is created

  @SC-07-19-05 @layer:backend @linked @role_manager
  Scenario: RO-2 only one reopen request is pending per site
    Given a site already has a pending reopen request
    When a manager requests a different closed period
    Then the second request is refused
    And the original request remains pending

  @SC-07-19-06 @layer:backend @linked @role_manager
  Scenario: EC-17 accountant requests and manager approves with step-up
    Given a site has one manager, an accountant and no auditor
    When the accountant requests a reopen
    Then the manager can approve after recent password verification
    And the manager cannot approve their own reopen request

  @SC-07-19-07 @layer:flutter @linked @role_manager
  Scenario: RO-7 reopen request previews affected statements
    Given a reopen would change previously sent unit statements
    When the manager prepares a reopen request
    Then the affected units are displayed
    And the manager is warned when the site threshold is exceeded
    And a written reason is required and a prior-period adjustment is suggested
    And the request can still be sent

  @SC-07-19-08 @layer:flutter @linked @role_manager
  Scenario: RO-1 RC-7 a month and its later closed months are requested together
    Given November and December are closed
    When the manager requests the reopen of November
    Then the form offers one request for November and December
    And approving that request reopens both months

  @SC-07-19-09 @layer:gui @linked @core @role_manager
  Scenario: In the browser, a manager files a reopen request for a closed month from the period page
    Given a closed billing period on the period management page
    When the manager presses the reopen action and sends a reason of at least twenty characters
    Then a pending request with that reason is stored and the month stays closed

  @SC-07-19-10 @layer:gui @linked @edge @role_manager
  Scenario: In the browser, a reopen reason that is too short is not sent
    Given a closed billing period on the period management page
    When the manager sends a reason shorter than twenty characters
    Then the form shows the length message and no request is stored

  @SC-07-19-11 @layer:flutter @linked @core @role_auditor
  Scenario: Auditor opens Talepler to approve or reject pending reopen requests without manager-only queues
    Given an auditor viewing the finance hub with a pending period reopen request
    When the auditor opens the Talepler tab
    Then only period reopen requests are fetched without virman or dispute queues
    And the auditor can approve or reject the pending request

  @SC-07-19-12 @layer:flutter @linked @core @role_manager
  Scenario: Requester sees Geri çek instead of approve or reject on their own pending reopen request
    Given a manager who filed a pending period reopen request
    When the requester views the Talepler tab
    Then the requester label omits raw user id prefixes and the status is shown in Turkish
    And approve and reject actions are hidden while Geri çek withdraws the request
