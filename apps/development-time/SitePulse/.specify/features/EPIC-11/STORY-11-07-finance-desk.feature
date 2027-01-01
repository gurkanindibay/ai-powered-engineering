@EPIC-11 @STORY-11-07
Feature: Vendors, invoices, ledger and yearly account report
  Vendors, invoices, ledger and yearly account report.

  @SC-11-07-01 @layer:backend @linked
  Scenario: Expense approval needs four eyes and the auditor threshold
    Given an expense entered by a manager
    When it is approved
    Then a second person is required and the auditor threshold applies

  @SC-11-07-02 @layer:backend @linked
  Scenario: Trial balance balances and receivables equal open dues
    Given a derived ledger
    When the trial balance is computed
    Then debits equal credits and receivables equal the open dues

  @SC-11-07-03 @layer:api @linked
  Scenario: Finance desk works over HTTP
    Given a running backend
    When the finance desk API check runs
    Then the ledger, dunning, analytics, four-eyes and isolation checks pass

  @SC-11-07-04 @layer:flutter @linked
  Scenario: Record an expense invoice and configure its approval limit
    Given a manager is using the Finance Hub
    When the manager adds a vendor, records an invoice and updates the approval limit
    Then the invoice and approval policy are submitted with exact decimal amounts

  @SC-11-07-05 @layer:flutter @linked
  Scenario: Post a journal entry and review budget and reserve reports
    Given a manager opens the ledger
    When the manager balances a new journal entry and opens the annual reports
    Then the entry is listed and the budget and reserve data is displayed

  @SC-11-07-06 @layer:gui @linked @core @role_manager
  Scenario: In the browser, the manager pays the open amount of an approved invoice
    Given an expense invoice recorded by the manager and approved by a second manager
    When the manager presses pay on the finance desk
    Then the invoice shows as paid, one payment of the full total is stored and the trial balance stays balanced

  @SC-11-07-07 @layer:flutter @linked @core @role_accountant
  Scenario: The accountant sees daily queues on the finance desk
    Then unmatched bank lines, overdue flats and the payments are listed

  @SC-11-07-90 @layer:flutter @linked
  Scenario: The manager reaches the transfer approval queues from the finance desk
    Given a manager opens the finance desk requests
    Then the seller-pays and exit-advance approval queues can be opened

  @SC-11-07-91 @layer:flutter @linked
  Scenario: A cancelled payment and its reversal are marked in the payment lists
    Given a manual collection that has been cancelled
    Then the original payment reads "İptal edildi"
    And the reversal reads "İptal (iade) kaydı" with a negative amount

  @SC-11-07-08 @layer:backend @linked @core @role_auditor
  Scenario: The auditor cannot be the only approver of an invoice within the manager limit
    Given a site with a second manager and a pending invoice within the manager limit
    When the auditor tries to approve it
    Then the approval is refused and the other manager can approve it
    And on a site whose only manager recorded the invoice the auditor may approve it
    And on a site with no active manager the auditor may approve it

  @SC-11-07-09 @layer:flutter @linked @core @role_auditor
  Scenario: The auditor's desk hides approval where the auditor may not sign
    Given pending invoices within and beyond the auditor's approval
    When the auditor opens the finance desk
    Then approve is offered only for invoices the auditor may sign

  @SC-11-07-92 @layer:flutter @linked @core @role_manager
  Scenario: Trial balance amounts stay on one line on phones
    Given the screen is 375 pixels wide
    When the manager opens the ledger
    Then each account lists debit, credit and balance on separate unbroken lines

  @SC-11-07-93 @layer:flutter @linked
  Scenario: A waiver or write-off card names the debt and both decisions are confirmed
    Given pending and decided waiver requests in the Finance Desk
    When a second person opens the list
    Then each card shows the flat, debtor, month and the debt before and after
    And approval is confirmed, rejection records a reason and decisions stay as history

  @SC-11-07-94 @layer:flutter @linked
  Scenario: A waiver card offers no approval on the own request
    Given the caller's own pending delay-fee waiver
    When the card is shown
    Then it has a reject button and no approve button
    And it says that fee accrued after the request stays open

  @SC-11-07-95 @layer:flutter @linked @core @role_accountant @role_auditor
  Scenario: A receipt can be checked and handed over from the finance desk
    When the accountant or auditor opens a receipt imported from a bank statement
    Then its date, flat, channel, covered months, statement line and PDF are shown

  @SC-11-07-96 @layer:flutter @linked @core @role_accountant
  Scenario: The finance desk summarises its queues and lists each payment once
    When the accountant opens the finance desk
    Then the exception, overdue and today's payment totals are at the top
    And each payment appears once, today's apart from older ones

  @SC-11-07-97 @layer:flutter @linked @core @role_accountant
  Scenario: The accountant opens an overdue flat
    When the accountant picks a flat in the overdue list
    Then its debts by month and visible contacts are shown

  @SC-11-07-98 @layer:backend @linked
  Scenario: A liability's late fee for one day is one journal row
    Given a liability whose fee for one day has several parts
    When the journal is listed
    Then they read as one row with its own id

  @SC-11-07-99 @layer:flutter @linked
  Scenario: General collection names a closed month before saving
    Given an open debt in a closed month
    When the allocation preview gives that month a share
    Then the form says the month is closed and where the cash is booked

  @SC-11-07-10 @layer:flutter @linked @edge @role_manager
  Scenario: The vendor form marks required fields and reports them all at once
    Given a manager opens the new vendor form
    When the form is saved empty
    Then the required fields are marked and every error is shown

  @SC-11-07-11 @layer:backend @linked @core @role_manager
  Scenario: A sole active manager can self-approve an invoice with step-up
    Given a site with only one active manager who recorded a pending invoice
    When the manager approves the invoice without step-up
    Then step-up authentication is required
    When the manager approves the invoice after step-up
    Then the approval succeeds and the signature is marked as a sole-manager approval
    And when a second active manager exists the recorder is refused even after step-up
    And when the invoice is above the manager limit the auditor must still sign
    And on a sole-manager site the auditor fallback stays available for below-limit invoices

  @SC-11-07-12 @layer:flutter @linked @core @role_manager
  Scenario: Sole-manager self-approved expense signatures are labeled in the audit line
    Given an approved invoice whose manager signature is marked as self-approved
    When the expense audit lines are rendered
    Then the approval line shows "(Yönetici, tek yönetici onayı)"

  @SC-11-07-13 @layer:flutter @linked @core @role_manager
  Scenario: The last reminder date reads dd.MM.yyyy
    Given an overdue flat that was reminded
    When the accountant views the overdue list
    Then the reminder date reads dd.MM.yyyy

  # Pending: A widget test for this navigation placement has not been implemented.
  @SC-11-07-14 @pending @core @role_manager
  Scenario: Manager home exposes waiting approvals before finance navigation
    Given a site manager has requests waiting for a decision
    When the manager opens the home screen
    Then the waiting approvals card appears before the finance desk entry
    And selecting a queue opens the corresponding decision section

  @SC-11-07-15 @layer:flutter @linked @core @role_accountant
  Scenario: The ledger account report can be run for the previous year
    Given the ledger tab is open in a new calendar year
    When the accountant picks the previous year and downloads the KMK 35 report
    Then the account report request carries the chosen year

  @SC-11-07-16 @layer:flutter @linked @core @role_accountant
  Scenario: Finance desk tabs stay in one horizontal row on a phone
    Given the accountant opens the finance desk at 375 px
    When the section tabs are shown
    Then they sit on one row that scrolls sideways

  @SC-11-07-17 @layer:flutter @linked @core @role_auditor
  Scenario: A read-only invoice limit is a labelled row marked read-only
    Given the auditor opens the invoice approval limit
    When the read-only settings are shown
    Then the limit has its own label and amount
    And the screen carries a Salt okunur mark
