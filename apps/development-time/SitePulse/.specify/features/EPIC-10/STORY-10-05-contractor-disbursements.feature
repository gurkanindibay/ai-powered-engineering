@EPIC-10 @STORY-10-05
Feature: Contractor milestone disbursements and capital reserve
  Progress payments to contractors are paid from collected capital funds and
  can never exceed them.

  @SC-10-05-01 @GUI-10-05 @layer:gui @core @role_manager
  Scenario: Disbursement within collected cash updates the reserve
    Given capital project "Çatı Yalıtımı" with budget 42000.00 has installment 1 accrued
    And the owner of unit A14 has paid 4000.00 by FAST with description "AHMET YILMAZ DEMIRBAS 1. TAKSIT"
    And the site manager opens the capital projects segment
    When the manager records disbursement "1. Hakediş" of 1000.00 to "Yıldız Yalıtım Ltd."
    Then the disbursement dialog closes
    And the "disbursed" capital metric shows 1000.00
    And the "reserve" capital metric shows 3000.00
    And a single contractor disbursement of 1000.00 is stored

  @SC-10-05-02 @GUI-10-06 @layer:gui @core @role_manager
  Scenario: Disbursement larger than collected cash is refused
    Given the site manager opens the capital projects segment
    And the manager creates capital project "Asansör Revizyonu" with budget 500000.00 allocated by land share in 1 installments
    When the manager attempts disbursement "1. Hakediş" of 120000.00 to "Yıldız Asansör Ltd."
    Then no contractor disbursement is stored

  # Pending: Browser automation for the rejected disbursement message is not implemented.
  @SC-10-05-04 @layer:gui @pending
  Scenario: A rejected disbursement displays the server explanation
    Given the manager has entered a valid contractor disbursement
    When the server refuses the disbursement because available funds are insufficient
    Then the server explanation is displayed and the form remains available for correction

  @SC-10-05-03 @layer:backend @linked
  Scenario: Disbursement carries its invoice number and warns when overdrawn
    Given capital project "Asansör Revizyonu" has collected 220000.00 and disbursed 50000.00
    When the site manager authorizes "2. Hakediş (Motor & Halat Montajı)" of 120000.00 to "Otis Asansör San. Tic."
    Then the disbursement is recorded with invoice number "ASN-2026-0044"
    And the project disbursed amount becomes 170000.00
    And the remaining capital fund cash balance displays 50000.00
    And a disbursement exceeding collected funds shows an overdrawn cash warning

  @SC-10-05-05 @layer:backend @linked @core @role_manager
  Scenario: The expense card shows signatures and the rejection
    Given an invoice above the manager limit
    When it is signed and later rejected
    Then the card lists the signatures given and missing, offers approval only to who may sign, and shows the rejection actor and reason

  @SC-10-05-06 @layer:flutter @linked @core @role_manager
  Scenario: A contractor payment is dated with the site date
    Given a device date later than the site date
    When the manager records a contractor payment
    Then the payment date field defaults to the site date and is sent

  @SC-10-05-07 @layer:flutter @linked @core @role_manager
  Scenario: Capital sub-tabs scroll and the disbursement page has a header title
    Given the manager opens a capital project at 375 px
    When the sub-tabs are shown and the disbursement form is opened
    Then the sub-tabs sit on one scrollable row
    And the disbursement page shows its title in the header
