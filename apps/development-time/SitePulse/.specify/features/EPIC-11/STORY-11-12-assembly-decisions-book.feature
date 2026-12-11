@EPIC-11 @STORY-11-12
Feature: Meetings, quorum, votes and decisions book
  Meetings, quorum, votes and decisions book.

  @SC-11-12-01 @layer:backend @linked
  Scenario: Accepted budget item produces a numbered decision that approves the budget
    Given an assembly with quorum and a budget item
    When the assembly votes to accept it
    Then a numbered decision is recorded and approves the budget

  # Pending: management term behavior and automated coverage are tracked in issue #1007.
  @SC-11-12-02 @layer:backend @pending
  Scenario: TM-1 Fiscal year records accountable managers and auditors with their dates
    Given managers and auditors served during a fiscal year
    When the accountable management for the year is requested
    Then each person's role and date range during that year are shown

  # Pending: management term behavior and automated coverage are tracked in issue #1007.
  @SC-11-12-03 @layer:backend @pending
  Scenario: TM-2 Election dates determine role access
    Given an assembly record elects a manager and an auditor on a future date
    When that date begins
    Then their roles become active and the previous elected terms end without manual changes

  # Pending: management term behavior and automated coverage are tracked in issue #1007.
  @SC-11-12-04 @layer:backend @pending
  Scenario: TM-3 Outgoing manager retains limited access until the year is locked
    Given a new manager has taken office and the outgoing manager's fiscal year is not locked
    Then the outgoing manager can read and close that year only
    When that fiscal year is locked
    Then the outgoing manager no longer has that year-close access

  # Pending: management term behavior and automated coverage are tracked in issue #1007.
  @SC-11-12-05 @layer:backend @pending
  Scenario: TM-4 A newly elected auditor cannot sign the previous year's report
    Given an auditor served during a fiscal year and a different auditor was elected afterward
    When the newly elected auditor tries to sign the previous year's audit report
    Then the signature is refused
    And the auditor who served during that year can sign it

  # Pending: management term behavior and automated coverage are tracked in issue #1007.
  @SC-11-12-06 @layer:backend @pending
  Scenario: TM-7 Re-election creates a new term and handover without changing access
    Given the assembly re-elects the current manager
    When the election takes effect
    Then a new term and handover pack are created
    And the manager's access continues

  # Pending: management term behavior and automated coverage are tracked in issue #1007.
  @SC-11-12-07 @layer:backend @pending
  Scenario: TM-10 Management remains in office when no valid assembly is held
    Given no valid assembly has elected replacement management
    When the assembly deadline passes
    Then the outgoing manager and auditor remain in office
    And they see a daily warning that the assembly was not held

  # Pending: management term behavior and automated coverage are tracked in issue #1007.
  @SC-11-12-08 @layer:backend @pending
  Scenario: TM-12 A two-year management term covers two separately audited fiscal years
    Given a qualifying site has a two-year management term in its management plan
    When the term covers two fiscal years
    Then each year is closed and audited separately and the assembly approves both

  # Pending: management term behavior and automated coverage are tracked in issue #1007.
  @SC-11-12-09 @layer:backend @pending
  Scenario: TM-12 Management term defaults to one year
    Given a site has no management term setting
    Then its management term is one year
