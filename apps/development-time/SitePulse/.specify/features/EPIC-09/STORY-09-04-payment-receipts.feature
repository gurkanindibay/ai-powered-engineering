@EPIC-09 @STORY-09-04
Feature: Official digital payment receipt and voucher export
  Every settled payment issues a sequentially numbered receipt that the
  resident can view and download.

  @SC-09-04-01 @GUI-09-04 @layer:gui @core @role_homeowner @linked
  Scenario: Issue sequential payment receipt upon settlement
    Given a successful dues payment of 1423.33 for "A Blok D:14"
    When the payment is recorded in the collection ledger
    Then a receipt record is created with a "TAH-2026-" sequence code
    And the resident can view and download the official receipt in fullscreen view
    And the receipt includes the site tax ID and itemized dues breakdown

  @SC-09-04-02 @GUI-09-04 @layer:gui @core @role_manager @linked
  Scenario: Manager downloads the receipt PDF and reverses the receipt
    Given a settled payment with an issued receipt
    When the site manager downloads the receipt PDF and reverses the receipt
    Then the PDF is delivered and the receipt is marked as reversed

  @SC-09-04-03 @GUI-09-02 @layer:gui @core @role_manager @linked
  Scenario: Receipt shows the penalty, principal and advance split
    Given an overdue payment has been allocated with a penalty, principal and advance part
    When the site manager opens the receipt
    Then the receipt number and the exact allocation split are shown

  @SC-09-04-04 @GUI-01-03 @layer:gui @core @role_homeowner @linked
  Scenario: Card payment on the provider page issues a receipt
    Given a resident has an open dues item
    When the resident pays by card on the provider page
    Then a receipt is issued for the payment

  @SC-09-04-05 @layer:api @core @role_manager @linked
  Scenario: Payment dates in the future or beyond the backdating window are rejected
    Given a unit with open dues
    When a payment is recorded with a date in the future or older than the backdating window
    Then the request is rejected with 400 and no receipt is issued

  @SC-09-04-06 @layer:api @core @role_manager @linked
  Scenario: A backdated payment re-evaluates the late fee charged after its payment date
    Given a liability of 1400.00 due on 15 Oct with 70.00 of late fee accrued through 15 Nov
    When a payment of 1411.67 dated 20 Oct is recorded, whether keyed in, from a bank statement or by a provider
    Then the late fee becomes 11.67, which is 5 days on 1400.00
    And the 58.33 charged above it is reversed by an audited adjustment with its own general ledger entry

  @SC-09-04-07 @layer:api @core @role_manager @linked
  Scenario: Late fee already paid above the recalculated amount moves to the payer's advance
    Given a liability of 1400.00 whose 70.00 late fee was already paid
    When a payment of 1400.00 dated 5 days after the due date is recorded
    Then the late fee becomes 11.67
    And the 58.33 paid above it is credited to the payer's advance

  @SC-09-04-08 @layer:flutter @core @role_manager @linked
  Scenario: Receipt names the flat, the payer, the debtor and the value date
    Given the flat owner pays the tenant's liability for a closed month
    When the site manager opens the receipt
    Then the flat is shown by block and door number
    And the payer is shown as owner and the tenant is shown separately as the debtor
    And the collection date and the bank value date are shown without a time of day

  @SC-09-04-09 @layer:flutter @core @role_manager @linked
  Scenario: Manual collection previews the allocation before it is recorded
    Given a flat with open dues in September and November
    When the site manager enters a collection from the November row
    Then every open month is listed with the amount it will receive and what remains
    And nothing is recorded until the manager confirms

  @SC-09-04-10 @layer:api @core @role_manager @linked
  Scenario: A payment by the other party of the flat records payer and debtor apart
    Given a flat whose tenant owes September and November
    When the owner is named as payer of the tenant's debt
    Then the tenant's liabilities are settled and the receipt is on behalf of the tenant
    And the preview of the same request matches the recorded allocation

  @SC-09-04-11 @layer:api @core @role_homeowner @linked
  Scenario: Every collected payment is listed once among the resident's receipts
    Given a unit whose dues were collected by card, by cash and by bank transfer
    When the resident opens "Dekontlar"
    Then each collection is listed once with its receipt number
    And an advance offset, which collects no money, is not listed as a receipt

  @SC-09-04-12 @layer:api @core @role_homeowner @linked
  Scenario: A reversed payment is not listed as paid
    Given a collected payment whose receipt has been reversed
    When the resident opens "Dekontlar"
    Then that payment is not listed

  @SC-09-04-13 @layer:api @core @role_homeowner @linked
  Scenario: Owner and tenant each see only their own receipts
    Given a let unit where both the owner and the tenant have paid
    When each of them opens "Dekontlar"
    Then each sees only the receipts for their own payments
    And a transfer sent by a relative is shown to the debtor whose charge it settled
    And an advance received before the current holder's tenure is not shown to them

  @SC-09-04-14 @layer:flutter @core @role_homeowner @linked
  Scenario: A captured card payment no longer shows the debt as owed
    Given a resident is paying an open dues item by card
    When the provider reports the payment captured
    Then the receipt number is shown
    And the debt breakdown, the amount entry and the payment methods are no longer shown

  @SC-09-04-15 @layer:api @core @role_manager @linked
  Scenario: A bank receipt names who sent the money and whose debt was paid
    Given a tenant's overdue charge and a transfer sent by a person who is not on the unit
    When the manager approves or assigns the transfer to the unit
    Then the receipt's payer is the sender from the bank statement
    And the receipt is on behalf of the tenant, without giving the sender a unit role
    And the tenant's charge is settled and the tenant still sees the receipt


  @SC-09-04-16 @layer:flutter @linked @core @role_manager
  Scenario: Collecting for a closed month says where the payment is booked
    Given a closed month with an open debt
    When the manager opens the collection form or the receipt for it
    Then it states that the month is closed and which month receives the payment

  @SC-09-04-17 @layer:backend @linked
  Scenario: Scanning a receipt QR code shows a readable Turkish page
    Given an issued receipt
    When a browser opens its verification address
    Then a Turkish page states whether the receipt is valid or cancelled, without payer data

  @SC-09-04-90 @layer:flutter @linked @core @role_manager
  Scenario: The general collection defaults the payer role from occupancy
    Given an owner-occupied flat without a tenant
    When the manager opens the general cash collection
    Then the payer role is the owner and no tenant role is offered

  # Pending: not automated in Gherkin yet; covered by unit or integration tests.
  @SC-09-04-91 @pending @role_manager
  Scenario: A cancelled receipt is marked and cannot be cancelled again
    Given a collection receipt was cancelled
    When the manager opens the cash stream and the receipt
    Then the receipt reads as cancelled and the reversal as a negative amount

  @SC-09-04-18 @layer:flutter @core @role_manager @linked
  Scenario: A backdated collection follows what was owed on that day
    Given a flat whose open month carries a late fee today
    When the site manager moves the collection date before the fee started
    Then the pre-filled amount drops to what was owed on that day
    And a refused collection keeps the form and the typed values

  @SC-09-04-19 @layer:api @core @role_manager @linked
  Scenario: A preview reports the amount above the selected debt
    Given an open month selected for collection
    When the previewed amount is more than that month owes
    Then the preview states the excess and recording it is refused


  @SC-09-04-20 @layer:flutter @linked @role_homeowner
  Scenario: Card checkout preserves the selected debtor when joint debt also exists
    Given an owner has an own balance and a separate jointly liable tenant balance
    When the owner opens checkout for the own balance
    Then the request does not designate a tenant payment
    And a missing or unknown debtor type does not designate a tenant payment

  # Pending: Browser journey needs independent device and server clocks.
  @SC-09-04-21 @layer:gui @pending @role_manager
  Scenario: Manual collection defaults to the site calendar
    Given the device date differs from the site's current date
    When the manager opens the manual collection form
    Then the collection date displays the site's current date

  @SC-09-04-92 @layer:flutter @linked @edge @role_manager
  Scenario: The closed-month refusal names the month
    Given September 2026 is closed
    When the manager dates a manual payment in it
    Then the message says Eylül 2026 rather than the period key

  @SC-09-04-23 @layer:flutter @linked @role_homeowner
  Scenario: An advance receipt explains the resulting balance and coverage
    Given an owner has an advance balance and a known monthly due
    When a card payment for three months is captured as an advance
    Then the receipt shows the credited amount and resulting advance balance
    And it shows the estimated months covered

  @SC-09-04-22 @layer:flutter @linked @core @role_homeowner
  Scenario: An advance receipt matches the advance movement name
    Given a receipt that only loaded the advance balance
    When the resident reads the account statement
    Then its title reads Avans yükleme followed by the amount

  @SC-09-04-24 @layer:flutter @linked @core @role_auditor
  Scenario: Receipt detail groups identity, allocation and bank line under headings
    Given a bank-statement receipt with a linked bank line
    When the auditor opens the receipt detail
    Then Makbuz bilgileri, Dağıtım and Banka ekstre satırı are separate cards
