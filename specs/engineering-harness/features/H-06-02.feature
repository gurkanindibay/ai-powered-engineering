Feature: Keep review detection live

  @HSC-06-02-01
  Scenario: Never stop the review listener for inactivity
    Given the review listener is started without an idle timeout setting
    When no review activity arrives for a long time
    Then the listener stays running and still accepts the next review event

  @HSC-06-02-02
  Scenario: Restart a stack service that went down
    Given a harness stack service has stopped or its console is unhealthy
    When the watchdog checks the stack
    Then it starts the missing service again and leaves a healthy stack alone
