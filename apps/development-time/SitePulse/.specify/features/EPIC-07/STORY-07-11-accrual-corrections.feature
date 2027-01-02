@EPIC-07 @STORY-07-11
Feature: Accrual corrections with cancel, re-issue and credit note
  A wrong liability is corrected with an approved, audited entry; the original is never edited.

  @SC-07-11-01 @layer:backend @linked @core @role_manager
  Scenario: A cancelled liability moves its payment to the advance balance
    Given the owner of unit "A-14" owes 1400.00 for period "2026-10" and has paid 600.00
    When the manager requests a cancellation with reason "duplicate charge"
    And a second manager approves it
    Then the liability is CANCELLED and a reversing entry of 1400.00 is in the ledger
    And 600.00 is credited to the owner's advance balance
    And the receipt of the 600.00 payment is unchanged

  @SC-07-11-02 @layer:backend @linked @core @role_manager
  Scenario: A re-issue replaces the amount and links to the original
    Given the owner of unit "A-14" owes 1800.00 for period "2026-10" instead of 1400.00
    When the manager requests a re-issue for 1400.00 with reason "wrong house type"
    And a second manager approves it
    Then the original liability is CANCELLED
    And a new liability of 1400.00 for period "2026-10" refers to the original

  @SC-07-11-03 @layer:backend @linked @core @role_manager
  Scenario: A credit note reduces the amount and its late fee in proportion
    Given unit "A-14" owes 1400.00 due on "2026-10-15" with a late fee of 23.33
    When a credit note of 700.00 with reason "budget revision" is approved
    Then the liability amount is 700.00
    And the late fee is 11.67

  @SC-07-11-04 @layer:backend @linked @edge @role_manager
  Scenario: The requester cannot approve their own correction
    Given the manager requested a cancellation of a liability
    When the same manager tries to approve it
    Then the approval is rejected with status 403
    And the liability is unchanged

  @SC-07-11-05 @layer:backend @linked @core @role_homeowner
  Scenario: The resident statement shows the correction
    Given a credit note of 700.00 on period "2026-10" of unit "A-14" was approved
    When the resident of unit "A-14" opens the account statement
    Then the statement shows the original charge and the credit note with its reason

  @SC-07-11-06 @layer:backend @linked @core @role_manager
  Scenario: EC-6 Bulk tariff correction posts credit notes and re-issues in the open month under four-eyes
    Given a closed period "2026-11" whose operational dues used the wrong tariff and an open period "2026-12"
    When a manager requests bulk tariff correction and a second manager approves
    Then pending four-eyes correction requests are created and approved without modifying the closed snapshot

  @SC-07-11-07 @layer:flutter @linked @core @role_manager
  Scenario: CR-1 CR-2 CR-3 CR-4 CR-5 EC-6 Correction path guidance offers only allowed paths for a closed-month debt
    Given a debt in a closed billing period
    When allowed correction paths are computed for unpaid, paid, and cancelled states
    Then only the paths valid for that debt state are offered

  @SC-07-11-08 @layer:flutter @linked @core @role_manager
  Scenario: CR-6 CR-7 Locked fiscal year disables period reopen in correction path guidance
    Given a closed-month debt inside a locked fiscal year
    When the correction guidance sheet is opened
    Then CR-6 period reopen is hidden and CR-7 open-month guidance is displayed

  @SC-07-11-09 @layer:flutter @linked @core @role_manager
  Scenario: UT-4 RC-5 Move-out dated in a closed month guides to CR-3 responsibility transfer
    Given a manager records a move-out dated in a closed month
    When the RC-5 refusal is returned
    Then the UI displays the Turkish RC-5 message with the CR-3 responsibility transfer action

  @SC-07-11-10 @layer:backend @linked @core @role_manager
  Scenario: SM-5 Sole manager without an accountant self-approves a correction, waiver, or payment reassignment with step-up
    Given a site with one active manager and no accountant
    And the manager has requested a correction, a penalty waiver, and a payment reassignment with written reasons
    When the manager approves each request without step-up authentication
    Then each approval is refused
    When the manager approves each request after step-up authentication
    Then each request is approved with self_approved recorded as true
    And Part 5 of the year-end pack lists each self-approved action tagged with "kendi onayı"

  @SC-07-11-11 @layer:backend @linked @core @role_manager
  Scenario: SM-5 Site with an auditor still allows sole-manager self-approval of corrections and waivers
    Given a site with one active manager, an auditor, and no accountant
    And the manager has requested a correction and a waiver
    When the manager approves both after step-up authentication
    Then both are approved with self_approved recorded as true

  @SC-07-11-12 @layer:backend @linked @core @role_manager
  Scenario: SM-5 Second active manager or assigned accountant blocks self-approval of corrections and waivers
    Given a site with a second active manager or an assigned accountant
    When the requesting manager tries to self-approve a correction or waiver with step-up
    Then the self-approval is refused under four-eyes

  @SC-07-11-13 @layer:flutter @linked @core @role_manager
  Scenario: Manager filters, approves with step-up, and rejects accrual corrections in the Flutter workspace
    Given pending and approved accrual corrections exist for the site
    When the manager filters by pending status, approves with step-up verification when required, and rejects another request with a note
    Then the corrections list reflects the updated statuses and decision notes

  @SC-07-11-14 @layer:flutter @linked @core @role_manager
  Scenario: Manager requests credit notes and CR-3 responsibility transfers including partially paid dues and closed-period person selection
    Given a unit with an open or partially paid operational dues liability
    When the manager submits a credit note or a CR-3 responsibility transfer with replacement shares and liable persons
    Then the UI permits share totals up to the original principal and submits the request to POST /api/v1/accrual-corrections

  @SC-07-11-15 @layer:flutter @linked @core @role_manager
  Scenario: Manager runs EC-6 bulk tariff correction for a closed billing period
    Given a closed billing period and configured house type tariffs
    When the manager submits a bulk tariff correction with optional house type filter and target amount
    Then the summary card shows created and skipped counts and refreshes pending corrections

  @SC-07-11-16 @layer:gui @linked @core @role_manager
  Scenario: Manager requests a credit note from the correction paths of a closed month page
    Given a closed billing period with an unpaid operational dues liability
    When the manager opens the closed month, chooses the CR-1 correction path and submits a credit note with a reason
    Then a pending CREDIT_NOTE correction is stored for that liability and the liability principal is unchanged

  @SC-07-11-17 @layer:flutter @linked @core @role_auditor
  Scenario: Auditor can read closed-period correction guidance without initiating a correction
    Given an auditor is viewing an assigned site's closed billing period
    When the auditor opens correction paths and selects the CR-1 guidance
    Then the CR-1 explanation remains visible with a read-only notice
    And no accrual correction request form opens

  @SC-07-11-18 @layer:backend @linked @core @role_manager
  Scenario: A responsibility transfer request is stored
    Given the database accepts every accrual correction kind
    When a responsibility transfer is requested
    Then the request is stored for second approval

  @SC-07-11-90 @layer:flutter @linked
  Scenario: Correction paths are named in plain Turkish and the accountant can request a reopen
    Given an accountant opens a closed month
    Then the accountant can request a reopen from the month screen
    And the correction paths show no rule codes
    And each path without its own form says where it is carried out

  @SC-07-11-19 @layer:backend @linked @core @role_manager
  Scenario: A correction on a capital installment keeps its long period label
    Given a capital installment charge whose period label is longer than 20 characters
    When a responsibility transfer is requested for it
    Then the request is stored with the full period label

  @SC-07-11-91 @layer:backend @linked
  Scenario: A listed correction carries the flat and debtor and whether the caller may approve
    Given a pending correction filed by one manager
    When each manager lists the corrections
    Then the requester may not approve it and the second manager may

  @SC-07-11-92 @layer:flutter @linked
  Scenario: A correction card names the flat and offers no approval on the own request
    Given the caller's own pending correction
    When the card is shown
    Then it names the flat and debtor without internal ids and has no approve button

  @SC-07-11-93 @layer:flutter @linked @edge
  Scenario: Approval tags on correction paths are information, not controls
    Given the correction paths of a closed month
    When the manager reads the guidance
    Then each approval tag is static text and not a checkbox or chip

  @SC-07-11-94 @layer:backend @linked @core @role_accountant
  Scenario: An accountant selects correction debts only within the assigned site
    Given a flat with an open debt on the accountant's assigned site
    When the accountant selects the flat on the correction form
    Then its open debts are returned without receipts or corrections
    And a flat on another site is not accessible

  @SC-07-11-95 @layer:flutter @linked @core @role_accountant
  Scenario: An accountant cannot open bulk tariff corrections
    Given an accountant opens accrual corrections
    When correction actions are displayed
    Then the bulk tariff action is hidden

  @SC-07-11-97 @layer:flutter @linked @core
  Scenario: The correction form names the debt without internal ids
    Given an accountant picks a flat and one of its debts
    When the form shows the picked debt
    Then it reads period, debtor and amount and has no debt number field

  @SC-07-11-30 @layer:flutter @linked @core
  Scenario: A credit note at or above the principal is refused inline
    Given a charge with 1500.00 principal
    When the manager enters a credit note of 1500.00
    Then the field says the amount must be lower
    And no effect preview is shown

  @SC-07-11-98 @layer:backend @linked @core @role_manager
  Scenario: An approved correction card keeps names and Turkish text
    Given a title-transfer split correction with named parties
    When a second manager approves it
    Then the card names both parties and shows a Turkish reason
    And it lists the new debts by debtor and amount

  @SC-07-11-99 @layer:flutter @linked @core @role_manager
  Scenario: An approved correction card never shows debt ids
    Given an approved correction with replacement debts
    When the manager views the corrections list
    Then each new debt is shown by debtor and amount without database ids

  @SC-07-11-20 @layer:backend @linked
  Scenario: Cancelling a credit-noted liability takes the credit note off the books once
    Given a liability with an approved credit note
    When the liability is cancelled
    Then the receivable, dues revenue and penalty revenue accounts are zero

  @SC-07-11-21 @layer:backend @linked
  Scenario: Cancelling a written-off and waived liability keeps only the forgiven amounts
    Given a liability with an approved write-off and an approved penalty waiver
    When the liability is cancelled
    Then the receivable is zero
    And the write-off and waiver expenses match the revenue they forgave

  @SC-07-11-22 @layer:flutter @linked @role_manager
  Scenario: Correction confirmation lists the requested responsibility shares
    Given a pending correction with two replacement shares
    When the manager reviews the approval confirmation
    Then the flat, period, original debtor and submitted amount are shown
    And each replacement share shows its debtor role and amount

  # UX issue #2185: Multi-debt accountant correction requests are declined.
  # Each correction retains its own debtor, amount, reason and approval history.
  # Managers already have a separate four-eyes bulk tariff workflow for closed
  # periods. Extending that authority to accountant requests needs a dedicated
  # batch request and approval contract, including partial failures and audit.

  @SC-07-11-96 @layer:flutter @linked @core @role_manager
  Scenario: A split correction states what each owner owes including the late fee
    Given a pending split correction with two owners
    When the manager reads the correction card and the approval confirmation
    Then each owner's share is shown with its late fee and total

  @SC-07-11-23 @layer:flutter @linked @core @role_manager
  Scenario: A pending correction card estimates the money it moves
    Given a pending correction with paid amounts and a late fee
    When the manager reads the correction card and approval confirmation
    Then the remaining principal, advance credit and cancelled late fee are shown

  @SC-07-11-24 @layer:flutter @linked @core @role_manager
  Scenario: A pending correction names the requester's action and who approves it
    Given the requester's own pending split correction
    When the manager reads the correction card
    Then the action says Geri çek and the kind reads in plain Turkish
    And the card names who approves it

  @SC-07-11-25 @layer:flutter @linked @core @role_manager
  Scenario: A skipped bulk tariff row names the flat and its Turkish reason
    Given a bulk tariff correction skipped a paid liability on A Blok D:16
    When the manager reads the bulk tariff result card
    Then the row names A Blok D:16 and explains in Turkish to reverse the payment or create a supplementary charge
    And no internal debt id, raw status or rule code is shown
