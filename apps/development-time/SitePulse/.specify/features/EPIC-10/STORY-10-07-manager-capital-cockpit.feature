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
