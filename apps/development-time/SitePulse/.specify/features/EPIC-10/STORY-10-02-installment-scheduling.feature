@EPIC-10 @STORY-10-02
Feature: Installment scheduling and accrual
  A capital budget is divided into installments; accruing one creates
  CAPITAL_DUES liabilities for property owners only.

  @SC-10-02-01 @GUI-10-04 @layer:gui @smoke @role_manager
  Scenario: Accruing an installment charges owners only
    Given the site manager opens the capital projects segment
    And the manager creates capital project "Çatı Yalıtımı" with budget 90000.00 allocated by land share in 3 installments
    When the manager accrues installment 1
    Then installment 1 is shown as accrued
    And one "CAPITAL_DUES" liability per unit is charged to "OWNER" totalling 30000.00
    And no capital liability is charged to any other debtor
    And installment 1 is stored as accrued

  @SC-10-02-90 @layer:api @linked @role_manager
  Scenario: The daily scheduler accrues matured installments once
    Given a capital project has an installment whose due date has arrived
    When the daily scheduler runs twice and the manager triggers the accrual
    Then the installment is accrued exactly once

  @SC-10-02-91 @layer:backend @linked @role_manager
  Scenario: Partial payments appear in the owner table and the audit report
    Given an accrued installment with a partial payment from one owner
    When the manager opens the owner table and exports the audit report
    Then the paid amount is shown for that owner in both

  @SC-10-02-92 @layer:backend @linked @role_manager
  Scenario: Accrual reports automatically applied advances
    Given an owner has an advance and an older open charge
    When the manager accrues an installment
    Then the result lists the unit and amount of each automatically offset advance

  @SC-10-02-93 @layer:backend @linked @role_manager
  Scenario: Accrual amounts carry the lira sign
    Given an owner holds an advance
    When the manager accrues an installment
    Then every amount in the result message is shown in lira
