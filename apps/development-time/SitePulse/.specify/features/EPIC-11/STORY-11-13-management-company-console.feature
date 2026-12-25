@EPIC-11 @STORY-11-13
Feature: Portfolio summary and fee invoices
  Portfolio summary and fee invoices.

  @SC-11-13-01 @layer:backend @linked
  Scenario: Each period is invoiced once and only members see the portfolio
    Given a management company with sites
    When fee invoices are generated for a period
    Then each period is invoiced once and only members see the portfolio

  @SC-11-13-02 @layer:ui @linked
  Scenario: Administrator issues fees from a company portfolio
    Given a platform administrator opens a management company
    When the administrator issues fee invoices for a month
    Then the request identifies the selected company and billing month

  # Pending: the browser suite needs an assigned company member and portfolio.
  @SC-11-13-03 @layer:ui @pending
  Scenario: Browser users open a portfolio as a company member
    Given a site manager is a member of a management company
    When the manager opens the portfolio using the company number
    Then the portfolio shows that company’s sites and open receivables

  @SC-11-13-04 @layer:flutter @linked @core @role_manager
  Scenario: Bank feed rows show Turkish states and dates
    Given a site with a bank feed whose last synchronisation failed
    When the manager opens the bank feeds
    Then the row shows a Turkish state and a formatted date, never server codes

  @SC-11-13-90 @layer:flutter @linked
  Scenario: A service invoice reads in Turkish and can be opened
    Given a management company with an issued service invoice
    Then the invoice row reads "e-Arşiv · Kesildi"
    And opening it shows the document number, date and VAT split

  @SC-11-13-91 @layer:flutter @linked @core @role_saas
  Scenario: A duplicate company tax number is named on its field
    Given a company with the same tax number exists
    When the admin saves a new company
    Then the tax number field says the number is already registered

  @SC-11-13-92 @layer:flutter @linked @core @role_saas
  Scenario: An invoiced company cannot be deleted and says why
    Given a company has issued service invoices
    When the admin opens the company
    Then the delete action is disabled with the reason

  @SC-11-13-93 @layer:flutter @linked
  Scenario: Service invoices are previewed before they are issued
    Given a company with linked sites
    When the administrator picks a month
    Then each site's base, VAT and total are shown for confirmation
    And the number of invoices issued is announced
