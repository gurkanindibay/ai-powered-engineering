---
description: Scenarios are Gherkin; CI runs them on every PR and publishes the report as an artifact. Committing a recorded run per task is a switch (off by default).
globs: apps/development-time/SitePulse/**
---

# Test Execution Records (All Agents)

Operationalizes AGENTS.md rule 13 (paths relative to `apps/development-time/SitePulse/`). Overall test strategy: [docs/testing/TEST_STRATEGY.md](../../apps/development-time/SitePulse/docs/testing/TEST_STRATEGY.md).

## Enforced checks

| Check | Where | Fails when |
|---|---|---|
| `feature-traceability` | `scripts/run_tests.py` | Migrated epic story lacks scenario, duplicate/misplaced `@SC-xx-yy-nn`, or broken `covers` link |
| `test-run-recorded` | `scripts/run_tests.py` & `harness_cli.py verify --task` | Behaviour branch (`backend/`, `flutter/lib/`, `flutter/test/`, `e2e/`, `.feature`) has no recorded run, unrun affected scenario, or latest status `FAIL`/`ERROR` (passes on `master`/docs-only) |
| `scenario:SC-xx-yy-nn` | `acceptance_tests` in `.specify/tasks/task-dag.json` | Scenario's latest recorded status is not `PASS` |

## Recorded-run switch (currently off)

`.specify/executions/settings.json` sets `"require_recorded_run": false` (override per run via `$SITEPULSE_REQUIRE_RECORDED_RUN=1|0`). While off, `test-run-recorded` passes with a switched-off note and CI (`.github/workflows/sitepulse-ci.yml`) supplies the report:
- E2E shards upload `e2e-shard-N` (junit, execution records, Playwright traces, logs).
- Job `test-report` (`scripts/ci_test_report.py`) publishes the job summary and artifact **`e2e-test-report`** (`test-report.md`, `feature-report.html`, `executions.jsonl`, `summary.json`, `product-status.json`/`.html`).
- On `master` pushes, Pages jobs update `gh-pages-archive` and deploy via `github-pages` when `SITEPULSE_PAGES_ACTIONS_ENABLED=true` (`index.html`, `latest.html`, `history.html`).
- Rule 12 still applies: failing tests fail the required `verify` check.

## Affected-test selection

`python3 scripts/feature_traceability.py affected` maps branch diffs via `.specify/features/impact-map.json` (extend it when adding keywords/shared paths):
- Epic path/keyword match → smoke + that epic (`-m "smoke or epic_NN"`).
- Cross-cutting UI or unit-test-only (`design_system`, `flutter/test/`, `backend/tests/`) → smoke set.
- Shared code (`e2e/support`, `backend/src/main.rs`, migrations, lock files) or unmapped behaviour file → full suite.
- No behaviour file → nothing required.

## Task steps

Always do step 1; do steps 2–5 only when `require_recorded_run` is on (otherwise link the CI run in the PR's `## Test report`):

1. **Specify**: add/update `@SC-xx-yy-nn` (`@layer:…`) in `.specify/features/EPIC-xx/STORY-xx-yy-*.feature`. Tag unautomated scenarios `@pending`; tag non-Gherkin-covered ones `@linked` with `covers`.
2. **Execute & record**: `python3 scripts/gui_e2e.py run --affected --record --task "<issue/PR> <summary>"` (or `SITEPULSE_TASK="<task>" python3 scripts/run_tests.py`).
3. **Commit**: new files under `.specify/executions/runs/` and `.specify/executions/reports/`.
4. **Report**: paste `python3 scripts/feature_traceability.py task-report` into the PR's `## Test report` (refresh after new runs).
5. **Verify**: `python3 scripts/feature_traceability.py check --require-run` passes. (If the suite cannot run locally while the switch is on, note why in the PR and leave the task open.)

## Durable engineering harness

Workers in `scripts/development_harness.py` cannot write `.specify/executions`. `tester` edits `.specify/features` and `e2e/steps|tests`; `sitepulse-full` records inside its disposable copy; operator exports via `python3 scripts/development_harness.py captures <run id> --output <repo root>`.

## Never

- Edit or delete any recorded run/report (append-only) or write one by hand / from different code.
- Remove a scenario or tag an automated one `@pending` to make a run pass.
- Report a task complete with a `FAIL` or `ERROR` scenario in the latest recorded run.
