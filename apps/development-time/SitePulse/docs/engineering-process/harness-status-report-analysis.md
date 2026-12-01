# Engineering harness status report analysis

Baseline: 2026-11-29, master commit `657eb571b`. This document proposes the first acceptance catalogue, test evidence model, and reporting structure for the engineering harness.

## Proposed report

Add **Engineering harness status** at `/harness/` on the existing GitHub Pages site, linked from the SitePulse product report. Give it the same views: a status summary, epic → story → scenario drill-down, named CI evidence, a test inventory, items needing attention, and run history with trends. Each dashboard should identify the workflow and revision that produced its evidence. [SitePulse product status](https://gurkanindibay.github.io/ai-powered-engineering/) · [SitePulse reporting rules](../testing/TEST_STRATEGY.md#reporting-and-evidence)

The report's subject is the repository-level engineering harness: durable runs, worker dispatch, verification, handover, PR coordination, and operator controls. SitePulse's local task DAG and application tests belong to the product report. The SitePulse harness regression suite appears in the harness inventory as adapter compatibility, with case-level links only where a test asserts a harness behavior. The local control console supplies operational status for active sessions. The Pages report describes versioned acceptance and CI evidence. [Engineering harness guide](engineering-harness.md) · [Harness workflow](../../../../../.github/workflows/engineering-harness-ci.yml)

## Baseline evidence

The latest completed master harness run found during this analysis succeeded at `25ac745f8`. Its log shows 36/36 routing fixtures matched with zero under-classifications and all eight synthetic handover decisions passed. The analysis revision, `657eb571b`, is newer. Label these results with the tested revision. The path-filtered workflow can legitimately have no run for the current master head. [Master harness CI run](https://github.com/gurkanindibay/ai-powered-engineering/actions/runs/46293699181)

| CI inventory at the analysis revision | Cases discovered | Test structure |
| --- | ---: | --- |
| `tests/engineering_harness` | 71 | Worker contracts, routing, runtime and fault injection, gateway fixtures, T3 payload/result fixtures, real Docker isolation |
| `tests/issue_claim`, `tests/handover` | 49 + 15 | Ownership, agent names, transfer, checkpoint integrity, candidate export |
| `tests/harness_coordinator`, `tests/harness_console`, `tests/harness_stack` | 62 + 25 + 8 | Watchdog, leases, review dispatch, console storage/CLI/web, MCP protocol, launcher |
| `tests/token_guard`, `tests/token_tracker` | 14 + 32 | Checkpoint triggers, usage collection and correlation, quotas, provider probes and privacy |
| `tests/review_bot`, `tests/pr_review_queue`, `tests/pr_review_watch` | 14 + 19 + 37 | App review submission, review rounds, CI transitions and author wake-ups |
| `tests/cargo_target_pool`, `tests/cleanup_unused_worktrees` | 40 + 15 | Shared build capacity and worktree ownership/cleanup |
| **Repository-level unittest inventory** | **401** | 13 suites discovered with the workflow's `python3 -m unittest discover -s <suite>` entry points |
| Routing evaluation and coordinator simulation | 36 + 8 | Fixture IDs from `routing-cases.json` and `coordinator-scenarios.json` |
| `apps/development-time/SitePulse/harness/tests` | 645 | SitePulse compatibility lane, excluded from the repository-level count |

Counts are discovery totals, so skipped or interrupted execution can produce different outcome totals. The workflow runs the Docker fixture using a built image, then the controller tests, fixture evaluations, tooling suites, and SitePulse harness regression. Its `verify` job currently exposes outcomes through logs and the job conclusion. There is no named harness result artifact, acceptance rollup, or harness history feed. The 44 fixture evaluations are reported separately from unittest totals, including where a unittest exercises the same fixture set. [CI steps](../../../../../.github/workflows/engineering-harness-ci.yml) · [Fixture configuration](../../../../../config/engineering-harness/)

## Proposed epics, stories, and starter scenarios

Each epic below has a first story and at least two starter scenarios. The IDs are proposals. Candidate links identify existing tests or fixture cases to inspect before declaring coverage. Full unittest case IDs should include module, class, and method in the checked-in mapping.

| Epic and first story | Starter acceptance scenario | Candidate evidence |
| --- | --- | --- |
| **H-01 Durable execution** · H-01-01 Run and recover a candidate | **HSC-01-01-01** When the assigned stages finish, the controller integrates and verifies the candidate in isolation while leaving the user's checkout intact. | `test_engine.EngineTests.test_full_flow_integrates_and_verifies_without_touching_user_tree` |
| | **HSC-01-01-02** When claimers race and a worker crashes, recovery preserves one claim and reconciles the expired attempt. | `test_engine.EngineTests.test_concurrent_claim_and_crash_recovery` |
| **H-02 Model routing and budgets** · H-02-01 Select eligible capacity | **HSC-02-01-01** Given an exhausted provider, dispatch to another healthy, qualified T3 provider. Park when available targets fall below the risk floor. | Coordinator fixtures `t3-429-fails-over-intra-t3`, `critical-risk-floor-never-downgrades` |
| | **HSC-02-01-02** Given a reservation larger than the remaining budget, block dispatch before worker execution. | `test_engine.EngineTests.test_reserved_budget_prevents_dispatch` |
| **H-03 Worker isolation and workspace lifecycle** · H-03-01 Limit access and protect work | **HSC-03-01-01** A Docker worker can write to its assigned directory. Writes outside the assignment and outbound network requests are blocked, and the Docker socket and Git metadata are absent. | `test_docker.py::test_real_filesystem_and_network_permissions` |
| | **HSC-03-01-02** Cleanup preserves a worktree with unpushed commits even after its PR merges. | `test_cleanup_unused_worktrees.py::test_unpushed_commit_after_merged_pr_is_kept` |
| **H-04 Verification and evidence** · H-04-01 Verify the integrated revision | **HSC-04-01-01** A failed final gate triggers repair and a fresh verification of the repaired candidate. | `test_engine.EngineTests.test_final_gate_failure_repairs_and_retests_candidate` |
| | **HSC-04-01-02** When stored evidence is altered, the audit reports the tampering. | `test_engine.EngineTests.test_evidence_audit_detects_file_tampering` |
| **H-05 Ownership and handover** · H-05-01 Transfer an interrupted task | **HSC-05-01-01** Competing sessions leave one winning claim and no stray owner label. | `test_issue_claim.py::test_cross_harness_race_leaves_no_stray_label` |
| | **HSC-05-01-02** When a checkpointed candidate is ready for export, refuse export until the original child is confirmed cancelled. | `test_handover.py::test_export_is_refused_until_the_child_is_confirmed_cancelled` |
| **H-06 PR review coordination** · H-06-01 Dispatch one review per eligible round | **HSC-06-01-01** A review event with red CI waits. When eligible, the same event dispatches once through a healthy reviewer. | `test_review_dispatch.py::test_skips_red_ci_until_green_by_default`, `test_event_skips_exhausted_claude_and_dispatches_healthy_fallback_once` |
| | **HSC-06-01-02** A new submission after a verdict opens another round on the same head. | `test_pr_review_queue.py::test_submission_after_the_review_opens_a_round`, `test_review_dispatch.py::test_same_head_requested_and_unfinished_rounds_dispatch_again` |
| **H-07 Operator controls and usage** · H-07-01 Control dispatch and inspect safe telemetry | **HSC-07-01-01** Pausing a run or leaving its approval gate closed blocks dispatch until the condition clears. | `test_coordinator_integration.py::test_pause_and_approval_gate_block_dispatch_until_cleared` |
| | **HSC-07-01-02** Usage collection excludes message content from recorded telemetry. | `test_privacy.py::test_zero_message_content_leakage` |
| **H-08 Provider qualification** · H-08-01 Prove the live execution path | **HSC-08-01-01** A qualified live worker receives an assigned role, delivers a validated result, and reaches review readiness after the integrated gates pass. | Planned operator-owned pilot; supporting adapter fixture. |
| | **HSC-08-01-02** A real interrupted run resumes through a qualified replacement with the preserved candidate and a single verified result. | Planned operator-owned pilot; supporting adapter, coordinator, and handover component evidence. |
| | **HSC-08-01-03** The deterministic T3 adapter assigns implementation and tester roles, validates each result, and reaches review readiness after the integrated gates pass. | `test_t3.T3EngineTests.test_full_flow_dispatches_payloads_and_verifies` |

The first eight stories and seventeen scenarios are recorded in [`specs/engineering-harness/`](../../../../../specs/engineering-harness/), with exact evidence mappings and a CI validator. The remaining inventory should stay visible while acceptance links are reviewed. Gateway boundaries, MCP lifecycle, build pool behavior, and the SitePulse adapter are candidates for the next stories. Review assertions before making additional evidence required, and add a scenario where an operator-observable rule has no entry. [Runtime tests](../../../../../tests/engineering_harness/) · [Coordinator tests](../../../../../tests/harness_coordinator/) · [Pilot scope](engineering-harness.md#evaluation-and-remaining-rollout-work)

## Catalogue and evidence model

Use a repository-level `specs/engineering-harness/` catalogue with epic and story IDs plus a Gherkin file per story. Tag every scenario with its stable `HSC-xx-yy-nn` ID. Keep an adjoining mapping of scenario ID → required evidence records, each identified by lane, suite and exact case ID. Gherkin describes acceptance; existing runners continue to execute tests. Use explicit fixture IDs for routing/simulation cases. Validate uniqueness, reference resolution, lane ownership and prerequisite evidence in CI. A test can support multiple scenarios, and a scenario can require multiple tests. Keep every test counted once per suite and lane.

| Evidence lane | What it establishes | When it runs |
| --- | --- | --- |
| Deterministic unit and contract | Routing rules, input validation, state transitions, privacy, exact budget arithmetic | Harness CI |
| Integration and fault injection | Durable SQLite behavior, claims and leases, bounded repairs, tamper detection, console/MCP behavior, synthetic failover | Harness CI with temporary repositories, controlled clocks, stubs, and fixtures as appropriate |
| Container and adapter compatibility | Real Docker boundaries and compatibility with SitePulse's verification harness | Harness CI with the Docker fixture and separate SitePulse suite |
| Live qualification | A real provider and transport can deliver and recover a representative authorized run within its gates and budget | Opt-in pilot with explicit environment and run provenance |

The harness CI producer in [`ci_report.py`](../../../../../scripts/engineering_harness/ci_report.py) emits a versioned report keyed by workflow, run ID, attempt, tested SHA, report schema, catalogue/evidence schema versions, and catalogue/evidence hashes. It records expected and observed counts, completion, duration, exit code, and named outcomes for each unittest or fixture suite. Repository suites, the SitePulse adapter suite, routing fixtures, coordinator fixtures, and Docker build/verification gates remain separate. The job summary and `engineering-harness-<run-id>-<attempt>` artifact are finalized after red runs; suite records are checkpointed so an interrupted run remains incomplete. The projection contains safe case IDs and outcomes, not test logs or exception bodies.

The reporter reconciles observed unittest cases against discovery counts and fixture outcomes against their configured IDs. Scenario rollups resolve required cases from the catalogue and pass only when all required outcomes are present in complete suites for the same workflow run, attempt, and tested SHA. Missing cases in a complete suite are unresolved links; a missing suite result is reported separately. Planned live qualification remains distinct.

**Rollup.** For a scenario, show **failing** when any named required result fails. Show **passing** only when all required results pass in complete suites for the same revision and attempt. Otherwise show the reason: **planned**, **scheduled** for an opt-in lane, **skipped**, **missing result**, **incomplete**, or **unresolved link**. Keep qualifying live evidence separate from deterministic CI outcomes. **Stories with scenarios** uses all declared stories as its denominator. **Automated scenarios** counts declared scenarios with resolvable automated links. **Passing scenarios** counts scenarios that meet the full evidence rule at the displayed revision, with total declared scenarios as the denominator. Suite and case totals use their own denominators. A job-level green check establishes workflow health, while each scenario's result comes from its named evidence.

## Publishing and history

1. **Capture structured results in harness CI.** Implemented in [`engineering-harness-ci.yml`](../../../../../.github/workflows/engineering-harness-ci.yml) and [`ci_report.py`](../../../../../scripts/engineering_harness/ci_report.py). The producer keeps the `verify` check's failure behavior, publishes a PR job summary and a versioned Actions artifact after failed runs, and reports named unittest, routing, and coordinator cases plus Docker build/verification gates. Catalogue, mapping, reporter, and issue-claim changes are included in both PR and master path filters.
2. **Publish through the existing Pages deployment.** Extend the single Pages site builder to compose the two reports, retaining product URLs. A same-push handoff or completion-triggered rebuild must handle either workflow finishing first. Index each stream by its own workflow/run/attempt and guard each latest pointer against out-of-order updates. A compatible previous harness snapshot can be shown as historical when the workflow was not triggered. Show actual tested SHA and current master SHA, and never turn a failed fetch or an expected-but-missing run into a green status. Use `/harness/latest.html`, `/harness/history.html` and `/harness/reports/<run-id>-<attempt>/` for drill-down and archive. [Pages workflow](../../../../../.github/workflows/sitepulse-ci.yml#L571) · [Pages builder](../../scripts/pages_site.py)
3. **Publish an allowlisted projection.** Render approved epic/story/scenario labels, safe case IDs, status, durations, counts and canonical Actions links. Keep worker output, prompts, transcripts, paths outside the checkout, exception bodies, credentials, patch contents, and provider/session telemetry out of the public artifact. Validate the serialized payload and render escaped text. Include representative sensitive strings in a publisher test and inspect the complete staged site for those strings.
4. **Add trends from structured history.** Show declared, automated and passing scenarios, acceptance coverage by epic, and suite outcomes by harness run. Add a visible boundary for catalogue or evidence schema changes. Start trend points at the first structured run. Historical runs can have a metadata-only link with the original job conclusion.

## Delivery sequence and acceptance

| Increment | Evidence required to finish |
| --- | --- |
| 1. Catalogue and mappings | Approve the starter epics and scenario wording. Resolve exact test identities, review the assertions, and mark the live pilot scenarios planned. Link validation catches duplicate IDs, stale/missing test references, and fixture lookup failures. |
| 2. CI report artifact | Reconcile counts with a complete run and exercise failing, skipped, cancelled, missing and zero-case inputs. Verify the existing check reports its real outcome even if report collection fails. Test that an unrelated passing case cannot hide a linked failure and that results from different attempts cannot be combined. |
| 3. Pages view | Verify product links still resolve; harness summary, details and history navigate by tested SHA and run attempt. Exercise both master workflow completion orders, same-run retries, unrelated master pushes and stale arrivals. Confirm only allowlisted data reaches Pages. |
| 4. Live pilot evidence | Agree on representative work, provider lanes, time and cost ceilings, and recovery criteria before qualifying those lanes. Publish a reviewed outcome and provenance. Keep operational and provider diagnostics in their existing access-controlled storage. |

The first usable release comprises increments 1–3. It gives maintainers the product report's coverage and evidence views for the harness and makes the outstanding live qualification visible. This analysis proposes the catalogue and publication design. The local discovery inventory and cited Actions run supply its baseline.
