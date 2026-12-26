# Agentic Product-Owner Journey Testing: Plan

**Status:** Agent-driven runs are in use ([journey plan](po-journeys/JOURNEY_PLAN.md), [run rule](../../../../../.agents/rules/agentic-journey-testing.md)); the unattended runner and triggers below are still the proposal · **Companion to:** [TEST_STRATEGY.md](TEST_STRATEGY.md) (single source; it gains a lane row when phase 1 lands) · **Builds on:** [PM_TEST_PLAYBOOK.md](PM_TEST_PLAYBOOK.md), [USABILITY_TEST_PROTOCOL.md](USABILITY_TEST_PROTOCOL.md), [journey-plan/](journey-plan/README.md), [UX_USABILITY_STANDARDS.md](../standards/UX_USABILITY_STANDARDS.md)

## 1. What this lane is

A Claude agent plays a **product owner** and walks SitePulse end to end in a real browser, one user journey at a time, as each persona (manager, accountant, resident, auditor, SaaS admin). For every journey it answers two questions and produces evidence you can look at:

1. **Execution:** did the job get done, and do the numbers on screen match the expected state?
2. **Experience:** how hard was it: clicks, dead ends, unclear copy, missing feedback, readability of money, error recovery?

Results roll up into a **feature quality matrix** so you can decide, per feature, whether it is ship-ready, works-but-painful, looks-fine-but-broken, or needs rework.

### What it is not

| It is not | Because |
| --- | --- |
| Evidence that a rule holds | Principle 1 of the strategy stands: the evidence of record is a named deterministic CI test behind an `@SC-xx-yy-nn` scenario. An agent pass never marks a scenario verified. |
| A replacement for human usability sessions (UT-1–UT-4) | An agent is not an untrained human. It pre-screens journeys so human sessions spend time on real questions. |
| A merge gate (initially) | LLM judgment is non-deterministic and costs tokens. It reports; only its deterministic part may graduate to gating (section 8, phase 4). |

### Why it is worth having

| Gap today | What this lane adds |
| --- | --- |
| 301 browser E2E tests assert **IDs and values** through `flt-semantics-identifier`; none judges whether a screen makes sense | A reviewer that reads the screen like a user and cites the screenshot |
| The PM manual lane needs a person for every walkthrough | The same presets and checklists, walked automatically, with a person reviewing only the report |
| `ux_usability_audit.py` is static (source code); `e2e/nightly/test_ux_usability.py` checks fixed rules | Dynamic, journey-level UX: click budget per task (UX-07), feedback states (UX-09), copy (UX-10), money readability (UX-08) |
| No single view answers "how good is feature X right now?" | A per-feature execution × experience score with a trend across runs |
| `@pending` Gherkin scenarios with no automation | Exploratory coverage of pending flows, producing candidate scenarios and defects |

## 2. How a run works

```mermaid
flowchart LR
    C[Journey charter<br/>YAML] --> P[Prepare state<br/>pm_workbench preset + clock]
    P --> A[PO agent<br/>persona + goal]
    A -->|act / observe| B[Browser<br/>Claude Browser pane or headless Chromium]
    B --> E[Evidence<br/>screenshots, semantics tree, console,<br/>network, timings, clicks]
    E --> O[Oracles<br/>cheat-sheet totals, ledger health,<br/>UX-01..12 rubric]
    O --> S[Scorecard<br/>execution + experience]
    S --> R[Reports<br/>HTML gallery, JSON, Pages, artifact]
    R --> T[Triage<br/>issues, new @SC scenarios, deterministic tests]
```

1. **Charter.** A journey charter states the persona, preset, goal in user words, success condition, expected numbers (pulled from the preset's cheat sheet, never typed by hand), click budget, and which `@SC` scenarios and UX rules it touches.
2. **State.** `pm_workbench.py` seeds the named preset (`F0`–`F10_GOVERNANCE`) and pins the simulated clock. It is the same catalogue the E2E seeder uses, so the agent and the suite cannot disagree about expected totals.
3. **Walk.** The agent signs in as the persona (seeded test accounts on `localhost` only) and pursues the **goal**, not a script. It is given the goal, not the clicks, so it finds what a real user would: missing entry points, confusing labels, dead ends.
4. **Capture.** Every step records a screenshot, the semantics tree, console errors, failed network calls (with `x-request-id`), elapsed time and click count.
5. **Judge.** Hard facts (numbers, errors, completion) are checked by code. Soft judgments (clarity, feedback, trust) are scored by the agent against anchored rubrics and **must cite a step screenshot**; the runner drops uncited findings.
6. **Report.** Per-run HTML gallery and JSON, rolled into the feature quality matrix.

### Example charter

```yaml
# e2e/agentic/journeys/J-PAY-03-late-cash-payment.yaml
id: J-PAY-03
title: Record a late cash payment for a closed month
persona: manager_simple_site          # from pm_scenarios PERSONAS
preset: F5                            # seeded state, clock pinned by the preset
goal: >
  A resident paid last month's dues in cash today. Record it so their
  balance is correct, and make sure the closed month is not silently changed.
success:
  - unit: A-04
    balance_after: "0.00"             # Decimal strings, never floats
  - closed_period_untouched: true
budgets:
  clicks: 9                           # UX-07 click budget
  minutes: 4
covers: [SC-09-03-02, SC-09-03-05]    # links to Gherkin scenarios (informational)
ux_focus: [UX-05, UX-07, UX-08, UX-09, UX-11]
viewports: [desktop, mobile]
```

Charters live next to the suite (`e2e/agentic/journeys/`), are reviewed like code, and are linted for valid presets, personas, `@SC` IDs and Decimal-string amounts. (IDs above are illustrative.)

## 3. Infrastructure

| Component | Proposed home | Notes |
| --- | --- | --- |
| Journey catalogue | `e2e/agentic/journeys/*.yaml` | Seeded from `journey-plan/`, PM checklists and each epic's main flows. Target: 1–3 journeys per epic per persona (about 40 to start). |
| Runner | `scripts/po_journey_run.py` (Python, `--help`, `--json`; AGENTS rules 5–6) | `run --journey J-PAY-03`, `run --epic EPIC-09`, `run --affected` (via `feature_traceability.py affected` + `impact-map.json`), `report`, `compare <run-a> <run-b>` |
| Stack | `pm_workbench.py up` | Backend `:8080` (`e2e` feature), Flutter Web `:9090` built **with semantics on** (as `web-e2e`) so text and roles are readable without screenshots |
| Interactive driver | Claude desktop app + **Claude Browser pane** | You watch the agent click through the live app and can take over at any step |
| Headless driver | Playwright Chromium + Claude agent loop | Same charter, same tool set (navigate, click by semantics id or text, read tree, screenshot); for scheduled and CI runs |
| Oracles | `pm_scenarios` cheat sheet, `pm_ledger_health.py` (12 invariants), rubric file `e2e/agentic/rubric.yaml` | Numbers compared as `Decimal`; ledger health runs after every journey |
| Evidence store | `.agents/local/po-runs/<run-id>/` locally; CI artifact `po-journey-report` | `run.json`, `report.html`, `steps/NN.png`, `console.json`, `network.json` |
| Report views | Local HTML, Pages "Product quality" page, optional private Claude artifact | Section 5 |
| Cost control | `token_tracker.py probe` pre-dispatch gate (AGENTS rule 9) | Per-run token budget; abort and mark `BUDGET_EXCEEDED`, never silently truncate |

**Models.** Sonnet drives the walk (many cheap steps); Opus does one scoring pass per journey over the captured evidence. Effort: medium for walking, high only for scoring.

**Safety.** Runs only against `localhost` / `*.test` hosts with seeded test accounts from the preset, never real credentials; the workbench already refuses `APP_ENV=production`. The public Pages page publishes scores and cited text, not raw screenshots.

## 4. Scoring: deciding feature quality

### 4.1 Execution score (0–100, mostly deterministic)

| Signal | Weight | Source |
| --- | --- | --- |
| Goal completed unaided / with recovery / blocked | 40 | Charter success conditions |
| On-screen numbers match the preset's expected totals | 30 | Cheat sheet vs read value, exact `Decimal` |
| Ledger invariants hold afterwards | 15 | `pm_ledger_health.py` |
| No console errors, no unexpected 4xx/5xx | 15 | Console + network capture |

### 4.2 Experience score (0–100, rubric-based)

Each dimension is scored 1–5 against written anchors, with at least one cited screenshot for any score below 4. Dimensions map to the UX standards so every finding is actionable:

| Dimension | Standard | Measured by |
| --- | --- | --- |
| Findability | UX-06 | Wrong turns before the first correct screen |
| Efficiency | UX-07 | Clicks and time vs charter budget (hard numbers) |
| Form & error prevention | UX-05, UX-11 | Validation, confirmation on destructive or financial actions |
| Money readability & trust | UX-08 | Currency format, sign, period labels, totals that visibly add up |
| Feedback & states | UX-09 | Loading, empty, success and error states seen during the walk |
| Copy & language | UX-10 | Jargon, ambiguous labels, untranslated strings |
| Accessibility & layout | UX-01–UX-04 | Semantics labels, touch targets, mobile-viewport overflow |

### 4.3 Feature quality matrix

Journeys roll up to features (epic → story) and land in one of four quadrants, the decision view:

| | Experience ≥ 70 | Experience < 70 |
| --- | --- | --- |
| **Execution ≥ 85** | **Ship-ready** | **Works but painful:** UX backlog |
| **Execution < 85** | **Looks fine, broken:** defects first | **Rework** |

Each cell shows the trend over the last 10 runs, so a stable feature is distinguishable from a regressing one.

### 4.4 Keeping judgments honest

- Facts and judgments are reported separately and labelled `fact` / `judgment`.
- Every judgment cites a step and screenshot; uncited ones are discarded.
- Scoring runs twice on the same evidence; a dimension differing by more than 1 point is flagged `unstable`, not averaged away.
- Calibration: the agent also scores the first human UT sessions and PM walkthroughs; rubric anchors are adjusted until agent and human agree within 1 point on most dimensions.

## 5. Watching it and reading the reports

| You want to | Do this |
| --- | --- |
| **Watch live** | In the Claude desktop app: "run PO journey J-PAY-03 in the browser". The agent drives the Claude Browser pane; you see every click and can pause, take over, then hand back. |
| **Review a run** | `report.html`: journey timeline with one screenshot per step, the agent's narration ("I expected a Pay button on the unit row; it is under ⋯"), findings with severity and UX rule, scores |
| **Decide on features** | The feature quality matrix page (local, Pages, or a private Claude artifact you can share by link) |
| **Compare builds** | `po_journey_run.py compare <run-a> <run-b>`: score deltas, new and fixed findings, side-by-side screenshots of changed steps |
| **Act on findings** | Each finding exports an issue draft in the PM bug-bundle format (preset, clock, steps, screenshot, `request_id`, suggested `@SC` scenario), so it reads like a manual report |

Report order: verdict per journey → matrix → findings by severity → per-step gallery → raw evidence links. When a run was triggered for a PR, a one-paragraph summary is posted as a PR comment.

## 6. Triggers: when it runs

| Trigger | Scope | Blocks? | Why |
| --- | --- | --- | --- |
| **On demand (you)** | Any journey, epic, or all | No | Personal review, demo prep, "how good is X today?" |
| **PR label `po-review`** | Journeys picked by `--affected` for the PR's changed paths | No; posts a report comment | For UX-heavy PRs; too costly and non-deterministic for every PR |
| **Weekly schedule** | Full catalogue on master, desktop + mobile | No; opens issues for new high-severity findings | Quality-matrix trend and regressions |
| **Release-candidate tag** | Full catalogue | Report must be reviewed and signed off (not auto-fail) | Product-level go/no-go next to cross-browser and a11y smoke |
| **Before a UT human session** | The slice's journeys | No | Clears obvious blockers so human time goes to real usability questions |

Not on every push: a full run is roughly 40 journeys × agent steps. Weekly plus RC keeps cost predictable; `--affected` keeps PR runs small.

## 7. How it fits with the other test types

```mermaid
flowchart TB
    ST[Static gates + ux_usability_audit<br/>code-level rules] --> U[Rust domain/service, Flutter widget<br/>rules and exact values]
    U --> E2E[pytest-bdd browser E2E<br/>scripted journeys, @SC evidence]
    E2E --> N[Nightly a11y / UX / perf<br/>fixed runtime rules]
    N --> PO[Agentic PO journeys<br/>goal-driven, judged, scored]
    PO --> PM[PM manual lane<br/>human exploratory]
    PM --> UT[UT-1..4 human usability<br/>release gate]
    PO -. findings become .-> E2E
    PO -. findings become .-> U
    PO -. pre-screens .-> UT
```

| Test type | Proves | Relationship to this lane |
| --- | --- | --- |
| Static gates, `ux_usability_audit.py` | Code follows UX rules | This lane checks whether those rules add up to a usable screen |
| Rust / Flutter unit, integration, DB | Rules and values are correct | A wrong number found here becomes a test at the lowest layer that can prove it |
| pytest-bdd E2E (301 tests) | A scripted path works; scenario evidence of record | Charters link the same `@SC` IDs; a confirmed defect becomes a new or tightened scenario. Scripts follow selectors, the agent follows goals, so it finds what scripts cannot |
| Nightly a11y / UX / perf | Fixed runtime checks | Adds journey-level judgment; a recurring agent finding graduates into a nightly rule |
| PM manual lane | A person can do the job | Same presets and checklists; the agent does the repetitive walking, you review and explore what it flags |
| UT human sessions | Untrained people succeed | Agent runs first to remove obvious blockers; human results calibrate the rubric |

**Closing-the-loop rule:** no finding stays only in an agent report. A confirmed defect yields an issue, then a Gherkin scenario and a deterministic test in the cheapest layer; a UX finding yields an issue tagged with its `UX-xx` rule. The agent report is the discovery tool, never the proof.

## 8. Rollout

| Phase | Deliverable | Exit criteria |
| --- | --- | --- |
| **0. Pilot (interactive)** | 3 charters (resident pays dues, manager records a late cash payment, accountant closes a month), run in the Claude Browser pane, hand-assembled report | You judge the findings useful, and at least one is not caught by the E2E suite |
| **1. Runner + reports** | `po_journey_run.py`, charter schema + lint, evidence capture, HTML report, rubric v1, TEST_STRATEGY lane row | Two runs of the same charter give the same execution score and experience scores within 1 point |
| **2. Catalogue + matrix** | About 40 charters across epics and personas, feature quality matrix, `compare` | Every epic has at least one journey per main persona; you have reviewed the matrix once |
| **3. Triggers** | `po-review` label workflow, weekly schedule, RC sign-off, issue creation for new high findings | Two weekly runs with stable cost and no false-alarm issues |
| **4. Graduation** | Execution facts (completion, numbers, console errors) of RC runs become a blocking check; judgments stay advisory | Execution facts show zero flakes over 4 weeks |

## 9. Decisions needed

1. **Pilot journeys:** confirm the three above, or name the features you most want judged first.
2. **Report home:** local HTML only, the Pages "Product quality" page, a private Claude artifact, or all three.
3. **Cadence and budget:** weekly full run plus RC, or nightly on a smaller rotating set.
4. **Thresholds:** the 85 / 70 quadrant cut-offs are a starting point, to be adjusted after the first matrix.
