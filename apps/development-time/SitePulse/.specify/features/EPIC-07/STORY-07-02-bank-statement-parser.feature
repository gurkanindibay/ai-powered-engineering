@EPIC-07 @STORY-07-02
Feature: Zero-approval bank statement parser
  Managers upload Excel, CSV or MT940 statements; the parser matches transfers
  to units and proposes batch dues clearances.

  @SC-07-02-01 @GUI-07-03 @layer:gui @linked @smoke @role_manager
  Scenario: Site manager uploads a bank statement Excel file
    Given the manager uploads an Excel statement containing a transfer from "AHMET YILMAZ" for "A BLOK D:14" of 1400.00
    When the statement parsing engine processes the transaction rows
    Then the engine identifies unit "A Blok D:14" with 100% confidence
    And the exact outstanding dues balance is matched
    And the transaction is marked as pending approval in the reconciliation queue

  @SC-07-02-02 @GUI-07-04 @layer:gui @linked @core @role_manager
  Scenario: Approving a matched row clears the resident's balance
    Given a statement row is matched to unit "A Blok D:14"
    When the manager approves the match
    Then the dues of unit "A Blok D:14" are paid
    And the resident's hero balance shows 0.00

  @SC-07-02-03 @layer:backend @linked @core
  Scenario: MT940 statement transactions are extracted and matched to dues
    Given the manager uploads an MT940 statement with a transfer for unit "A Blok D:14"
    When the statement parsing engine processes the transactions
    Then the transactions are extracted and matched to the outstanding due

  @SC-07-02-04 @GUI-07-05 @layer:gui @linked @core @role_manager
  Scenario: An unmatched row is assigned to a unit by hand
    Given a statement row names no unit
    When the manager resolves the unmatched transaction and picks unit "A Blok D:14"
    Then the unmatched bank transactions banner count goes down

  @SC-07-02-09 @layer:backend @linked @core @role_manager
  Scenario: A manager changes the flat of an automatically matched transfer
    Given a transfer is automatically matched to a flat with an open debt
    When the manager selects another flat and approves the transfer
    Then the receipt and debt settlement belong to the selected flat
    And the original flat's debt remains open

  @SC-07-02-05 @GUI-07-06 @layer:gui @linked @edge @role_manager
  Scenario: A stored payer-name alias auto-matches a re-uploaded row
    Given the manager adds a payer-name alias for unit "A Blok D:14"
    When the same statement is uploaded again
    Then the row is matched to unit "A Blok D:14" automatically

  @SC-07-02-06 @layer:api @linked @role_manager
  Scenario: A backend instance reads a reconciliation row written by another instance
    Given two backend instances share the PostgreSQL database
    When instance A writes a reconciliation row
    Then instance B reads the row without reloading its process state

  @SC-07-02-07 @layer:flutter @linked @core @role_manager
  Scenario: Manager reviews each matched transfer with its allocation and deselects rows before bulk approval
    Given the manager uploads a bank statement with multiple matched transfers
    When the import summary review dialog is shown
    Then each matched row displays its flat, payer, amount, and estimated allocation
    And deselecting a row updates the selected count and total and posts only the selected rows

  @SC-07-02-08 @layer:flutter @linked @core @role_manager
  Scenario: Uploaded statement line carrying a flat's virtual IBAN matches that flat without name or unit number
    Given a flat has an assigned virtual IBAN in the site overview
    When a statement line carries that virtual IBAN with no sender name or flat number
    Then the line is matched to that flat and marked pending approval

  @SC-07-02-90 @layer:flutter @linked @core @role_manager
  Scenario: The import result rows scroll above the actions
    Given a statement with more matches than fit the screen
    When the manager reads the import result
    Then the rows scroll in their own area and the actions stay visible

  @SC-07-02-91 @layer:flutter @linked @edge @role_manager
  Scenario: MT940 lines without a bank reference are not mistaken for earlier ones
    Given two MT940 statements whose lines carry no bank reference
    When a different payment sits on the same line of the second statement
    Then it is matched and offered for approval

  @SC-07-02-92 @layer:flutter @linked @edge @role_manager
  Scenario: A quoted comma CSV is read by its named columns
    Given a CSV statement with every field quoted and Turkish amounts
    When the manager uploads it
    Then amounts, dates and direction come from their own columns

  @SC-07-02-93 @layer:flutter @linked @edge @role_manager
  Scenario: Unreadable amounts are listed and never guessed
    Given a statement with amounts that cannot be read
    When the manager uploads it
    Then each such line is listed with its line number and reason

  @SC-07-02-94 @layer:flutter @linked @edge @role_manager
  Scenario: A Windows-1254 statement keeps its Turkish letters
    Given a statement saved as Windows-1254
    When the manager uploads it
    Then descriptions and sender names keep their Turkish letters

  @SC-07-02-95 @layer:flutter @linked @edge @role_manager
  Scenario: Impossible dates and malformed lines are reported
    Given a statement with an impossible date and a malformed :61: line
    When the manager uploads it
    Then those lines are skipped and listed

  @SC-07-02-96 @layer:flutter @linked @edge @role_manager
  Scenario: Uploading a statement again adds no second row
    Given a statement with a waiting line and a rejected line
    When the manager uploads the same statement again
    Then the waiting line keeps its row and the rejected line is reported as handled

  @SC-07-02-97 @layer:flutter @linked
  Scenario: A large statement is saved in batches
    Given a statement with 1200 unmatched lines
    When it is saved to the server
    Then it is sent in requests of at most 500 lines

  @SC-07-02-98 @layer:flutter @linked
  Scenario: An owner transfer announces that the tenant debt stays open
    Given an owner transfer for a flat whose tenant owes
    When the import summary is shown
    Then it says the tenant debt stays open and offers to apply the money to it

  @SC-07-02-99 @layer:flutter @linked @edge
  Scenario: A workbook that stores text in the cells is read
    Given a bank .xlsx whose text cells are inline strings
    When the statement is parsed
    Then its transactions are read with their descriptions and amounts

  @SC-07-02-10 @layer:backend @linked @edge @role_manager
  Scenario: A compact block and flat reference resolves through the site's block names
    Given a site whose units carry numeric block ids referencing "A Blok"
    When a bank statement line reads "A-1 Ayşe Kaya aidat"
    Then the line resolves to "A Blok" unit 1 with its real open debt

  @SC-07-02-11 @layer:flutter @linked @edge @role_manager
  Scenario: A name-only match without a unit stays unmatched and cannot be preselected
    Given a statement line mentioning only a resident name or a legacy pending row with no unit
    When the statement is parsed or reviewed in the reconciliation screens
    Then the row is counted and shown as unmatched without an advance note and is not preselected

  @SC-07-02-12 @layer:backend @linked @edge @role_manager
  Scenario: A narrative block and flat reference never resolves into another site
    Given two sites that both have an "A Blok" unit 1
    When a bank transfer reads "A-1 Ayşe Kaya aidat" and its destination is not tied to either site
    Then the transfer is refused and is not filed against any site's unit

  @SC-07-02-13 @layer:flutter @linked @core @role_manager
  Scenario: A pasted virtual IBAN takes precedence over an owner's other flat
    Given an owner has two flats with different virtual IBANs
    When the manager pastes a dated transfer with the second flat's IBAN and the owner's name
    Then the second flat is proposed for approval
    And a name-only transfer shared by multiple flats remains unmatched

  @SC-07-02-14 @layer:flutter @linked @core @role_manager
  Scenario: Moving an imported payment to tenant debt is independently accessible
    Given an imported payment has an owner sender and an open tenant debt
    When the manager activates the tenant debt action in the import summary
    Then the payment is assigned to tenant debt and the row remains selected

  @SC-07-02-15 @layer:flutter @linked @core @role_manager
  Scenario: Manual assignment displays both parties and suggests the payer's flat
    Given a flat has an owner and a tenant and the transfer names the owner
    When the manager opens manual assignment
    Then the flat name and both parties are shown
    And the flat is suggested for its matching payer name

  @SC-07-02-16 @layer:flutter @linked @edge @role_manager
  Scenario: A pasted description beginning with an IBAN identifies the unit
    Given a transfer description contains a virtual IBAN followed by the sender name
    When the manager pastes the statement
    Then the description and sender are retained and the virtual unit is matched

  @SC-07-02-17 @layer:flutter @linked @edge @role_manager
  Scenario: Re-uploaded approved transfers appear only once
    Given a statement contains approved transfers
    When the manager uploads the same statement again
    Then each stored transfer is represented once as already uploaded

  @SC-07-02-18 @layer:flutter @linked @edge @role_manager
  Scenario: Reconciliation filters wrap within the report
    Given the report has a rejected transfer and a narrow card
    When the manager views the filters
    Then the rejected filter is visible and can be selected

  @SC-07-02-19 @layer:flutter @linked @edge @role_manager
  Scenario: Approved transfers do not inflate the match summary
    Given the queue contains two pending matches and an approved transfer
    When the manager views the import summary
    Then the matched count and amount include only the two pending matches

  @SC-07-02-20 @layer:flutter @linked @edge @role_manager
  Scenario: A pending transfer checkbox names its flat and amount
    Given a transfer is matched to a flat
    When the manager reads its selection control
    Then the accessible name includes the flat and transfer amount
