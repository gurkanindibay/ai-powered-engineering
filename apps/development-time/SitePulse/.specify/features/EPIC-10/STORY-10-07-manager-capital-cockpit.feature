@EPIC-10 @STORY-10-07
Feature: Capital segment in the site manager cockpit
  The manager reaches capital projects from dues management and finds the
  project, disbursement and accrual actions there.

  @SC-10-07-01 @GUI-10-01 @layer:gui @linked
  Scenario: Capital segment offers project creation
    Given the site manager is on the dues management tab
    When the manager selects the capital projects segment
    Then the view displays:
      | Active capital projects summary (total budget, collected %, disbursed %) |
      | Unit-by-unit capital debt and payment status table                      |
      | Action button "Yeni Demirbaş Projesi Tanımla"                           |
      | Action button "Hakediş / Gider Çıkışı Yap"                              |
      | Action button "Taksit Tahakkuk Ettir"                                   |

  @SC-10-07-02 @GUI-10-12 @layer:flutter @linked @role_manager
  Scenario: Manager exports the capital project audit report
    Given the site manager is on the capital projects segment with an active project
    When the manager presses the audit report export button
    Then a CSV file with the project schedule, disbursements and actors is downloaded

  @SC-10-07-03 @layer:api @linked @role_manager
  Scenario: Audit report export is tenant scoped
    Given a capital project belongs to site 1
    When a manager of site 2 requests its audit export
    Then the project is reported as not found

  @SC-10-07-04 @linked @layer:flutter @role_manager
  Scenario: Land share is shown over the sum of the site's shares
    Given a site's units have land shares 1 and 3
    When the manager views the unit capital shares
    Then the first unit is shown the land share 1/4

  @SC-10-07-05 @linked @layer:flutter @role_manager
  Scenario: Manager edits a project with an accrued installment
    Given a capital project has an accrued installment
    When the manager edits the project and gives a decision reference
    Then only the open installments are sent with their due dates

  @SC-10-07-06 @layer:backend @linked @role_manager
  Scenario: Audit CSV keeps capital dues assigned to the liable owner after a sale
    Given a capital installment was accrued to the seller before a title transfer
    When the manager exports the capital project audit report
    Then the seller's accrued and paid amounts appear on the previous-owner row
    And the buyer is not assigned the seller's accrued amount

  @SC-10-07-07 @layer:flutter @linked @role_manager
  Scenario: A cancelled project is marked and not budgeted
    Given one capital project was cancelled
    When the manager opens the capital segment
    Then that project is marked as cancelled
    And the total budget excludes it

  @SC-10-07-08 @layer:flutter @linked @edge @role_manager
  Scenario: An installment share matches its amount
    Given a budget split into three equal installments
    When the manager reads the installment plan
    Then the percentage shown matches the amount shown

  @SC-10-07-09 @layer:backend @linked @role_manager
  Scenario: Unit capital shares are restricted to the site manager
    Given a capital project with multiple unit owners
    When an owner or tenant requests the unit share table
    Then access is denied without disclosing other owners or balances
    And the site manager can read the table
    And a manager of another site cannot read the project

  @SC-10-07-10 @layer:flutter @linked @role_manager
  Scenario: Capital reserve refreshes after a manual collection
    Given a capital project was already loaded with its earlier collected amount
    When a manual dues collection records a capital payment
    And the manager opens the capital screen again
    Then the screen reloads the project list
    And the collected and remaining reserve amounts include the new payment
