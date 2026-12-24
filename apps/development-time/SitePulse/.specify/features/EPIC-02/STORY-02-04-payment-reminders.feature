@EPIC-02 @STORY-02-04
Feature: Targeted payment reminder and resident direct messaging
  The manager reminds overdue residents from the payment tracking view.

  @SC-02-04-01 @GUI-02-06 @layer:gui @linked @core @role_manager
  Scenario: Reminder action is offered for overdue flats
    Given an overdue flat A Blok D:14 in the manager ledger
    When the manager opens the aging segment
    Then a reminder button is shown

  @SC-02-04-02 @layer:backend @linked @core @role_manager
  Scenario: Send reminder to overdue resident
    Given an overdue flat A Blok D:14 in the manager ledger
    When the reminder is delivered through the configured notification gateway
    Then the gateway receives the message once and a gateway failure is logged as FAILED

  @SC-02-04-03 @layer:backend @linked @core @role_manager
  Scenario: NT-1 Period and fiscal-year notification tables map every event to its exact target roles
    Given all 14 period and fiscal-year notification events across both tables
    When the expected roles for each event are queried
    Then every row of both tables maps to the exact listed roles

  @SC-02-04-04 @layer:backend @linked @core @role_manager
  Scenario: T2 NT-2 Initial period close sends monthly per-unit statements to each debtor and KMK 22 overdue notice to rented-unit owner
    Given an open billing period with owner and tenant liabilities including an overdue tenant debt
    When the period is closed for the first time
    Then the auditor receives a review notice and the closer receives a confirmation
    And each debtor receives their own statement while the rented-unit owner receives only a short KMK 22 overdue notice

  @SC-02-04-05 @layer:backend @linked @core @role_manager
  Scenario: T6 Re-closing a reopened period sends revised statements only for units whose snapshot figures changed
    Given a closed period reopened and re-closed after modifying only one unit
    When snapshot v2 is created
    Then revised statements are sent only to the changed unit and not to unchanged units

  @SC-02-04-06 @layer:backend @linked @core @role_manager
  Scenario: NT-1 Reopen request, approval, and fiscal year reopen Y5 notify the exact listed roles
    Given a closed period in a closed fiscal year
    When a reopen is requested and approved
    Then reopen request, approval, and Y5 fiscal-year reopen notifications are dispatched to the listed roles

  # Pending: Fiscal year Y2-Y4/Y6, finding-raised, and year-end pack endpoints are not implemented yet
  @SC-02-04-07 @pending @layer:backend @core @role_manager
  Scenario: NT-1 Remaining fiscal year and audit finding notifications Y2-Y4, Y6, finding raised, year-end pack ready
    Given fiscal-year close, audit, lock, assembly rejection, finding raised, and year-end pack transitions
    When those transitions are triggered
    Then each transition dispatches its NT-1 notification to the listed roles

  @SC-02-04-08 @layer:backend @linked @core @role_manager
  Scenario: CL-6 Three-day and daily overdue close reminders go to the closer
    Given a site with an assigned accountant and an open prior billing period
    When the scheduler runs 3 days before the close day and again after the close day passes
    Then the 3-day reminder and daily overdue reminders are sent to the assigned accountant as closer

  @SC-02-04-09 @layer:backend @linked @core @role_manager
  Scenario: RO-4 EC-14 Reopened month waiting for re-close sends a daily reminder to the closer
    Given a site with a reopened billing period
    When the scheduler runs on consecutive days
    Then the closer receives one reminder per day until the month is re-closed

  @SC-02-04-10 @layer:backend @linked @core @role_manager
  Scenario: Auto-close failure notice lists the failing checks
    Given a site whose previous month has a blocking close check on auto-close day
    When the automatic close fails
    Then the AutoCloseFailed notification body lists the failing check IDs and messages

  @SC-02-04-11 @GUI-02-06 @layer:flutter @linked @core @role_manager
  Scenario: Debt aging single and batch reminders call the real reminder endpoint
    Given the debt aging report lists overdue units
    When the manager confirms a single or a batch payment reminder
    Then each reminder is sent through the collections reminder endpoint and the delivery outcome is shown
    And a failure is reported as an error instead of a success confirmation

  @SC-02-04-12 @layer:flutter @linked @core @role_manager
  Scenario: Overdue rows offer a reminder action and batch confirmation lists recipients, amounts, and channel
    Given overdue flats exist in the dues list and the debt aging report
    When the manager views the overdue list or opens the batch reminder confirmation
    Then each overdue row offers a reminder action while paid or non-overdue rows do not
    And the batch confirmation lists every flat, its outstanding amount, total, and the E-posta channel

  @SC-02-04-13 @layer:flutter @linked @core @role_manager
  Scenario: The 1-30 day aging bucket names e-mail as the reminder channel
    Given the debt aging report lists units overdue for up to 30 days
    When the manager views the aging summary
    Then the 1-30 day bucket names an e-mail reminder and does not mention SMS

  @SC-02-04-14 @layer:backend @linked @core @role_manager
  Scenario: A debt notice goes to the flat's own debtor
    Given account and person numbers differ for the residents of a site
    When a reminder is addressed to the tenant of a flat
    Then it names that tenant and only that tenant can read it

  @SC-02-04-15 @layer:flutter @linked @core @role_manager
  Scenario: A dues row reminder is addressed to the role that owes the debt
    Given a flat whose overdue debt belongs to its tenant
    When the manager confirms the reminder on the flat's row
    Then the reminder is sent for the tenant, not the owner

  @SC-02-04-16 @layer:flutter @linked @core @role_manager
  Scenario: A flat with only older-month debt can be reminded and collected
    Given a flat that owes nothing for the selected month but has debt from earlier months
    When the manager views the overdue list
    Then the flat offers both the reminder and the collection actions
    And its status does not show it as paid
