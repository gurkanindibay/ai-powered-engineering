# Managing Agentic Journeys Without Open Issues: Suggestion

**Status:** suggestion for the owner to decide, 2026-12-24. Nothing here is built. If accepted, the rules move into [TEST_STRATEGY.md](TEST_STRATEGY.md) and [AGENTIC_PO_JOURNEY_TESTING_PLAN.md](AGENTIC_PO_JOURNEY_TESTING_PLAN.md), and this file is deleted.

## Recommendation

**Keep journeys in the repository as test cases, run them from a committed plan file, and save one small result file per run. Use GitHub issues only for defects.**

| Thing | Where it lives | Lifetime |
| --- | --- | --- |
| Journey (what to test) | One YAML file in the catalogue | As long as the feature exists |
| Plan (what to run now, and why) | One YAML file per test round | Days; closed when every shard has merged |
| Result (what happened) | One JSON file per journey, viewport and run | Permanent, never edited |
| Defect (what to fix) | One GitHub issue | Until fixed |
| Retest queue, coverage, quality matrix | Generated from the four above | Never stored by hand |

A journey is never "done", so an issue is the wrong container for it: an issue has to close, and a journey has to be run again.

## What goes wrong today

- **Definitions, status and results are mixed.** Role issues #1440–#1444 hold 44 journeys as table rows, and results as comments. Nothing can lint, select or compare them.
- **History is scattered.** The three pilot results are in #1446, others are comments on role issues, and only J-MGR-02, 03 and 05 have a committed report. The J-MGR-01 result was posted twice.
- **An ID already means two things.** J-MGR-01 is "set up a new site on day one" in #1440, but "confirm the financial starting state" in draft PR #1593.
- **Closed does not mean retested.** A search finds about 95 closed issues that mention a journey ID. No single place shows which fixes were walked again.
- **Claims are too coarse.** Claiming #1440 locks 12 journeys for one agent, and the role issues sit in the same queue as real work.

## Layout

Paths are relative to `apps/development-time/SitePulse/`.

```text
.specify/journeys/
  README.md                          # rules on one page
  rubric.yaml                        # from PR #1593
  catalogue/
    manager/J-MGR-04.yaml            # one file per journey
    resident/  accountant/  auditor/  saas-admin/
    chains/J-CHAIN-01.yaml           # ordered journey IDs on one site (#1445)
  plans/
    2026-12-retest.yaml              # one file per test round
  results/
    J-MGR-04/
      20261224T101500Z-3f2a-desktop.json
      20261224T101500Z-3f2a-S7.jpg   # only screens cited by a high or blocker finding
scripts/po_journey_run.py            # existing PR #1593 CLI, extended
.agents/local/po-runs/<run-id>/      # full evidence, untracked
```

Why `.specify/journeys/` and not `e2e/agentic/`, as the current plan says:

- Journeys sit next to the Gherkin scenarios they link to.
- `feature_traceability.py` treats everything under `e2e/` as a behaviour change. A charter edit or result file there could trigger the full E2E suite in CI.
- Results stay out of `.specify/executions/`, because an agent pass must never count as scenario evidence (strategy principle 1).

## Sample journey file

`.specify/journeys/catalogue/manager/J-MGR-04.yaml`

```yaml
id: J-MGR-04                     # permanent; never reused or given a new meaning
title: Record a late cash payment for a closed month
status: active                   # draft | active | retired
priority: P1                     # P1 = money, access or legal; decides run order
persona: manager_simple_site     # key in pm_scenarios PERSONAS
preset: F7                       # September closed; clock pinned to 2026-11-19
goal: >
  The resident of A-2 paid their old debt in cash today. Record it so the
  balance is right, without silently changing the closed month.
success:                         # checked by code, not judged by the agent
  - {screen: Unit account, text: Balance, amount: "0.00"}
  - {screen: Periods, text: Closed}
must_not:                        # new field: judged, must cite a screenshot
  - The closed month changes without a visible warning
budgets: {clicks: 9, minutes: 8, tokens: 120000}
stories: [09-01, 07-12]          # new field: used for coverage
covers: [SC-07-27-01]            # informational; never marks the scenario verified
ux_focus: [UX-05, UX-08, UX-11]
viewports: [desktop, mobile]
mutates: true                    # new field: needs a freshly seeded site
```

Screen names and texts above are illustrative; real files use the labels shown in the app. `status`, `priority`, `must_not`, `stories` and `mutates` are additions to the PR #1593 schema. The goal says what the user wants, never which buttons to press.

## Plans

A plan answers "what are agents testing in this round, and who takes which part". Its size is limited by a token budget.

```yaml
id: 2026-12-retest
reason: Retest journeys whose defects were fixed since their last run
target: origin/master            # each result records the exact commit it tested
token_budget: 2400000
shards:                          # one shard = one agent = one branch = one PR
  - {id: mgr-a, journeys: [J-MGR-01, J-MGR-02, J-MGR-03]}
  - {id: mgr-b, journeys: [J-MGR-04, J-MGR-05]}
  - {id: acc-a, journeys: [J-ACC-01, J-ACC-02, J-ACC-03]}
```

`po_journey_run.py plan --reason retest|affected|stale|release` drafts the file and a person or agent edits it. Selection order: fixes awaiting retest, then P1 journeys never run, then affected journeys, then the oldest results.

Plans hold no status field. A shard is finished when its results are on `master`, so parallel agents never edit the same file.

## Ownership between concurrent agents

This uses the existing claim tools, with no journey labels or new lock service.

1. The agent creates `journey-run/<plan>/<shard>` from `origin/master` with a first commit naming its session, and pushes it without force. If another agent already took the shard, the push is rejected and the agent picks the next one.
2. It opens a draft PR and claims the **PR number** with `issue_claim.py claim <pr>`. AGENTS.md rule 12 already allows this for work without an issue.
3. It runs against its own database, ports and seeded site, because clock and seed changes would disturb another run. PR #1593 already accepts `--db-name`, `--api-url` and `--web-url`.
4. It commits only new result files, then follows the normal CI, review and merge rules.

An abandoned shard stays visible as an open, claimed draft PR, and is passed on with the normal handover process (`issue_claim.py transfer` and `accept`).

## Results and history

Each result is a small JSON file: journey ID and file hash, commit, preset, viewport, driver, model, verdict, execution and experience scores, click count, tokens, findings, and retests.

- **Verdicts:** `PASS`, `FAIL`, `BLOCKED` (with the issue number), `ERROR`, `BUDGET_EXCEEDED`. The last two are run problems and do not change the quality score.
- **Comparable runs only.** A trend compares results with the same journey hash, preset and viewport. Editing a journey starts a new trend line.
- **Wrong persona is visible.** Some accountant journeys were walked as a manager. The result records the persona actually used, and a mismatch does not count as coverage.
- **Evidence stays small.** The three committed reports already take about 1.2 MB. Full screenshots stay local or in a CI artifact, and only cited high or blocker screens are committed. Screens must show seeded data only.

## Findings and defects

```mermaid
flowchart LR
    F[Finding in a result] --> D{Same key already known?}
    D -->|open issue| L[Record the issue number]
    D -->|closed issue, seen again| R[Reopen: regressed]
    D -->|no| N[New defect issue]
    N --> X[Fix PR closes the issue]
    X --> Q[Generated retest queue]
    Q -->|journey walked, not seen| V[Verified]
    Q -->|seen again| R
```

1. **Key.** Every finding gets `<screen>/<problem>`, for example `bank-import/unapproved-rows-lost-on-reload`. The journey ID is not part of the key, so two roles hitting one bug share one issue.
2. **Dedup.** Before filing, the runner lists known keys for that screen, from open and closed issues, and the agent must choose one or state why it is new. The PR reviewer checks this choice, because agents word things differently.
3. **Filing.** Blocker, high and medium findings become issues, graded by the normal priority rules. The issue body carries `<!-- journey-finding: v1 key=... journey=J-MGR-05 run=... -->`. Low findings stay in the result until a second run sees them.
4. **Fixing.** The fix PR adds the deterministic test in the cheapest layer, plus a Gherkin scenario where behaviour changes. It closes the issue as usual.
5. **Retesting.** The next run of that journey records `retests: [{issue: 1514, outcome: fixed}]` or `reproduced`. The tested commit must contain the fix.

The issue therefore closes at merge, and "fixed but not verified" is calculated rather than tracked as another open issue.

## Coverage and quality matrix

`po_journey_run.py matrix` generates one page, published to Pages without raw screenshots and never committed:

| Column | Source |
| --- | --- |
| Epic and story, role | `stories` and `persona` in the journey file |
| Coverage: none, defined, run, stale | Catalogue compared with results; stale = affected code changed since the last run |
| Quadrant and trend | Latest valid result; existing 85 / 70 thresholds |
| Open defects, awaiting retest | Issue markers and `retests` |

Scores are rough: one walk with one judge. Show "not run" and "stale" clearly, and do not average old scores into a green cell.

## Triggers

| Trigger | What runs | Blocks? |
| --- | --- | --- |
| On demand | Any journey, role or epic | No |
| Retest queue not empty | Affected journeys, batched into the next plan | No |
| PR label `po-review` | Affected journeys, at most three; report as a PR comment, nothing committed | No |
| Weekly | Retests, then P1, then stale journeys, within the token budget | No |
| Release candidate | All P1 journeys and the chain | Owner signs off the matrix |

Run the quota check (AGENTS.md rule 9) before each shard. Start weekly runs from a local scheduled agent; PR #1593 drives a local Claude CLI, and using it in CI needs a separate decision on credentials and cost.

## Alternatives rejected

| Alternative | Why not |
| --- | --- |
| One issue per journey, or role issues with better labels | Still never finished, not versioned with the app, and not lintable |
| GitHub Projects board | Better view, but definitions and history remain outside the repository |
| Gherkin files for journeys | They would look like scenario evidence, and scripted steps remove the agent's freedom to find its own way |
| Test management tool or database | A second system to sync for about 45 journeys |
| One status file in the repository | Constant merge conflicts between parallel agents |

## Migration

1. **Decide and pause.** The owner accepts this layout. No new results are added to #1440–#1444; runs in progress finish first.
2. **Narrow PR #1593.** Move charters and rubric to `.specify/journeys/`, add the new fields, and rename its J-MGR-01 to an unused ID such as J-MGR-13. Add the compact result writer. Keep the browser, scoring and report code. Live repeatability is still unproven, so interactive runs must be able to write the same result file.
3. **Import definitions.** One PR turns the 44 table rows and the #1445 chain into files. Rows without a checkable success condition start as `draft`. The lint checks IDs, personas, presets and scenario links.
4. **Import history.** One PR converts existing result comments and the three reports into JSON marked `source: imported`, with a link to the original. Missing fields stay empty rather than guessed. Existing report folders stay, because issues link to them.
5. **Close the old issues.** After the owner approves, #1440–#1445 get a final link to the new files and close as moved. #1446 closes last. Remaining build work (matrix #1438, triggers #1439) stays as normal feature issues because it can be finished.
6. **First plan: retest.** Walk the journeys whose defects have since been fixed. This tests the new process and shows how much the recent fixes helped.
7. **Update the rules.** Change the strategy section and the plan's paths in the same PRs, and register the CLI commands in `skills.md`.

Steps 1, 3 and 5 already remove the open-issue backlog, even if the headless runner is delayed.

## Decisions for the owner

1. Accept `.specify/journeys/` as the home, instead of `e2e/agentic/`?
2. Commit cited high and blocker screenshots, or keep all screenshots out of git?
3. What weekly token budget should limit a plan?
