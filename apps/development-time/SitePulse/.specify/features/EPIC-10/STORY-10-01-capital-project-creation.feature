@EPIC-10 @STORY-10-01
Feature: Capital project creation and budget allocation
  A site manager defines a capital project and the budget is apportioned to the
  units by land share or equally (KMK Art. 20), with no rounding drift.

  @SC-10-01-01 @GUI-10-02 @layer:gui @smoke @role_manager
  Scenario: Budget is split by land share without rounding drift
    Given the site manager opens the capital projects segment
    When the manager creates capital project "Asansör Revizyonu" with budget 500000.00 allocated by land share in 3 installments
    Then the project is stored as "ACTIVE" with budget 500000.00 and allocation "BY_LAND_SHARE"
    And the unit shares shown add up to exactly 500000.00
    And unit "14" is shown its land share proportion of 500000.00

  @SC-10-01-02 @GUI-10-03 @layer:gui @core @role_manager
  Scenario: Equal allocation gives every unit the same share
    Given the site manager opens the capital projects segment
    When the manager creates capital project "Kamera Sistemi" with budget 60000.00 allocated equally in 1 installments
    Then every unit is shown an equal share of 60000.00
    And the project is stored as "ACTIVE" with budget 60000.00 and allocation "EQUAL_PER_UNIT"

  @SC-10-01-03 @linked @layer:api @role_manager
  Scenario: Installment accrual persists tenant-scoped liabilities
    Given a capital project has an unaccrued installment for a site
    When the site manager accrues that installment
    Then the installment is marked accrued
    And liabilities are created only for units in that site

  @SC-10-01-04 @linked @layer:api @role_manager
  Scenario: Capital shares display owner and unit metadata
    Given a capital project has units with owner and block metadata
    When the manager views the unit capital shares
    Then each share displays the owner name and formatted block and unit label
    And a missing owner is shown as Kat Maliki without a phone number

  @SC-10-01-05 @linked @layer:backend @role_manager
  Scenario: Projects with the same title keep their collections apart
    Given two capital projects of one site have the same title
    When an owner pays an installment of the first project
    Then only the first project shows the collected amount

  @SC-10-01-06 @linked @layer:api @role_manager
  Scenario: A project is edited or cancelled freely before its first accrual
    Given a capital project has no accrued installment
    When the manager changes its budget and then cancels it
    Then the installments follow the new budget
    And no installment of the cancelled project can be accrued

  @SC-10-01-07 @linked @layer:backend @role_manager
  Scenario: After an accrual the budget needs a decision and cancelling needs reversal
    Given a capital project has an accrued and an open installment
    When the manager changes the budget
    Then the change is refused without a decision reference
    And with it only the open installment is rebudgeted
    And the project cannot be cancelled until its liabilities are cancelled

  @SC-10-01-08 @linked @layer:backend @role_manager
  Scenario: A budget edit keeps the contract amount
    Given a capital project has a contract amount below its budget
    When the manager raises only the budget
    Then the contract amount is unchanged

  @SC-10-01-09 @linked @layer:backend @role_manager
  Scenario: A stale edit cannot undo a budget revision
    Given a title edit was prepared before a budget revision was saved
    When the title edit is saved
    Then it is refused and the revised budget, decision and installments remain

  @SC-10-01-10 @linked @layer:backend @role_manager
  Scenario: An edit is saved to the database and a stale one is refused
    Given a partly accrued capital project is stored in PostgreSQL
    When the manager saves an edit and then an edit prepared before a later one
    Then the first edits are stored and the stale one is refused

  @SC-10-01-11 @linked @layer:backend @role_manager
  Scenario: Over-long decision references and cancel reasons are refused
    Given a capital project exists
    When the manager sends a decision reference or cancel reason over the limit
    Then it is refused and the project is unchanged

  @SC-10-01-12 @linked @layer:backend @core @role_manager
  Scenario: Collecting a capital share respects both project and ownership
    Given a former owner owes an installment on the selected project
    And the current owner owes installments on the selected and another project
    When the manager collects 476.19 on the selected project's unit row
    Then only the current owner's liability on the selected project is paid
    And a stale selection of the former owner's liability is refused
    And the former owner can pay their own liability when identified as the payer

  @SC-10-01-13 @layer:flutter @linked @role_manager
  Scenario: A new project takes its default dates from the site date
    Given the device date differs from the site date
    When the manager opens the new project form
    Then the first installment and start dates follow the site date

  @SC-10-01-14 @layer:flutter @linked @edge @role_manager
  Scenario: Required project errors clear when fields are corrected
    Given the manager submits an empty project form
    When the manager enters a title and valid budget
    Then the required errors disappear without another submission

  @SC-10-01-15 @layer:flutter @linked @edge @role_manager
  Scenario: A new capital project requires an explicit category
    Given the manager fills a new project without choosing a category
    When the manager submits the form
    Then the category field asks for a selection and no project is created
    And choosing a category clears the error
