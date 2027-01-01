@EPIC-10 @STORY-10-06
Feature: Resident view separates operational and capital dues
  Residents see capital projects apart from monthly dues, and who is legally
  responsible for them.

  @SC-10-06-01 @GUI-10-10 @layer:gui @core @role_homeowner
  Scenario: Owner dashboard shows capital dues separately
    Given capital project "Çatı Yalıtımı" with budget 42000.00 has installment 1 accrued
    And the owner of unit A14 has paid 4000.00 by FAST with description "AHMET YILMAZ DEMIRBAS 1. TAKSIT"
    When the home owner opens the resident dashboard
    Then the dashboard balance is above 0.00
    And the capital balance card is shown

  @SC-10-06-02 @GUI-10-11 @layer:gui @core @role_homeowner
  Scenario: Capital project is marked as the responsibility of the owner
    Given capital project "Çatı Yalıtımı" with budget 42000.00 has installment 1 accrued
    When the home owner signs in
    Then the owner responsibility capital badge is shown

  @SC-10-06-03 @layer:gui @core @linked @role_homeowner
  Scenario: Owner opens the project detail from the capital card
    Given owner "Ahmet Yılmaz" has an accrued installment for "A Blok Çatı Yalıtımı"
    When the owner selects "Detay" on the capital balance card
    Then the project breakdown, contractor info and installment schedule are shown

  @SC-10-06-04 @layer:gui @core @linked @role_resident
  Scenario: Tenant reads the statutory protection guidance
    Given tenant "Canan Can" signs in to a unit with an active capital project
    When the tenant views the dues breakdown
    Then the capital project is listed with badge "Kat Maliki Sorumluluğunda"
    And a banner states "Sizin yapmanız gereken bir ödeme yok: demirbaş giderleri yasal olarak ev sahibinize aittir."

  @SC-10-06-05 @layer:flutter @core @linked @role_homeowner
  Scenario: The installment schedule shows the flat's own shares
    Given an owner with one accrued and one not yet accrued installment
    When the owner opens the project detail
    Then each row shows the flat's own amount and status, and a payment action is offered while debt remains

  @SC-10-06-06 @layer:flutter @core @linked @role_homeowner
  Scenario: A paid installment keeps the project reachable and up to date
    Given an owner's flat has paid the first installment of an active capital project
    When the payment is captured
    Then the project screen no longer offers the paid installment
    And the home screen still lists the project with its coming installments

  @SC-10-06-07 @layer:flutter @linked @role_homeowner
  Scenario: A paid installment keeps its amount
    Given an owner paid a capital installment
    When the owner opens the project
    Then the installment shows the charged amount as paid

  @SC-10-06-08 @layer:api @core @linked @role_resident
  Scenario: Residents do not receive the contractor's tax number or IBAN
    Given a capital project with a contractor tax number and IBAN
    When an owner or a tenant reads the project list or the project detail
    Then neither the tax number nor the IBAN is in the response
    And the site's collected total is still shown
    And the site manager still receives both fields

  @SC-10-06-09 @layer:flutter @linked @core @role_homeowner
  Scenario: The resident capital view names the unpaid installment debt and its basis
    Given a resident views a capital project with an accrued installment
    When the breakdown figures render
    Then the remaining share is labelled as unpaid installment debt
    And the total share explains which accrued installment it was calculated from

  @SC-10-06-10 @layer:flutter @linked @core @role_homeowner
  Scenario: The capital share note names the accrued installment debt figure
    Given an accrued capital installment
    When the resident opens the project detail
    Then the note says the flat share is calculated from the accrued installment debt
