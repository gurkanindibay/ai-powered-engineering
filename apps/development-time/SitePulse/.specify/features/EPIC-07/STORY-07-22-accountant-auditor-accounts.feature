@EPIC-07 @STORY-07-22
Feature: Accountant and auditor accounts
  A site manager gives an accountant or an auditor access to the site, and can take it away.

  @SC-07-22-01 @layer:backend @linked @core @role_manager
  Scenario: RL-7 A manager invites an auditor who activates and signs in
    Given no account exists for the e-mail address
    When the manager invites it as auditor
    Then the person sets a password through the single-use link
    And signs in as the auditor of that site

  @SC-07-22-02 @layer:backend @linked @core @role_manager
  Scenario: RL-4 An accountant reads a site only after the agreement is recorded
    Given an accountant is invited without a data processing agreement
    Then the accountant has no access to the site
    When the manager records the agreement
    Then the accountant reads the site

  @SC-07-22-03 @layer:backend @linked @core @role_manager
  Scenario: RL-1 An existing accountant invited to a second site sees both
    Given an accountant already works for one site
    When a second site invites the same address
    Then the same account lists both sites on its board
    And the answer to the invitation is the same as for a new address

  @SC-07-22-04 @layer:backend @linked @core @role_manager
  Scenario: RL-8 An owner chosen as auditor switches between the two roles
    Given an owner of the site
    When the manager invites the owner as auditor
    Then the owner keeps one account that holds both roles
    And switches between them without signing in again

  @SC-07-22-05 @layer:backend @linked @edge @role_manager
  Scenario: RL-9 A manager cannot be the auditor of the same site
    When a manager of the site is invited as its auditor
    Then the invitation is refused

  @SC-07-22-06 @layer:backend @linked @edge @role_manager
  Scenario: RL-7 A removed auditor loses the site at once
    Given a signed-in auditor
    When the manager removes the auditor
    Then the open session is refused
    And the auditor cannot sign in to the site again

  @SC-07-22-07 @layer:backend @linked @edge @role_manager
  Scenario: RL-7 PM-1 Only the site's manager manages these accounts
    Then an owner is refused
    And a manager of another site is refused
    And a manager cannot invite any other role

  @SC-07-22-08 @layer:gui @linked @core @role_manager
  Scenario: RL-8 An owner invited as auditor switches role in the app
    Given the manager invites an owner as auditor from the app
    When the owner signs in and picks the auditor role
    Then the auditor desk opens in the same session
    And switching back shows the owner's flat
    And removing the auditor ends that access at once

  @SC-07-22-09 @layer:backend @linked @role_auditor
  Scenario: An owner chosen as auditor has the auditor's precedence over reopens
    Given an owner of the site also holds the auditor role
    And the manager has requested a period reopen
    When the manager tries to approve the request
    Then the manager is forbidden
    And the owner can approve it in the auditor profile

  @SC-07-22-10 @layer:backend @linked @edge @role_manager
  Scenario: A wrong verification password does not end the manager's session
    Given a signed-in manager is inviting an accountant or auditor
    When the manager enters an incorrect verification password
    Then the verification is rejected without ending the session
    And the manager can verify with the correct password

  @SC-07-22-11 @layer:flutter @linked @edge @role_manager
  Scenario: The agreement date starts from the site date
    Given the device date is ahead of the site date
    When the manager records a data processing agreement
    Then the signing date defaults to the site date
