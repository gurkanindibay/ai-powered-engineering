Feature: Verify the integrated revision

  @HSC-04-01-01
  Scenario: Repair and verify after a failed final gate
    Given a final verification gate fails
    When the controller repairs the candidate
    Then it runs verification again against the repaired candidate

  @HSC-04-01-02
  Scenario: Detect altered stored evidence
    Given stored run evidence has been modified
    When an operator audits the evidence
    Then the audit reports the tampering
