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

  @SC-07-19-11 @layer:backend @linked @core @role_accountant
  Scenario: A reopened month is offered for closing again
    Given a reopened month that is the oldest open month
    When the accountant opens the site board
    Then the month can be closed again

  @SC-07-19-12 @layer:backend @linked @core @role_accountant
  Scenario: The accountant withdraws their own reopen request
    Given the accountant has asked to reopen a closed month
    When the accountant withdraws the request
    Then the request is stored as withdrawn

  @SC-07-19-13 @layer:flutter @linked @edge @role_accountant
  Scenario: A waiting reopen request is shown instead of the request button
    Given a closed month with a pending reopen request by the accountant
    When the accountant opens the month
    Then the reason and a withdraw action are shown and no second request is offered

  @SC-07-19-14 @layer:backend @linked @edge @role_manager
  Scenario: Rejecting a reopen request needs a reason
    Given a pending reopen request by one manager
    When another manager rejects it without and then with a reason
    Then the empty rejection is refused and the list keeps the decision, the reason and the requester name and role

  @SC-07-19-15 @layer:flutter @linked @edge @role_manager
  Scenario: The approver sees who asked, what reopens and past decisions
    Given a pending request and a rejected one on the requests tab
    When the approver rejects the pending request
    Then the card shows the requester and the impact, a reason is asked and the decided request stays listed

  @SC-07-19-16 @layer:flutter @linked @edge @role_accountant
  Scenario: The requester sees a rejection on the closed month
    Given a reopen request for a closed month was rejected with a reason
    When the accountant opens the month
    Then the rejection and its reason are shown above the request button

  @SC-07-19-17 @layer:flutter @linked @edge @role_accountant
  Scenario: The closed month shows the latest reopen decision
    Given two rejected reopen requests decided out of request order
    When the accountant opens the month
    Then the reason of the decision made last is shown

  @SC-07-19-18 @layer:flutter @linked @edge @role_accountant
  Scenario: The reopen reason explains its minimum length while typing
    Given an accountant opens the reopen request form
    When the accountant types a reason shorter than twenty characters
    Then the form shows the character count and a field error
    And the error clears when the trimmed reason reaches twenty characters
