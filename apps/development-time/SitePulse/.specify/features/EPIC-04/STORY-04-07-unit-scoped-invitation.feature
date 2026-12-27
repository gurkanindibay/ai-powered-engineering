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

  # Pending: Browser journey needs a completed tenant move-in fixture.
  @SC-04-07-04 @layer:gui @pending @role_manager
  Scenario: A move-in invitation opens once with unit scope
    Given a manager completes a tenant move-in
    When the manager creates an application invitation for the unit
    Then only the unit invitation dialog opens
    And no error toast appears
