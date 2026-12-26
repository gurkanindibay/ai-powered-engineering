@EPIC-11 @STORY-11-12
Feature: Meetings, quorum, votes and decisions book
  Meetings, quorum, votes and decisions book.

  @SC-11-12-01 @layer:backend @linked
  Scenario: Accepted budget item produces a numbered decision that approves the budget
    Given an assembly with quorum and a budget item
    When the assembly votes to accept it
    Then a numbered decision is recorded and approves the budget

  @SC-11-12-02 @layer:backend @linked
  Scenario: TM-1 Fiscal year records accountable managers and auditors with their dates
    Given managers and auditors served during a fiscal year
    When the accountable management for the year is requested
    Then each person's role and date range during that year are shown

  @SC-11-12-03 @layer:backend @linked
  Scenario: TM-2 Election dates determine role access
    Given an assembly record elects a manager and an auditor on a future date
    When that date begins
    Then their roles become active and the previous elected terms end without manual changes

  @SC-11-12-04 @layer:backend @linked
  Scenario: TM-3 Outgoing manager retains limited access until the year is locked
    Given a new manager has taken office and the outgoing manager's fiscal year is not locked
    Then the outgoing manager can read and close that year only
    When that fiscal year is locked
    Then the outgoing manager no longer has that year-close access

  @SC-11-12-05 @layer:backend @linked
  Scenario: TM-4 A newly elected auditor cannot sign the previous year's report
    Given an auditor served during a fiscal year and a different auditor was elected afterward
    When the newly elected auditor tries to sign the previous year's audit report
    Then the signature is refused
    And the auditor who served during that year can sign it

  @SC-11-12-06 @layer:backend @linked
  Scenario: TM-7 Re-election creates a new term and handover without changing access
    Given the assembly re-elects the current manager
    When the election takes effect
    Then a new term is created
    And the manager's access continues

  @SC-11-12-07 @layer:backend @linked
  Scenario: TM-10 Management remains in office when no valid assembly is held
    Given no valid assembly has elected replacement management
    When the assembly deadline passes
    Then the outgoing manager and auditor remain in office
    And the management terms overview warns that the assembly was not held

  @SC-11-12-08 @layer:backend @linked
  Scenario: TM-12 A two-year management term covers two separately audited fiscal years
    Given a qualifying site has a two-year management term in its management plan
    When the term covers two fiscal years
    Then each year is closed and audited separately and the assembly approves both

  @SC-11-12-09 @layer:backend @linked
  Scenario: TM-12 Management term defaults to one year
    Given a site has no management term setting
    Then its management term is one year

  @SC-11-12-10 @layer:backend @linked
  Scenario: TM-6 The year-end election hands the year over to the elected manager
    Given the assembly records an approved year with the election of a new manager
    When the decision is saved
    Then a year-end handover is recorded with the books on the election date
    And it names the manager who was in office as outgoing and the elected manager as incoming

  @SC-11-12-11 @layer:backend @linked
  Scenario: TM-6 The outgoing and incoming managers each acknowledge the handover
    Given a handover names an outgoing and an incoming manager
    When the outgoing manager acknowledges it
    Then the handover is still waiting for the incoming manager
    When the incoming manager acknowledges it
    Then the handover is acknowledged by both
    And repeating an acknowledgement changes nothing

  @SC-11-12-12 @layer:backend @linked
  Scenario: TM-6 Only the managers named on a handover can acknowledge it
    Given a handover names an outgoing and an incoming manager
    When anyone else tries to acknowledge it
    Then the acknowledgement is refused

  @SC-11-12-13 @layer:backend @linked
  Scenario: TM-6 The handover snapshot does not change after it is recorded
    Given a handover recorded while a unit owes dues
    When the unit pays afterwards
    Then the handover still shows the debt of the handover date

  @SC-11-12-14 @layer:backend @linked
  Scenario: TM-6 The outgoing manager keeps access to the handover until acknowledging it
    Given a manager was replaced and all years they served are locked
    Then the outgoing manager can open the handover and nothing else
    When the outgoing manager acknowledges it
    Then the outgoing manager no longer holds the manager role

  @SC-11-12-15 @layer:backend @linked
  Scenario: TM-6 An election of an auditor alone produces no handover
    Given an assembly elects an auditor and no manager
    When the election is recorded
    Then no handover is recorded

  @SC-11-12-16 @layer:backend @linked
  Scenario: TM-7 Re-electing the same manager still produces a handover
    Given the assembly re-elects the manager in office
    When the election is recorded
    Then a handover names the manager as outgoing and incoming
    And one acknowledgement covers both sides

  @SC-11-12-17 @layer:backend @linked
  Scenario: TM-8 A mid-term change records an interim handover and leaves the year open
    Given a manager resigns and an extraordinary assembly elects a successor
    When the election is recorded on its own
    Then an interim handover is recorded with the books on the change date
    And no fiscal year is closed

  @SC-11-12-18 @layer:backend @linked
  Scenario: TM-6 Advances in the handover are those of the election date
    Given the election is entered ten days after its date
    And a unit paid an advance before that date and another after it
    When the handover is recorded
    Then it lists only the advance paid before the election date

  @SC-11-12-19 @layer:backend @linked
  Scenario: TM-3 An outgoing manager reads only the handovers that name them
    Given the outgoing manager has not acknowledged and a later handover does not name them
    When the outgoing manager lists the handovers
    Then only the handover that names them is shown

  @SC-11-12-20 @layer:backend @linked
  Scenario: TM-4 An outgoing auditor cannot read the handovers
    Given an auditor has been replaced
    When the outgoing auditor lists the handovers
    Then the request is refused

  @SC-11-12-21 @layer:backend @linked
  Scenario: TM-6 A backdated election still gives the outgoing manager the full handover overlap
    Given a manager is replaced in an election dated earlier than today with a handover overlap
    When the election is recorded
    Then the outgoing manager's handover window ends handover_days after today rather than after the election date
    And both the outgoing and incoming managers retain active manager access during the overlap

  @SC-11-12-22 @layer:backend @linked
  Scenario: Expired management terms omit manager permissions from auth/me and login
    Given an outgoing manager whose handover overlap is completed early
    When the outgoing manager calls auth/me or signs in again
    Then manager permissions are omitted from the response while the incoming manager retains them

  @SC-11-12-24 @layer:backend @linked
  Scenario: Election options exclude synthetic people and superseded decisions
    Given a site has an election and synthetic person records
    When election options are requested
    Then candidates contain each account once and omit synthetic people
    And decisions superseded for both roles are omitted

  @SC-11-12-23 @layer:gui @linked @core @role_manager
  Scenario: Managers see the end date of a temporary handover
    Given an outgoing and incoming manager have an active handover overlap
    When a manager views the management dashboard or terms
    Then a temporary transition notice shows the date the outgoing manager access ends

  @SC-11-12-25 @layer:ui @linked
  Scenario: Manager casts a vote for an attendee
    Given a manager opens a meeting held with quorum
    When the manager records an attendee’s vote against an agenda item
    Then the vote is saved for that attendee and item

  # Pending: the browser suite needs a meeting with quorum and submitted votes.
  @SC-11-12-26 @layer:ui @pending
  Scenario: Browser users close an agenda item and read its decision in the decisions book
    Given a meeting has quorum and its agenda item has votes
    When the manager closes the vote with a decision text
    Then the numbered decision appears in the decisions book

  @SC-11-12-27 @layer:gui @linked @core @role_manager
  Scenario: Manager sets the term length and the assembly schedule and elects an auditor on the management terms page
    Given a recorded assembly decision and a site user who is eligible for election
    When the manager sets a two-year term, plans the assembly month with the plan article and records the election of an auditor
    Then the site stores the term length and schedule and the auditor term starts on the decision date

  @SC-11-12-28 @layer:gui @linked @core @role_manager
  Scenario: Manager elects a successor with a seven-day handover overlap on the management terms page
    Given a recorded assembly decision and an eligible successor
    When the manager records the election of the successor with a seven-day handover overlap
    Then the successor holds an open manager term and the outgoing managers' terms end after the overlap

  @SC-11-12-29 @layer:gui @linked @core @role_manager
  Scenario: The incoming manager completes the handover and ends the overlap early
    Given an election with a handover overlap where the incoming manager has re-entered the password
    When the incoming manager completes the handover on the management terms page
    Then the outgoing managers' terms no longer end on the overlap date and the successor keeps the open term

  @SC-11-12-30 @layer:backend @linked @edge @role_manager
  Scenario: Nothing is recorded before the meeting starts
    Given a meeting scheduled in the future
    When the manager records attendance, votes or closes a vote
    Then each is refused and no decision is written

  @SC-11-12-31 @layer:flutter @linked @core @role_auditor
  Scenario: A decision book entry can be read
    Given a decision recorded without voting for a fiscal year
    When it is opened from the decision book
    Then its text and fiscal year are shown without vote counts
