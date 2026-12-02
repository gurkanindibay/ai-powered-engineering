Feature: Register operator controls with MCP clients

  @HSC-07-02-01
  Scenario: Register the harness server once for each client
    Given Claude Code, Codex and Antigravity are installed
    When the operator registers the harness MCP server twice
    Then each client lists it once and other servers are unchanged

  @HSC-07-02-02
  Scenario: Enable lifecycle control by default
    Given the operator registers the harness MCP server without extra options
    When a client reads the registration
    Then lifecycle control is enabled, and a read-only option turns it off
