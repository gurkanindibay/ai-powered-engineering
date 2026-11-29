Feature: Limit access and protect work

  @HSC-03-01-01
  Scenario: Restrict a container worker to its assignment
    Given a worker runs in the Docker isolation fixture
    When it writes outside its assignment or attempts outbound network access
    Then those operations are blocked
    And the Docker socket and Git metadata are absent

  @HSC-03-01-02
  Scenario: Preserve a worktree with unpushed commits
    Given a pull request has merged
    And its worktree contains an unpushed commit
    When unused worktree cleanup runs
    Then the worktree is kept
