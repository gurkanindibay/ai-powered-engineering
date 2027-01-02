@EPIC-04 @STORY-04-07
Feature: Unit-scoped co-resident invitation link and home permissions
  A home owner invites co-residents with a link bound to their unit only.

  @SC-04-07-01 @GUI-04-06 @layer:gui @linked @core @role_homeowner
  Scenario: Home owner generates unit-scoped invitation link
    Given authenticated home owner Ahmet Yılmaz for unit "A Blok D:14" (unitId: "d-14")
    When generating a resident invite link
    Then produce a tokenized URL "{public app base URL}/#/join/begonya-sitesi/units/d-14?token=SP-HANE-XXXX"
    And state security constraint "Bu link sadece A Blok D:14 yetkisi tanımlar. Başka daire bilgilerine erişemez."

  @SC-04-07-02 @GUI-04-07 @layer:gui @linked @edge @role_resident
  Scenario: Co-resident registers with unit-scoped permissions
    Given a valid unit invite token for "A Blok D:14"
    When Zeynep Yılmaz registers with relationship "SPOUSE"
    Then account is created with role "HOME_RESIDENT" and assigned unitId "d-14"
    And Zeynep can view dues and submit maintenance tickets only for A Blok D:14
    And Zeynep is added to the household member list with relationship "SPOUSE"

  @SC-04-07-03 @GUI-J-04 @layer:gui @linked @core @role_resident
  Scenario: Co-resident sees no household action the server refuses
    Given Elif Yılmaz is signed in with role "HOME_RESIDENT" for unit "A Blok D:14"
    When Elif opens the household card of the resident home
    Then the add, invite and remove household actions are not shown
    And the card states that only the home owner manages household members
    And the household member list and invite link APIs answer 403 for Elif

  @SC-04-07-04 @layer:flutter @linked @core @role_resident
  Scenario: Resident sign-in does not request owner household data
    Given a home resident signs in with Google or a password
    When the household data is requested
    Then no owner-only household request is sent

  @SC-04-07-05 @layer:backend @linked @edge
  Scenario: An empty flat cannot accept a household invitation
    Given a unit invitation for a flat with no active household
    When a visitor submits the invitation
    Then the response explains that the visitor should contact the site manager
    And the invitation is not consumed

  @SC-04-07-06 @layer:backend @linked @edge @role_homeowner
  Scenario: A vacant flat cannot issue a household invitation
    Given a flat has no active occupancy session
    When a household invitation is requested
    Then the request is refused
    And no household invitation action is offered
