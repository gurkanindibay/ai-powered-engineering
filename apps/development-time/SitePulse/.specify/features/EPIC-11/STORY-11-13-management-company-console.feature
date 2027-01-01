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

  @SC-11-13-98 @layer:flutter @linked @core @role_saas
  Scenario: Company members are listed and adding one is confirmed
    Given a platform administrator has opened a management company
    When the administrator adds a site manager as a member
    Then a success message is shown
    And the company page lists its members by name and e-mail
    And an existing member is not offered again

  @SC-11-13-94 @layer:flutter @linked @core @role_saas
  Scenario: A company member is removed after confirmation
    Given a management company has a member
    When the administrator removes the member and confirms
    Then the member no longer has access and is not listed

  @SC-11-13-95 @layer:backend @linked
  Scenario: Company membership is stored, listed and removed
    Given a management company with a member in the database
    When the members are read and the member is removed
    Then the list is empty and removing again reports not found

  @SC-11-13-96 @layer:backend @linked
  Scenario: The membership contract matches what the server sends
    Given the published API description
    Then listing members returns an array
    And removing a member returns no content

  @SC-11-13-97 @layer:flutter @linked @edge
  Scenario: A member whose reference contains a slash can be removed
    Given a company member whose account reference contains a slash
    When the administrator removes that member
    Then only that membership is removed

  @SC-11-13-99 @layer:flutter @linked @core @role_manager
  Scenario: A company portfolio row labels its open receivables and flats owing
    Given a company site has open receivables and overdue flats
    When the manager views the company portfolio
    Then the row labels the amount as open receivables
    And it says how many flats owe

  @SC-11-13-20 @layer:flutter @linked @role_saas
  Scenario: Company forms name the action they perform
    Given an administrator opens a company form
    Then saving, linking, adding and previewing actions have distinct labels

  @SC-11-13-05 @layer:flutter @linked @core @role_saas
  Scenario: Company rows stack their figures and truncate e-mail on a phone
    Given a company with a site and a member e-mail at 375 px
    When the company detail is shown
    Then the site figures each sit on their own line
    And the member e-mail is truncated rather than broken mid-word
