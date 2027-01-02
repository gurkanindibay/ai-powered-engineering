# SitePulse Test Strategy and Report (single source)

Household invitation coverage checks active occupancy independently of additional members, rejects issuance for vacant flats, and hides invite actions until the current flat is confirmed by a live response.

Journal widget coverage checks that reversed date ranges are rejected while editing and accepted after correction.

Journey regression coverage checks registration radio semantics and email validation, reconciliation counts and accessible row names, expired-session routing, activation token changes, historical unit loading, and read-only person actions. Former-resident widget coverage also checks that transient statement failures preserve the loaded view and refresh rechecks current occupancy. The historical-unit database check requires the PostgreSQL gate.

Title transfer widget coverage checks inline buyer and seller-pays reason errors, their clearing after correction, and preservation of the confirmation and password check.
The reusable person picker test covers its error slot in both themes at twice the text scale.

Accountant board and contact widget tests cover disabled empty filters and clearing filters that return no results. Shared filter-chip tests cover disabled interaction, themes and text scaling. Capital project widget tests require an explicit category and show over-balance payment errors inline.

Compact page-header widget tests cover inline action callbacks in both themes at 2× text scale and phone and desktop widths.

Year-end PDF section tests verify Turkish budget and governance labels while
preserving custom descriptions. Flutter session security tests verify localized
HTTP 429 sign-in feedback and server-provided retry delays for empty and JSON responses. These cover SC-07-20-24
and SC-06-05-13.

CORS router coverage checks that browsers can read the retry delay and request ID response headers.

Navigation regression widget tests verify that resident privacy settings precede
statement details and remain hidden from read-only staff, and that ownership
transfer precedes unit history and is visible above fixed phone navigation, and
case links open the selected file. Journey experience scores require a fresh
browser run on the delivered build.

Auditor link tests cover nondisclosing unavailable-period guidance; company form tests check save, link, add and preview labels and neutral busy feedback.

Resident import regression tests verify that a flat without a configured tariff
reports the missing tariff and has no amount for tariff-based accrual. Flutter
coverage checks the corresponding manager warning.

Reopen-request widget tests check the live trimmed reason count, inline minimum-length validation at 19 and 20 characters, and submission after correction.

Period and year closing regression tests cover cancellations decided after month
end, consistent staff and resident opening fees, and unpaid late fees charged
after close. Flutter model tests cover decimal parsing of separate charged and
collected fee figures.

The capital disbursement browser scenario checks the inline over-balance error,
that no disbursement request is sent, and that no disbursement was stored.
Backend integration coverage independently checks rejection of an overdrawn payment.

SaaS site regression coverage checks manager email validation, atomic identity and site updates, login and password changes after reload, and site address audit visibility with unrelated addresses excluded. Flutter tests cover malformed email input and the audit address label.

Receipt snapshot tests verify exact decimal allocation amounts and reject invalid stored snapshots. Seeder tests check that preset receipts write decimal amounts as strings.

Ownership and tenant regression coverage includes a real title transfer followed by capital audit CSV liability attribution, pending application conflict messages, and direct site invitation delivery without dashboard notification. The site-date defaults and transfer approval messaging browser journeys remain pending.

Bank import tests cover one-to-one matching of re-uploaded transfers to approved rows, pasted virtual IBAN precedence, independently accessible debtor reassignment, and manual assignment with both parties and a unique payer-name or flat-number suggestion. Name-only matches require a unique whole-name match and respect explicit flat hints. Tests also preserve fallback transaction IDs and sender names when IBANs are appended, and verify shared compact block and unit hints and suggestion spacing.

Journal widget coverage checks that a recent-month shortcut uses the site date, crosses the January year boundary, and applies the complete month as its date range.

Receipt access is exercised through authenticated PostgreSQL routes for a tenant whose joint debt was paid by the owner and for a site auditor opening the receipt and PDF. Cross-site access is denied. The card checkout widget verifies the joint-liability flag reaches the request. Dashboard tests preserve the actual debtor type and prevent owner, missing, or unknown debtor types from selecting a tenant payment when joint balances also exist. The PostgreSQL route checks the owner and joint balance separation. It also verifies that an auditor whose role has changed cannot use an old token to read receipts or PDFs.

Block structure validation unit tests cover field order, limits, optional dues, and decimal precision.

Reconciliation assignment tests cover a manager overriding an automatic flat match, the block name on a manually assigned unmatched line, and resolving a new unit's debtor role without reusing the previous unit's role. The PostgreSQL route test verifies the selected flat's payment and saved assignment while the original debt stays open. Flutter tests cover serialization of the selected flat.

Resident debt visibility tests cover the waiting, captured and refused card payment on the statement, joint debt named beside own totals, the flat an owner of several flats opens on, and the refusal of an unknown Google account.

Correction confirmation tests cover submitted responsibility shares and amounts. Resident payment widget tests cover the advance receipt balance and covered months, and Google sign-in tests cover password-only guidance.

Money readability tests cover grouped prefilled collection amounts, the annual statement context, and reconciliation arithmetic for zero and nonzero differences.

Reassignment preview tests cover permission and tenant isolation, a read-only estimate matching approval, exact per-period amounts, step-up verification, and clearing stale or failed previews. Mobile bank-import journeys expand the compact dues actions before opening import. PostgreSQL coverage exercises the preview without persisting a request and checks scoped numeric and receipt-number lookups; the nightly tenant contract checks same-site and foreign-site preview requests.

Payment reassignment widget tests cover request validation, target selection, requester cancellation, review decisions and step-up handling for requests and decisions. Queue eligibility reads share the decision roster rules without taking the roster lock. PostgreSQL tests cover request durability, tenant isolation, current-roster approval, rollback after ledger writes, and concurrent approval decisions; memory-mode tests cover rollback and concurrent decisions.

Reassignment widget tests also cover defaulting to the source debtor role on a target with both parties, preserving or clearing an explicit role selection when the target changes, and blocking submission with an unknown source role until a debtor is selected.

Move-in and move-out widget tests cover server-day defaults, inline date refusals, completion summaries, settlement retries preserving saved occupancy dates, and the manager’s site registration invitation. The invitation remains subject to registration approval. Browser journey helpers dismiss the transition summary before returning to the unit workspace.

Receipt verification tests cover escaped values, the responsive page style, and a style-specific content-security policy that leaves other routes unchanged.

Resident report widget tests cover the visible description minimum and mutually exclusive category semantics. Auditor and payment widget tests cover the closing-pack action label and payer-role field label.

Audit detail widget tests cover distinct Turkish field labels and status transitions, hidden internal and unlabelled fields, and narrow and wide layouts. Approval-card and reopen integration tests cover resolving requester and decider actor references to names without changing approval eligibility.

Security-center pagination compares every displayed event with the site audit
rows, excluding access events and matching period-trigger duplicates. The
browser fixture verifies that the semantic event and an unmatched trigger
remain visible across the complete paginated list.

**Status:** Active, single source of truth for SitePulse testing · **Last assessed:** 2026-12-20 at `8364ead3f3` · **Coverage update:** 2026-12-23 at `1f9b361f06` · **Owner:** SitePulse maintainers

Annual statement access tests verify that resident owners and tenants cannot read aggregate unit snapshots or PDFs.

PostgreSQL router coverage checks that accountants can select correction debts on their assigned site while foreign flats and unrelated residents remain denied.

Registration approval coverage checks that a missing owner returns a typed conflict and that the manager sees Turkish guidance while the application stays in the queue.

Owner approval widget coverage checks the effective date, unavailable, tenant and vacant flat states, cancellation and explicit confirmation. The manager browser helper confirms both owner and tenant applications.

Registration regression tests cover applications from person cards without logins, approval linking the existing card, refusal of mismatched names, and empty-household invite errors without token consumption. Flutter tests distinguish coded account conflicts from household and other conflicts.

Registration widget tests check that field errors clear during correction. Password form tests cover account-identity and predictable-password guidance, inline refusals, Unicode length, retryable server errors, and unchanged server-side policy enforcement.

Registration coverage also checks that a recorded tenant without an email can receive a login without changing occupancy. Widget tests cover the matching tenant confirmation, conflicting-email refusal, and conservative queue guidance when identity cannot be verified.

Budget-based dues accrual tests, including the API system check, keep the budget and due date in the same year across calendar year boundaries.

Public invitation tests cover expired site link cleanup on issuance, the INVALID_INVITATION error code, inline field errors and duplicate co-resident email conflicts (HTTP 409). Invitation URL checks cover web-base precedence, blank values, the local default, and Flutter hash routes for both invite types. The signed-out registration journey opens the generated site link directly.

An EPIC-04 Flutter widget test verifies the approval confirmation's manual-sharing notice and that the copy action writes the displayed temporary password to the clipboard.

SC-04-07-02 checks that an invalid relationship leaves the invitation usable and that PostgreSQL stores the applicant’s selected household relationship.

SC-04-07-03 checks that a home resident is offered no household action the server refuses; widget tests cover the same card for the home owner and for a site manager in their own flat.

Proration mutation scenarios track the shared day-count calculation, negative amount guard, and owner fallback after the split preview refactor.

The API system check regression test derives the closed-period accrual due date from the seeded period, including December.

Harness stack tests cover fetching the current master revision for service restarts and rejecting modified runtime checkouts.
Console dispatcher tests isolate runtime checkout preparation so supervisor behavior is tested without a network or remote repository.
Agent roster tests verify that GPT-6 model patterns resolve to their intended families without shadowing one another, and that `gemini-helium` resolves to the Gemini Helium family.

Phase 3 finance widget tests cover exact tenant rent amounts, bank feed selection, fractional heating readings, assembly local date and time validation and votes scoped to an attendee and agenda item, and fee invoice requests scoped to a company and month. The corresponding browser journeys remain pending.

Period collection controller and overview mapper tests cover paid and partially paid units, decimal totals, and paid counts.

Manager dashboard layout tests cover the view switcher label and permission tooltip at mobile and desktop widths.

Contractor disbursement widget coverage checks that a server conflict or fallback for a blank message is shown and the form remains available for retry; the corresponding browser journey is pending.

Resident dashboard controller coverage checks that a server-provided unit label replaces an unknown unit identifier in the profile. The combined role and view switch journey remains pending in EPIC-06.
Resident dashboard tests also cover the server label format, stale responses, and requests for a unit other than the active one.

Management term widget coverage checks the temporary handover notice and outgoing access end date after an election.

Accountant site widget coverage checks chronological period ordering across years.

The SaaS dashboard widget test checks that the site edit form shows the saved STANDARD plan and can save a change to PREMIUM.

The finance test area includes the accountant site and contact access policy, the shared billing-period reopen approval policy, auditor closing-pack access with cross-tenant isolation and period-list retry coverage, and widget coverage for reopened, locked and unknown period states and actions.

Closing-pack datasource tests cover the month-close wizard's request for the latest PDF and preserve requests for an explicitly selected closing-record version.

Month-close confirmation widget coverage checks each period's decimal totals and units owing, an unavailable summary, reopening guidance, and the single-period heading.

Automatic close coverage verifies the overdue reminder status from the site-mode endpoint and the period page's explanation and shortcut to the month-close checklist.

Finance Hub widget coverage checks vendor and invoice entry, approval limits, balanced journal posting, budget and reserve reports, dunning policy and PDF requests, retention review and purge, and waiver and write-off requests by role.

Closed-period widget coverage verifies that auditors can read CR-1 guidance without opening a correction request form.

Manual payment widget coverage checks the RC-1 refusal and the prefilled retry that retains the entered collection date as the value date.

Management election coverage checks that candidate options exclude synthetic people and duplicate accounts, and decisions remain available when an election is valid for either role.

Accountant dashboard widget coverage also checks that an outdated tab selection opens the accountant board without exposing resident or platform navigation on desktop and mobile.

Password recovery is covered by backend token, pending account and identity-change tests, throttling, and PostgreSQL recovery and concurrency tests, plus a Flutter reset form test; the end-to-end email-link journey remains tracked as a pending EPIC-06 scenario.

Role visibility tests cover household request permissions, bulk tariff actions, assigned-accountant year close and retrying unavailable close authority. An HTTP security test checks that resident matching criteria excludes owner identities.

Journey regressions cover localized advance role messages and offset notes, duplicate flat refusals, and clearing project and announcement validation errors while editing.

Collection regressions cover all-period flat balances and exact multi-period allocation, former-owner reminder recipients, partial delivery, primary-recipient and due-date ordering, and installment advance-offset disclosure. An authenticated PostgreSQL route test covers multiple liable people across periods. Flutter coverage checks collection at desktop and phone widths.

The dues screen widget test checks that the first collection action fits on a
375 × 812 phone viewport without scrolling and that other operations can be expanded.

An authenticated HTTP security test checks that capital unit-share tables reject owners, tenants, auditors and accountants, allow the site's manager, and hide projects from other sites.

Capital share collection tests cover project and current-owner liability selection, rejection of stale former-owner selections, explicit payments by former owners, exact IDs in Flutter preview and recording requests, omitted expense types, and missing selected units.

Bank reconciliation tests also cover ordered multi-date previews with foreign-site units excluded, and reuse of a liability snapshot with principal-payment history for independently recalculated penalties. Bank reconciliation coverage checks former-tenant transfers against the current tenant's debt, including advance posting, explicit redirection, and the authenticated PostgreSQL preview and confirmation routes. Flutter coverage checks the same-role warning and redirect action. Same-role partial eligibility tests compare the sender's value-date principal and penalty with the posted allocation and verify both preview panels use the eligible amount.

An XLSX regression checks that an explicit sender followed by a unit number survives parsing and queue serialization. Parser tests cover alternate unit delimiters and existing comma-separated sender fields. Flutter regression tests cover IBAN-prefixed pasted descriptions and virtual-unit matching, re-uploaded approved transfers appearing once after a queue refresh, and wrapping and selecting reconciliation filters in a narrow report card.

Flutter widget tests cover entering several heating readings together, skipping blank rows, rejecting decreasing indexes, editing existing readings, and warning about partial batch saves. Exit settlement widget tests cover advance balance prefilling, editing and rejecting amounts above the balance.

## Executive summary

This is SitePulse's single test strategy and its current-state report. It replaces 15 separate testing documents (see Governance). The strategy sections come first; the assessment that justifies them follows.

The suite is broad and well traced, but "traced" is not the same as "verified". As assessed at `8364ead3f3` (2026-12-20), 3,988 tests across Rust, Flutter and Python (harness, scripts and E2E) back 893 Gherkin scenarios, and the repo's own `feature_traceability.py check` passes with 0 warnings. `feature_traceability.py` links **854 of 893 scenarios (96%) to a test**. The 88% precision figure from the manual read at `2f16868` (409 of 466) has not been repeated, so treat it as historical. The other 39 are `@pending` with no automation: 0 `@smoke`, 9 `@core` and 30 with no priority tag, spread over 11 epics (2 in EPIC-13). Eleven of the 854 are automated only by Gherkin steps, which run only in the browser tier. The scanner (`test_strategy_scan.py`) reports no mis-covered scenario and no test outside a CI gate. The earlier manual read at `2f16868` found 16 mis-covered scenarios; the detail tables below are that historical read.

**Overall effectiveness: good on breadth and money correctness, weak on proof.** Nothing measures line or branch coverage. Mutation testing samples 58 curated faults in 18 of about 300 source files and does not gate PRs. The scanner now finds no test outside a CI gate (seven at `2f16868`). Fixed waits fell from 41 to 2 `wait_for_timeout` calls, both in the shared Flutter helper, and 2 `time.sleep` calls remain in `e2e/support/stack.py`. The 89 wall-clock reads of `2f16868` were not re-measured.

| Layer | Tests | Runs in CI | Strength | Main gap |
| --- | --- | --- | --- | --- |
| Rust backend (unit + integration + DB) | 678 | 678 (70 via `rust-db-test`) | Money rules, RLS tenant isolation, state machines | 6 never run; `is_err()`-only error checks; env-var races |
| Flutter frontend | 366 | 366 | Widget + Decimal money behaviour | 13 untagged files invisible to `--area` runs; no coverage numbers |
| Browser E2E (pytest + Playwright) | 322 | 301, plus 21 in `test_linked_backend_suites.py` ignored in CI | Journeys per role, 8-way sharding | \~7 s median per test (`2f16868`, not re-measured), 2 fixed waits, 39 pending scenarios (7 tagged `@layer:gui`) |
| Harness / tooling (Python) | 410 | 410 (6 env-conditional, all met in CI) | Lints, traceability, report tooling | Validates tooling, not product |
| Mutation (nightly) | 58 mutants | Nightly, not on PRs | 96.6% kill rate on sampled faults | 18 files targeted; \~24 min; no PR signal |

**Top five actions**, detailed in the master plan below:

1. Add `sale_clearance_tests` to the `rust-db-test` gate, and run the `e2e` cargo feature tests in CI. That brings 5 never-run tests and 2 scenarios back.
2. Make the traceability check fail on links to non-running tests, whole-file wrappers and file-level comments, not just missing links.
3. Turn on line and branch coverage (cargo-llvm-cov, `flutter test --coverage`, coverage.py), plus a changed-lines gate.
4. Move business-rule checks down the pyramid. Use a few deep journeys plus API-level scenario tests instead of more 7-second browser tests.
5. Add a PR mutation diff on changed files only, and keep the full catalogue nightly.

# Strategy

## Governance: one strategy, fifteen documents retired or narrowed

This document is the single test strategy for SitePulse. It absorbs 15 testing documents (about 2,700 lines) that had drifted apart. Each one is merged here, kept as a narrow reference that this strategy points to, or marked retired (its text stays behind a banner until roadmap phase 1 removes it). A change to how SitePulse is tested starts with an edit to this document.

| Document | What it held | Disposition |
| --- | --- | --- |
| `docs/testing/TEST_PLAN_AND_EXECUTION_MATRIX.md` | Five principles, 6 functional areas, 6 execution cases | **Merged** (Principles, Lanes). The area map stays executable in `run_tests.py --area` |
| `docs/testing/GUI_TEST_PLAN.md` | GUI-xx-nn scenario and selector catalogue, API data builders | **Narrowed** to the catalogue and data builders; historical execution notes removed |
| `docs/testing/GUI_AUTOMATION_PLAN.md` | Plan to build the browser suite (phases 0–4 done) | **Retired** (banner now; removed in roadmap phase 1): complete |
| `docs/testing/GUI_COVERAGE_GAPS.md` | Superseded 2026-11-07 gap report | **Retired**; current state is in this strategy and CI reports |
| `docs/testing/journey-plan/` (3 files) | Fixtures F0–F7, ledger invariants, isolation and teardown contract | **Kept** as the test-data reference (Test data section) |
| `docs/testing/TEST_PLAN_EPIC_10_CAPITAL_EXPENDITURE.md` | EPIC-10 RTM, boundary partitions, teardown | **Narrowed** to its boundary data dictionary; the RTM is superseded by `.specify/features` traceability |
| `docs/testing/test-coverage-assessment-2026-11-10.md` | Point-in-time assessment | **Retired** (banner now; removed in roadmap phase 1): superseded by the assessment here |
| `docs/testing/mutation-testing-analysis.md`, `mutation-testing-ci-integration.md` | First mutation run; two-tier CI design | **Retired** (banner now; removed in roadmap phase 1); the design is adopted in Quality gates |
| `docs/testing/mutation-coverage-improvement.md` | Live mutation score and 8 catalogue candidates | **Kept** as the mutation backlog |
| `docs/testing/cucumber-serenity-migration-analysis.md` | Pilot arms A and B, results | **Decided** (Reporting): pytest-bdd stays canonical; arm B archived |
| `docs/testing/test-reporting-pages-analysis.md` | One Pages dashboard for all suites | **Merged** (Reporting) |
| `docs/engineering-process/test-time-analysis.md` | Measured CI time, steps A–N | **Merged**: done steps recorded, open steps in the roadmap |

Retired reports are either removed or replaced with a short pointer to the current source of truth.

Editing this strategy is operator or interactive work. Durable-harness workers read it through AGENTS.md but cannot write it (it is a protected path, like the gate catalogue); a worker whose change needs a strategy update reports that as a residual risk.

Still authoritative and aligned to this strategy: `AGENTS.md` rules 3, 12 and 13, `.agents/rules/test-execution-records.md`, `.specify/agents/tester-agent.md` and `.specify/constitution.md`. The `docs/quality/` reports (security, code and database flaws, throughput, observability) are inputs: every open finding there gets a regression test id, and the observability SLOs become performance-test thresholds.

**Conflicts between the old documents, resolved:**

| Topic | What the documents said | Decision |
| --- | --- | --- |
| Scenario source | 83 GUI scenarios (gaps doc), "96 scenarios" (matrix), 466 Gherkin scenarios (`.specify/features`) | `.specify/features` is the only scenario catalogue; GUI ids map onto SC ids |
| Known defects | 28 to 43 strict xfails across the docs | Code has 0; every future xfail needs an open issue (Quality gates) |
| When the browser suite runs | Matrix: nightly only, merge gate without GUI. CI: full suite on every PR | The lanes in this strategy: smoke and core on PRs, everything on master, edge nightly |
| Selection unit | 6 areas (matrix), 13 epics (features), area markers (pytest) | Epics are the traceability unit; areas are the local selection unit, mapped by `impact-map.json` |
| E2E duration | "\~15 min", "15–20 min", 27 min CI | Measured: 8 shards of 5–7 min; whole run 11.5 min (run 129) |
| Recorded runs | Required per task (older docs) vs a switch that is off (AGENTS.md rule 13) | CI artifacts are the evidence; committing recorded runs stays off |

## Principles

Ten rules govern every test, gate and report. Each is enforceable by a gate, a lint or a review checklist, and the enforcement is named.

1. **A scenario is verified only by evidence.** Evidence means a named test that runs in CI, asserts the rule, and passed on the commit. A `covers:` line alone is a claim. *Enforced by the evidence-based traceability check.*
2. **Real toolchains, no silent passes.** A missing tool, database or env var fails or skips loudly; it never returns early as PASS. Skipped gates are reported, never counted. *Enforced by the test-quality lint and `run_tests.py` reporting.*
3. **Exact money, everywhere.** Decimal to the kuruş, HALF_EVEN (banker's rounding, `round_money` / `roundMoney`), the same cases (including the `rounding_midpoint_cases` table) in Rust and Dart from `harness/fixtures/financial_cases.json`. *Enforced by the `money-fixtures` gate and the Financial Precision Gate in the constitution.*
4. **Test each rule at the cheapest layer that can prove it.** Browser tests prove journeys, not arithmetic. *Enforced by review and by the levels table below.*
5. **One rule, one test case, one precise assertion.** Assert the value, id, variant or status code, not that "something" happened. *Enforced by the lint: no `is_err()`-only, unwrap-only or wait-only tests; at most 3 scenarios claimed per test.*
6. **Determinism.** Injected clock and config (a backend test whose data names a fixed date or month pins the state clock with `support::clock_at`), named starting states, no fixed sleeps, no process-env mutation, no shared mutable data between tests. A page object waits for the app to report a final server answer (such as `resident_dashboard_ready`), never for a widget that also renders as a placeholder. *Enforced by the lint and the flake report.*
7. **Known defects stay visible.** A known defect is a strict xfail with an open issue id, never a skip or a deleted test: `pytest.mark.xfail` in the browser suite, `pending(issue, …)` in Rust (`backend/tests/it/support/mod.rs`). Product gaps keep their scenario `@pending` with the gap named. *Enforced by `xfail_strict = true`, the helpers failing once their check passes, and `closed_issue_warnings` (browser suite only).*
8. **Fast feedback first, full proof before merge.** PRs run what can fail because of the change, plus smoke. Master runs everything. Nightly runs the slow and the sampled. *Enforced by the lanes.*
9. **Measure test strength, not test count.** Changed-lines coverage, mutation score and verified-scenario share are the headline numbers. *Enforced by quality gates and KPIs.*
10. **Never weaken a gate to go green.** Gates change where, when or how often a test runs, never whether it can fail (AGENTS.md rule 12). *Enforced by review and `test_run_tests_groups.py`.*

## Test levels and ownership

Each layer proves one kind of claim, and a rule belongs to the lowest layer that can prove it. The domain layer is highlighted because that is where SitePulse's hardest rules (who owes what, split by date and role) should be exhausted, with the property and model-based tests added in this strategy.

```mermaid
flowchart TB
    E2E["Browser E2E journeys · 301 tests<br/>a user can finish the job, per role"]
    API["API and system checks · OpenAPI + api-system<br/>contract, authorisation, tenant scoping"]
    DB["PostgreSQL integration · 68 tests<br/>constraints, RLS, rollback, concurrency"]
    FL["Flutter widget and use case · 366 tests<br/>the UI shows exact values and states"]
    RI["Rust service integration · 401 tests<br/>rules across services and the HTTP layer"]
    RD["Rust domain unit and property · 204 tests<br/>every money and liability rule, exhaustively"]
    ST["Static gates · 14 Python lint/traceability gates + clippy + analyze<br/>architecture fitness, tenancy, money parsing, security"]
    E2E --- API --- DB --- FL --- RI --- RD --- ST
    style RD stroke-width:3px
```
Across every layer: scenario traceability (893) · mutation testing (58 mutants) · changed-lines coverage.

Ownership follows the harness roles. The developer role writes domain, service and widget tests with the change. The tester role (`.specify/agents/tester-agent.md`) owns `.specify/features`, E2E steps and tests, boundary cases and mutation probes. CI owns evidence. Nobody owns a test that runs in no lane: it is deleted or given a lane.

**Monthly dues collection (cross-layer example):** The Flutter test checks the exact IDs and period sent from the row and verifies the refreshed paid status. Backend tests check those IDs against stored receipt allocations, reject stale or mismatched selections, and verify that a bank transfer naming a month leaves the other month's balance intact.

EPIC-04 PostgreSQL coverage verifies that unknown flats leave the invitation usage count unchanged and that approval resolves legacy block aliases without creating inventory (SC-04-03-07 and SC-04-05-04). The browser invitation tests provision vacant flats before submitting applications.

## Strategy for complex business cases

SitePulse's hard cases are combinations: who is liable (owner, tenant, joint) × expense type (operational, capital) × occupancy state × date (mid-month handover, month end, closed period) × tenant. Hand-written examples can't cover that space. Test the rules exhaustively below the UI, then prove a few deep journeys end to end.

**Put each kind of check in the cheapest layer that can prove it:**

| What is being proved | Layer | Technique | Already in the repo |
| --- | --- | --- | --- |
| A money rule (split, proration, fee, apportionment) | Rust domain unit | Decision tables plus property-based invariants | `financial_fixtures` shared Rust/Dart, `heat_share`, `installments` |
| Who pays what for each combination | Rust domain + Dart use case | **One decision table** (liable party × expense type × occupancy × payer) loaded by both languages, one row = one case id | Partly: `financial_fixtures` covers amounts, not liability |
| State changes over time (occupancy, periods) | Rust domain | **Model-based testing**: deterministic generated command sequences against the state machine and a tiny reference model, with invariants checked after every step | `occupancy_state_machine_tests` |
| Closed-period payment and accrual refusals | Rust service integration; PostgreSQL for the in-transaction guard | Assert the exact RC/rule identifier and allowed alternative, prove refused mutations leave ledger state unchanged, preserve the open-period arrival date for penalty rewind, and retain a separate bank value date for closed-period receipts | `billing_period_lifecycle_tests`, `reconciliation_assignment_tests` (SC-07-12-02, -04, -95, -96, -97, -98; plus SC-13-09-07 manual assignment and 404/422 negative-path confirmation tests), `db_closed_period_payment_tests` (SC-07-12-95: a close that commits after the in-memory check) |
| Manual payment refusal feedback | Flutter controller unit; pending UI scenario | Assert a permission refusal becomes the localized message; verify the on-screen refusal separately | `payment_tracking_and_aging_test.dart`; SC-13-04-21 pending |
| Period-close reconciliation (C5) | Rust service integration and PostgreSQL | Check that unmatched and pending-approval bank lines block close without an active bank account, and that approved lines clear C5 | `billing_period_lifecycle_tests`, `db_period_close_bank_tests` (SC-07-12-67) |
| Fiscal year start month and locked-year reopen | Domain unit; Rust service integration; PostgreSQL for the billing-activity guard | A start-month change is free only before any year or billing period exists, an invalid stored month is an error, and a locked-year reopen is refused when requested | `fiscal_year` unit tests, `billing_period_lifecycle_tests` (SC-07-12-50, -51), `db_fiscal_year_settings_tests` (SC-07-12-49) |
| Persistence invariants and RLS | PostgreSQL tests | Direct SQL constraint checks, two-connection concurrency, fault injection | `db_*` tests, `MUT-DB-002` control |
| Month-close checklist summary | Flutter widget | Assert the passed count and the deferred prerequisite wording when closing multiple months | `dues_period_close_dialog_test.dart`; SC-07-15-09 |
| Fiscal year documents and audit actions | Flutter widget | Verify role visibility, year-end and unit PDF delivery, audit signature, dissent-note validation and PDF delivery, and independent fiscal-year and audit-board settings updates | `fiscal_year_documents_test.dart`; SC-07-20-09, SC-07-24-07 through SC-07-24-09 |
| API contract and authorisation | API system check + OpenAPI/Flutter lint + nightly tenant contract | Live router OpenAPI must match the committed contract; every literal Flutter `/api/v1/...` call must exist in it; every tenant-applicable operation is classified with runtime evidence; cross-tenant resources must remain scoped | `openapi_tests.rs`, `openapi_flutter_contract.py`, `api_system_check.py`, `tenant_operation_inventory.py`, `test_tenant_contract.py` |
| UI shows the right thing | Flutter widget | Shared Rust serde JSON goldens parsed by Dart `fromJson`; exact Decimal values | `contract_golden_test.dart`, 366 existing widget tests |
| A user can finish the job | Browser E2E | One deep journey per role, plus `smoke` per epic | J-01 to J-19 journeys |

The E2E web bundle includes CanvasKit locally (`--no-web-resources-cdn`) so browser startup does not depend on a third-party CDN being reachable.

**Seven techniques for the hard cases:**

1. **Ledger oracle after every journey step.** Journey stages check the detailed ledger invariants in §4. The autouse E2E/API pytest fixture also asserts that `v_integrity_violations` is empty after each test, so invariant regressions surface even outside journey scenarios.
2. **Refusal audit is separate from financial mutation.** A refused period close leaves the period and ledger unchanged while recording `DUES_PERIOD_CLOSE_BLOCKED` with outcome `DENIED`; assert both properties independently in the period status matrix.
3. **Calendar matrix on the injectable clock.** Run accrual, due-day, late-fee and period-close rules over frozen dates: the 28th to 31st, February in leap and non-leap years, 23:30 and 00:30 at UTC+3, back-dated entries just inside and outside the window. The `e2e` clock already supports this; use it at the API layer, not the browser.
4. **Model-based occupancy and ownership.** Generate sequences of move-in, move-out, handover, sale and reversal, including same-day handovers. Assert no gap or overlap in liable periods and that a split never gains or loses a kuruş. This covers SC-13-03-07 and -09 once the product gaps close (SC-13-03-06 is automated).
5. **Concurrency and idempotency.** Two PostgreSQL connections with a barrier: two payments on one unit (SC-05-02-01), double approval of one statement line (SC-13-09-07), concurrent accrual of one period. Assert one committed result and one clean rejection.
6. **Fault injection at the persistence boundary.** A failing repository or pool wrapper (or the `fail` crate's failpoints) in DB tests. Assert full rollback of occupancy, household and settlement (SC-13-03-14).
7. **Volume and tenancy at scale, nightly.** Seed 50 sites × 200 units with the 88-unit onboarding fixture as the template. Time key API calls against a stated SLO, and run the cross-tenant id fuzz from the API row above.

## Test data, fixtures and environments

Every test starts from a named, versioned state, not from data it invents. The journey plan already defines the model. This strategy makes it the rule for all layers.

| Asset | Source of truth | Used by | Rule |
| --- | --- | --- | --- |
| Starting states F0–F7 (empty site to residents added after accruals) | `docs/testing/journey-plan/README.md` §3 | E2E journeys today; API and DB tests next | A new test names its state (`Given the site is in state F5`) or declares one small boundary fixture next to it |
| Reference data (clock 2026-11-19 12:00 Europe/Istanbul, tariffs, due day, KMK 5% late fee) | journey plan §2 | All layers | Expected amounts are written as literals in the scenario, never recomputed by the test |
| Ledger invariants | journey plan §4 and `v_integrity_violations` | Journey stages and autouse E2E/API pytest teardown | Detailed balance checks run at journey checkpoints; the database view must be empty after every E2E/API pytest test |
| Money cases | `harness/fixtures/financial_cases.json` | Rust `financial_fixtures.rs`, Dart `financial_fixture_test.dart` | Add the liability decision table here so both languages run it |
| Boundary partitions for capital dues | `TEST_PLAN_EPIC_10_CAPITAL_EXPENDITURE.md` §3 | Property tests | Generators draw from these partitions |
| API data builders | `e2e/support/api.py` (listed in `GUI_TEST_PLAN.md` §4) | E2E arrange steps | Seed through the API or SQL, never through screens, except in the one UI test per flow |
| PM scenario presets `F0`–`F10_GOVERNANCE` and the Workbench | `scripts/pm_scenarios` (`REFERENCE_CLOCKS`, `EXPECTED_TOTALS`, `EXPECTED_UNIT_BALANCES`, `PM_CHECKLISTS`, `PERSONAS`) | E2E seeder, `pm_workbench.py`, Workbench Web UI, manual sessions | One catalogue for automation and people: expected totals are literals in the preset, the cheat sheet is generated from it, and [PM_TEST_PLAYBOOK.md](PM_TEST_PLAYBOOK.md) quotes it rather than restating it |
| Clock | `e2e` cargo feature clock | Backend, E2E | One `Clock` trait injected everywhere; no `Utc::now()` / `DateTime.now()` in tests |

**Isolation.** Each scenario attempt gets its own site (`e2e-<run>-<shard>-<attempt>`, journey plan §5). Each PostgreSQL test gets its own database, created from a migrated template. Teardown must work from a half-built state (`test_teardown_works_after_half_built_state` already proves this).

**Typing into Flutter web.** E2E text entry goes through `fill()`, or `fill_input()` for an `<input>` that carries no test id such as the date picker's, both in `e2e/support/flutter.py`. They type only once Flutter has attached its `input` listener to the field, blurring and focusing again when it did not, and retry the entry until the app keeps the value. Text typed earlier stays in the DOM input and reads back correctly while the app holds nothing (#520), so a DOM value is not proof of entry. Contexts a test creates itself call `track_text_connections` before loading the app.

**Page guard and backend 4xx (#1363).** The autouse `page_guard` fixture in `e2e/conftest.py` fails a browser test on an uncaught page error, any backend 5xx, a 403 `PASSWORD_CHANGE_REQUIRED`, and any backend 4xx the test did not declare. A test that provokes a client error on purpose says so with `@pytest.mark.allow_client_errors(...)` (registered in `e2e/pytest.ini`, matched by `e2e/support/client_errors.py`): an `int` status (`409`), optionally narrowed with `url=<regex>`, or a regex over `"<status> <METHOD> <url>"`. Keep the allowance as narrow as the behaviour under test (status plus URL); a bare marker is rejected, and a 4xx that is not the point of the test is an application bug to fix, not to allow. Every 4xx is still recorded in the JUnit `client_errors` property, allowed or not. `allow_server_errors` and `allow_password_gate` keep their meaning.

**Hang bound.** `pytest-timeout` limits each test body. Because its signal cannot free a browser call, a fixture setup or a teardown that never returns, `e2e/support/hang_guard.py` arms a watchdog for the whole runtest protocol — setup, call and teardown, with an allowance for the first setup of a lane to build the stack — and again for the session finalizers after the last test. It ends the pytest process at the deadline and prints every thread's stack. The rest of that lane does not run; the job fails and keeps its artifacts. With no `junit.xml` written, the hung test is named in a job error annotation and in `.artifacts/hang-guard.json`.

**Environments.** Local runs use `run_tests.py`. CI uses the GitHub service PostgreSQL. Each browser shard downloads the debug backend and `web-e2e` bundle produced by the workflow's `build-e2e` job. Real Google OIDC, the SMS provider and the live bank are replaced by in-repo fakes with recorded contracts, so their scenarios can run instead of staying skipped or pending.

**Dedicated local test database (Docker only).** Docker is enough: the tooling runs SQL through `docker exec`. Create a dedicated test container once; its password is random and lives only in the container's environment:

```bash
POSTGRES_PASSWORD=$(python3 -c 'import secrets;print(secrets.token_hex(24))') docker run -d --name sitepulse-test-pg \
  --restart unless-stopped -p 127.0.0.1:55440:5432 -e POSTGRES_PASSWORD -e POSTGRES_USER=sitepulse_user \
  -e POSTGRES_DB=sitepulse -v sitepulse-test-pg-data:/var/lib/postgresql/data postgres:16-alpine -c max_connections=300
```

Then run `SITEPULSE_PG_CONTAINER=sitepulse-test-pg python3 apps/development-time/SitePulse/scripts/run_tests.py --from-dev-container --changed --base origin/master --summary`. `--from-dev-container` reads the connection settings from that container, so no `DB_PASS` or `.env` is needed.

## Execution lanes and CI

CI already went from about 27 minutes in one sequential job to 11.5 minutes (run 129). That came from parallel gate groups, cache-on-failure, lints first, 8 duration-balanced E2E shards and dropping the duplicate wrapper suites (time analysis steps A–E). PRs now run `smoke` and `core` plus any epic selected by `impact-map.json`; shared-code changes still run the full browser suite. Docs-only PRs skip the browser build and shards. Master runs the full suite, and nightly runs `edge`. The lanes below decide what runs when. The table after them tracks the speed-ups, with time-analysis step letters where one exists.

The Rust/database CI job is skipped only when a pull request diff contains Flutter paths exclusively. The Flutter job remains unconditional because it also runs shared money fixtures; the Rust lane remains enabled for unknown diffs, shared paths, and all pushes to `master`. If base-diff selection fails or returns no paths, CI selects Rust. Lints and the required `verify` check always run.

The backend Cargo build, Clippy, format, unit, integration and documentation gates run with `--workspace` (and `cargo fmt --all`). This includes the domain, application, database and HTTP adapter crates; invoking Cargo only for the compatibility backend package would build its dependencies but skip their unit tests. `architecture_fitness_lint.py` also validates the Cargo crate graph and Dart Pub workspace edges on every PR. API contract gates compare the live router OpenAPI document with the committed contract, check literal Flutter API paths, and parse shared Rust serde JSON goldens with Dart `fromJson`.

Area-specific Rust library tests use `cargo nextest run --workspace --profile area-unit --lib` with a test filter for the selected modules. Each filter uses `(^|::)name::` boundaries so a module such as `iban` cannot select `virtual_iban`, or `clock` select `wall_clock`. The `area-unit` profile writes its JUnit report to `target/nextest/area-unit/area-unit-junit.xml`, separate from the integration report produced by the `ci` profile. The change-selection map covers every file-backed declaration in `sitepulse-domain/src/domain/mod.rs`; tests resolve `#[path]` aliases and directory-backed modules and require each source file to map to a functional area or to the explicit core-only list. The declaration parser is scoped to this declaration-only `mod.rs` input and is not a general Rust lexer for character literals or raw strings.

The once-daily nightly run cannot reliably match the commit most recently published to Pages when master receives multiple updates in a day. The accessible issue-description name (`SC-01-04-04`), tenant membership resource reads (`SC-10-01-03`) and the auditor closing-pack site scope (`SC-07-14-09`) therefore also run in the main `core` lane, where each report carries the tested commit, workflow run and attempt. Their broader accessibility and tenant-authorization suites remain in the nightly matrix.

Targeted PR lanes trade early cross-epic coverage for speed: a regression outside the selected epic tests may only be caught by the full E2E suite on master. When a master E2E run fails, the author of the merged change owns triage and a fix or revert; maintainers coordinate when several changes may be involved.

### Lanes: what runs when

| Lane | Trigger | Runs | Blocks merge | Target |
| --- | --- | --- | --- | --- |
| Local pre-push | Developer and agents | `run_tests.py --changed --base origin/master --summary` (add `--skip-db` without PostgreSQL): all lints (harness self-test only when `harness/` or `scripts/` change), Clippy and Flutter analyze when their sources change, affected Rust, Flutter by tag. The full suite is left to CI | No | Under 3 min with a warm build; a cold Rust build takes longer |
| PR | Every push to a PR | All lints; Rust unit, integration and DB except Flutter-only diffs; Flutter and money fixtures; E2E `smoke or core` plus impact-map picks; changed-lines coverage (Rust and Flutter); mutation in-diff (report-only first) | Yes, except mutation | Critical path 30% below today's measured baseline |
| Merge to master | Push to master | Everything in PR plus the full E2E suite and Python harness/scripts coverage (`coverage.py`); records evidence and updates traceability | Reverts on red | As today |
| Nightly | 03:30 UTC | Full mutation catalogue; E2E `edge`; mobile viewport; calendar matrix; volume and tenancy fuzz; flake report | Opens issues | Under 45 min |
| Release candidate | Tag | Full suite on a clean environment, cross-browser smoke, accessibility smoke | Yes | n/a |
| Agentic screen-based journeys | On demand and after a run's findings are fixed; automated triggers planned | Agents walk the [journey plan](po-journeys/JOURNEY_PLAN.md) in a browser, score execution and experience, and file issues | No | The full plan per run |

| # | Area | Today | Change | Expected effect |
| --- | --- | --- | --- | --- |
| 1 | E2E setup | Each of the 8 shards installed Rust and Flutter, compiled the backend with `--features e2e`, and restored or built the web bundle | Implemented in #375. One `build-e2e` job builds the backend binary and `flutter/build/web-e2e` once and uploads them. Shards download and run both artifacts. | Removes 7 redundant compiles per PR |
| 2 | E2E per-test cost | Median 6.9 s per test, 20–30 s per journey; every test signs in through the UI | Playwright `storage_state` per role, created once per worker. Seed data through the API or SQL fixtures (F0–F6), not through screens. Keep one UI sign-in test per role | Typically 30–50% off GUI test time |
| 3 | Fixed waits | 2 `wait_for_timeout` calls (50 ms and 100 ms) in `e2e/support/flutter.py`, down from 41 at `2f16868` | State-based waits (`expect`, `wait_for_response`) where the helper can use them | Removes the last timing waits from the shared helper |
| 4 | Shard balance | 1 min 52 s spread between shards. Balancing used local recorded runs, which hold only 115 of 250 E2E tests | Master CI ingests JUnit durations from every shard into a cache-backed `e2e_shard.py` store; PR shards restore the latest master store | Shard assignments use recent CI timings and converge |
| 5 | Risk-based lanes | `smoke`/`core`/`edge` markers are declared as P0/P1/P2 but CI ran everything on every PR | **PR**: lint, unit, integration, DB, Flutter, E2E `smoke or core` plus tests from affected epics. **Merge to master**: the full suite. **Nightly**: `edge`, the full mutation catalogue, mobile viewport, flaky tests and random journeys | Faster PR feedback; full coverage still runs |
| 6 | Change-based selection | `run_tests.py --changed` and `.specify/features/impact-map.json` existed but CI did not use them | `ci_e2e_plan.py` runs `feature_traceability.py affected`, skips E2E for PRs with no behaviour paths, and skips Rust only for Flutter-only diffs; shared code changes retain broad coverage | Docs-only PRs skip E2E build and shards; Flutter-only PRs skip Rust/database |
| 7 | Rust test runner | `cargo test` over 41 separate integration-test binaries | `cargo nextest` (parallel per test, JUnit, retries reported as flaky) and merge `tests/*.rs` into one `tests/it/` crate with modules | Fewer link steps; nextest is commonly 2–3× faster on many-binary suites |
| 8 | PostgreSQL tests | Each test creates a throwaway database and migrates it; 4 threads | Migrate and seed once into a template database per nextest run, then `CREATE DATABASE … TEMPLATE …` per test; keep four concurrent DB tests | Per-test setup clones the migrated seed instead of rerunning migrations |
| 9 | Mutation on PRs | Nightly only, about 24 min; a survivor stops the aggregator before it publishes | PR job: `cargo-mutants --in-diff` on changed `domain/` and `services/` files, 10-minute cap, non-blocking at first. Fix the aggregator to publish before failing | Mutation signal while the author is still on the change |
| 10 | Retries and evidence | Flaky failures look like real failures | `pytest-rerunfailures --reruns 1` reported as FLAKY, never PASS; the flake rate feeds quarantine (suggestion 10) | Fewer red reruns without hiding flakes |
| 11 | Backend profile (F) | E2E compiled a release backend next to the debug build every other gate uses | Implemented in #375. The shared E2E backend uses Cargo's dev profile. | Avoids release compilation and retains the dev profile's optimized password hashing |
| 12 | Long journeys (N) | The 111 s auditor journey sets the floor for any shard | Split journeys into checkpointed stages sharing one fixture, or run the full chains in the master lane only | Shards can shrink below 2 minutes each |
| 13 | Post-merge evidence (M) | Recording repeated gates and acceptance checks on its own runner | Reuse same-attempt gate and acceptance results for every task | Shorter master post-merge time |

The Rust CI job also validates every `rust:lib::…` acceptance ID against `cargo nextest list` after the Rust gate has built and tested the library. This compares the full compiled module path, including re-export and `#[path]` modules, and rejects missing or ignored tests before merge. It reuses the already-built test binaries, so it adds an inventory command rather than another Rust build. This guards against the task-06 module-path drift corrected in [#775](https://github.com/gurkanindibay/ai-powered-engineering/pull/775); implementation is tracked in [#779](https://github.com/gurkanindibay/ai-powered-engineering/issues/779).

Keep two things exactly as they are: the parallel gate groups with the guard test that fails if one is dropped, and cancel-in-progress for superseded PR pushes.

### Manual and exploratory testing (PM lane)

The manual lane answers a question no automated lane answers: **can a person do this job on this build?** It is a usability and sanity lane, not a verification lane. The walkthroughs, the six complexity packs and the 15-minute release smoke live in [PM_TEST_PLAYBOOK.md](PM_TEST_PLAYBOOK.md), which is the entry point for anyone testing by hand.

| Concern | Rule |
| --- | --- |
| Tooling | [`scripts/pm_workbench.py`](../../scripts/pm_workbench.py) starts the local stack and seeds a preset; [`scripts/pm_workbench_web.py`](../../scripts/pm_workbench_web.py) serves the Workbench Web UI (`:9095`) with the scenario gallery, cheat sheet, Time Machine, companion files and bug-bundle export; [`scripts/pm_ledger_health.py`](../../scripts/pm_ledger_health.py) scores a seeded site against the twelve ledger invariants |
| Starting state | Always a named preset from `scripts/pm_scenarios` (`F0`–`F10_GOVERNANCE`), the same catalogue the E2E seeder uses, so a cheat sheet cannot drift from the suite. The playbook's copies of those numbers are themselves checked by `harness/tests/test_pm_playbook.py` |
| What it can prove | That the build is usable, that the documented numbers appear on screen, and that a defect reproduces on a known state |
| What it cannot prove | That a rule holds. A manual pass is one observation on one site; the evidence of record stays the scenario and its named CI test (principle 1) |
| Output of a failed session | A bug bundle (preset, clock, site, redacted roster, ledger-health scorecard, correlated `request_id`/`trace_id` fields) attached to an issue, plus the checklist line that failed |
| Closing the loop | The defect gains a Gherkin scenario in `.specify/features/` and a test in the cheapest layer that can prove it. A manual pass alone never marks a scenario verified. |
| Cadence | The 15-minute release smoke before a release-candidate tag or a stakeholder demo; exploratory sessions whenever a change touches money, dates or occupancy |

The manual lane reads the same reference clock, the same expected totals and the same invariants as the automated lanes, so a disagreement between them is itself a finding: either the product drifted from the catalogue or the catalogue is stale.

### Usability gate (UT-1–UT-4)

Four rules decide when a slice may reach real sites: people who have not been trained on SitePulse must finish the slice's tasks unaided, inside the friction budget. The runnable kit lives in [USABILITY_TEST_PROTOCOL.md](USABILITY_TEST_PROTOCOL.md); it names the participants, the seeded starting state, the task scripts, the pass rule and the finding template.

| Gate | Session | Releases |
| --- | --- | --- |
| UT-1 | Late cash payment for a closed month, blocked auto-close cleared and the month closed | Slice 2 ([#1003](https://github.com/gurkanindibay/ai-powered-engineering/issues/1003)) |
| UT-3 | The same group closes a year through the recorded assembly approval | Slice 3 ([#1009](https://github.com/gurkanindibay/ai-powered-engineering/issues/1009)) |
| UT-4 | A closed-month move-out and responsibility transfer | Slice 6 (no issue opened yet) |

A failed task becomes an issue against the rule or screen that caused it, and the slice waits for it. A pass is a release gate only: it never marks a scenario verified, so the usability scenarios stay `@pending` until a named CI test proves the rule.

The nightly dues checkout click-budget test seeds an overdue charge before login so it measures the dues-payment flow.

### Agentic screen-based journey tests

A test level of this strategy: an agent plays a product owner, operator or resident and walks SitePulse in a real browser, one goal-based journey at a time. It answers the question between the scripted E2E suite and human sessions: **does each job get done on screen, and how good is it to do?**

| Concern | Rule |
| --- | --- |
| What runs | The active journeys of the [catalogue](po-journeys/README.md) (readable form: [JOURNEY_PLAN.md](po-journeys/JOURNEY_PLAN.md)): site manager, resident, accountant, auditor, SaaS admin and the cross-role chain |
| Where results go | One folder per run under [po-journeys/runs/](po-journeys/README.md#results), never edited after the run closes; [HISTORY.md](po-journeys/HISTORY.md) is generated from them |
| When journeys change | A change to goal, persona, preset or stages raises the journey's revision; removed features retire the journey. Scores compare only at the same revision |
| How it runs | The loop in [.agents/rules/agentic-journey-testing.md](../../../../../.agents/rules/agentic-journey-testing.md): walk, check the facts, file issues, post a summary, continue until the plan is done |
| Who fixes | Never the tester. A run only tests and files; unclear requirements are decided, and reported apart from defects |
| Starting state | Each journey names a persona, a `pm_scenarios` preset, viewports and the `@SC` IDs it touches; expected money comes from the preset, never typed by hand |
| Scores | Execution 0-100 (mostly facts) and experience 0-100 (rubric in `e2e/agentic/rubric.yaml`); the run's UX grade is the mean experience score |
| When | From time to time on demand: a full run after a round of fixes, a release or before PM walkthroughs and usability sessions; a targeted run for a changed area. Automated triggers are planned (#1439) |
| Merge gate | None. LLM judgement is not deterministic |
| What it cannot prove | That a rule holds: an agent pass never marks a scenario verified (principle 1) |
| Closing the loop | A confirmed defect becomes an issue and, when fixed, a deterministic test in the cheapest layer; a UX finding names its `UX-xx` rule |
| Latest run | [2026-12-24 retest](po-journeys/runs/2026-12-24-5010196d/SUMMARY.md): 45 journeys, UX grade 64/100, execution 85/100, with [ambiguities](po-journeys/runs/2026-12-24-5010196d/AMBIGUITIES.md) reported apart; a [gap run](po-journeys/runs/2026-12-24-5010196d/gaps/SUMMARY.md) covered bank imports, second-person approvals and phone screens |

The runner (`scripts/po_journey_run.py`, charters in `e2e/agentic/journeys/`) supports headless Chromium and a visible Chromium window. The interactive driver pauses at each step so an operator can take over and return control. It does not integrate with the Claude Desktop Browser pane. Runs require Claude CLI access and the E2E Playwright installation. The default run cap is the sum of the selected journey and viewport token budgets. Use `--token-budget` to override it. Operator takeovers do not consume agent action attempts. The design and rollout are in [AGENTIC_PO_JOURNEY_TESTING_PLAN.md](AGENTIC_PO_JOURNEY_TESTING_PLAN.md). Run `python3 scripts/po_journey_run.py lint` after editing a charter. Its browser reaches only the local Workbench and read-only font downloads from `fonts.gstatic.com`.

### Journey bug-class guards

Journey reruns find the same classes of bug on new screens, and a fix for one screen leaves the class open. These deterministic tests hold each class in the cheapest layer that can prove it. A new finding in one of these classes extends the guard in the same PR as its fix.

| Class | Guard | Layer and gate | Pending on |
| --- | --- | --- | --- |
| A flat's debt is the same on the manager dashboard, resident dashboard, both statements and the year-end statement, before and after a state reload | `db_journey_guards_tests` | PostgreSQL, `rust-db-test` | none |
| Every money movement has its ledger entry: payment, cancelled part-paid charge, later-year cancellation, exit refund (receivable 120, cash and bank 100/102, advances 340) | `db_journey_guards_tests` | PostgreSQL, `rust-db-test` | none |
| Turkish messages, notes and PDFs use comma decimals and print no stored enum code (`turkish_defects`) | `journey_turkish_text_tests`, `db_journey_guards_tests` | Rust service (`rust-test`) and PostgreSQL | #2179: `OWNER` in the transfer refusal and offset note; #2203: budget status `DRAFT` in the year-end pack |
| A moved-out resident reaches their debt through the statement and past units, is never told a flat that cannot be read owes nothing, and never sees `D:0` | `journey_moved_out_tests`, `flutter/test/moved_out_resident_journey_test.dart` | Rust HTTP (`rust-test`) and Flutter widget; home figures also in `moved_out_tenant_debt_test.dart` | none |

Not covered yet: the ledger guard does not drive reversals, vendor expense payments or capital disbursements through these journeys, and the text guard does not read receipt or period closing-pack PDFs.

When a tracked bug is fixed, its guard fails with "no longer reproduces": replace `pending` with a plain assertion in the fix PR.

## Quality signals and gates

Four signals measure whether the tests are strong, not just numerous. Each has one owner script, one lane and one threshold that tightens over the roadmap.

| Signal | Tool (exists / new) | Lane | Threshold now → week 12 |
| --- | --- | --- | --- |
| **Verified scenarios**: every non-pending scenario has a named test that runs in a CI lane, asserts, and passed on the commit | `feature_traceability.py check` (exists), extended with gate-awareness and CI case results (new) | PR, lint group | Report only → blocking; 409/466 → all non-pending |
| **Changed-lines coverage** | `cargo llvm-cov`, `flutter test --coverage`, combined with `diff-cover` on PR; `coverage.py` (Python harness/scripts) on master pushes only | PR (Rust & Flutter); master (Python) | Published → ≥ 80% on `backend/src/{domain,services}` and `flutter/lib` |
| **Mutation score** | `mutation_scenarios.py` with 66 curated mutants; PR runs use `run --changed BASE --direct-only --strict` | Tier 1 reports on PRs touching targeted files; tier 2 enforces strict verdicts nightly | 96.6% nightly → ≥ 95% on 66+ mutants, and no survivor on PR-changed files |
| **Test quality** | `test_quality_lint.py` with `test_quality_baseline.json` | PR, lint group | Baseline: 132 shortcut counts, 84 backend `Utc::now()` reads and 14 existing over-limit claims; target 10 or fewer shortcut counts, with no new over-limit claims |

**Mutation tiers** follow `mutation-testing-ci-integration.md`. Tier 1 runs only the mutants whose target file the PR changes (2–3 min for `dues_ledger.rs`, 0 s for unrelated changes). Its report includes per-layer outcomes and artifacts. The workflow checks out full history and compares the PR merge tree to the event base SHA. Tier 2 is the existing nightly matrix (Rust about 15 min, Flutter 3, Python 1, DB 3). The aggregator must publish its artifact before failing on a survivor. The catalogue grows with the 8 candidates in `mutation-coverage-improvement.md`, plus one probe per regression fix that exposes a new invariant.

**Known defects and flakes.**

- **Strict xfail** only with an open issue id in the reason. `known_issues.py` holds shared reasons. `closed_issue_warnings` fails the check when the issue closes.
- **Flaky tests** are measured from the last 30 recorded runs plus CI JUnit. Above 2% flips, a test is quarantined to the nightly lane with an issue and an expiry date of 14 days. Expired quarantine fails the build.
- **Reruns** are allowed once in the browser lane and are reported as FLAKY, never as PASS.
- **Hung tests** fail alone. `e2e/pytest.ini` gives every E2E test a 300 s limit (`pytest-timeout`, `signal` method, test body only), so a stuck browser call fails one test in minutes instead of holding a job until its 90-minute limit, as the WebKit nightly did in November 2026. The slowest real test takes about 85 s; a test that needs longer opts in with `@pytest.mark.timeout(n)`.

**The gate that never moves:** a skipped or deselected test is reported with its reason in every run summary, as `run_tests.py` already does for gates.

## Non-functional and security testing

The [nightly quality workflow](../../e2e/nightly/README.md) runs scheduled performance, accessibility, browser, mobile and tenant authorization checks. Each kind gets one owner check, one lane and a threshold taken from an existing document.

| Kind | Today | Check to add | Lane | Threshold source |
| --- | --- | --- | --- | --- |
| Static security | `security-lint` on every PR; `dependency_audit.py` weekly and on lock changes | Keep | PR / weekly | `security_lint_baseline.json`, allowlist expiry dates |
| Architecture fitness | `architecture-fitness-lint` (`scripts/architecture_fitness_lint.py`) in `run_tests.py --group lint` on every PR | Keep (per-file `--details` posted to PR job summary) | PR (`lint` group) | `scripts/architecture_fitness_baseline.json` (0 hard violations, non-increasing ratchets) |
| Security regressions | 17 findings in `SECURITY_ASSESSMENT.md`; S3, S4 and S7 are fixed but need runtime tests | One API test per fixed finding: production mode without `APP_ENV`, per-client and per-account lockout (S4, the PostgreSQL counter is still open), security headers and no public API docs in production | PR (API layer) | The finding's own acceptance text |
| Code and database flaws | `architecture_flaws_regression_tests.rs` covers flaws AF-01 to AF-10 and NV-01 to NV-07 in 5 tests; the 21 critical and high findings of the 2026-11-07 report have no single regression index | Every new flaw finding ships with a regression test id in the same PR | PR | `CODE_AND_DATABASE_FLAWS_REPORT.md` |
| Cross-tenant access | RLS DB tests, `tenant-lint`, `person-scope-lint`, and nightly OpenAPI contract checks; runtime evidence is mapped for all 151 tenant-reference and 57 implicit-scope operations | Map a runtime test (`e2e/<file>.py::<test>`) for every new tenant-applicable operation; the nightly inventory check fails on a missing or unresolvable mapping | Nightly | Zero access to another fixture site |
| Identity-table access | `person-scope-lint` on every PR: each `users`/`user_site_roles`/`persons` query names a site key or states `// person-scope: site\|person\|identity\|platform`; the audit is recorded in `docs/database/tenant-fail-closed-plan.md` | Keep the annotations on new queries; the gate fails an unnoted statement | PR | Every identity query is site-scoped, keys on a site-checked id, is a global identity lookup, or is a platform path |
| Input hardening | None through the UI | XSS, very long and Unicode input on every form (names, IBANs, amounts) at the API and in 5 key screens | Nightly | No 5xx; stored text renders escaped |
| Performance | 50 sites × 200 units from the fixture pattern | Time payment record, accrual batch, reconciliation and statement endpoints | Nightly | Observability SLOs: payment record under 800 ms at 99.9%, monthly accrual for all sites under 30 min, auto-match within 60 s |
| Ledger integrity | Ledger invariants in journeys; the view is queried in one tenant-isolation DB test | Assert `v_integrity_violations` is empty after every DB and E2E test | PR | 0 violations (P0 SLO) |

| Accessibility | axe-core on 10 screens with semantics enabled | Assert critical violations and missing accessible names | Nightly, then PR for touched screens | Zero critical violations |
| UX & Usability | Reusable Flutter widget UX harness (`flutter/test/support/ux_audit_harness.dart` + `flutter/test/ux_usability_audit_test.dart`, 14 screens × 12 viewport/theme/200%-scale cells), static audit CLI (`scripts/ux_usability_audit.py`), and nightly browser UX suite (`e2e/nightly/test_ux_usability.py` + `e2e/support/ux_audit.py`) | Tighten per-screen overflow, WCAG AA contrast, `<48 dp` touch-target and form baselines toward zero as issues in `docs/ux/UX_USABILITY_ANALYSIS_2026-11-29.md` close | PR (`flutter-test`, `harness-selftest`) and Nightly (`ux-usability`) | `docs/standards/UX_USABILITY_STANDARDS.md` (`UX-01`–`UX-12`) |
| Browsers and mobile | Chrome desktop on PRs | `smoke` on Firefox and WebKit; `smoke` in Chromium at 375 px. WebKit runs with CPU rasterisation (`WEBKIT_SKIA_ENABLE_CPU_RENDERING=1`, set in `e2e/conftest.py`): on GPU-less runners its GPU path crashes the page in about one load in five (issue #422). It also runs with JavaScriptCore's concurrent JIT off (`JSC_useConcurrentJIT=0`): with it on, about one load in 70 broke CanvasKit ("Out of bounds memory access", blank screen) or killed the renderer (issue #527). When Playwright or the Flutter SDK (which ships CanvasKit) is upgraded, re-check with `scripts/webkit_load_soak.py`. WebKit runs the smoke tests about 2.5 times slower than Firefox, so the nightly splits them into three duration-balanced shards (`webkit-smoke-1of3` to `3of3`, `scripts/e2e_shard.py`), each with its own stack | Nightly and release candidate | All smoke tests pass |
| Concurrency | API check covers concurrent payments over HTTP | Two-connection DB tests (Strategy, technique 4); two-user browser journey for approve-while-paying | PR (DB) / nightly (browser) | One commit, one clean rejection |

When Playwright's own Chromium build is not installed and `/opt/pw-browsers/chromium` exists (Claude cloud sessions), the pytest, PO journey and Cucumber suites launch that binary instead (`e2e/support/browser.py`). Its version can differ from CI's, so CI remains the reference result.

The architecture fitness `fe-dashboard-controller-dependents` ratchet counts Dart libraries that reference `DashboardController`. `part of` compilation units aggregate under their declaring library for this dependency count; file-size limits still apply to each physical Dart file.

## Reporting and evidence

There is one place to look: the [SitePulse Pages dashboard](https://gurkanindibay.github.io/ai-powered-engineering/), fed by the CI artifacts of every master run. The PR job summary is the per-change view.

| View | Built by | Shows | Gap to close |
| --- | --- | --- | --- |
| Epic → story → scenario | `feature_traceability.py`, `ci_test_report.py` | Status per scenario from execution records | Mark scenarios verified only through wrappers or file-level links as COARSE, not PASS |
| Per-suite case inventory | `ci_case_results.py`, `ci_scenario_evidence.py` | Named Rust, Flutter, API, harness and browser cases linked to stable scenario IDs; passing, failing, skipped, scheduled and unresolved evidence | Investigate unresolved links listed in the report |
| Task and requirement evidence | `task_evidence_report.py`, fed by `sitepulse-evidence` | Per-task DAG result, same-run evidence freshness, linked RTM status, and expanded gate/test outcomes | Task-06 mismatch corrected in #775; validate all Rust library acceptance paths in CI (#779); keep the page allowlisted and commit-bound |
| Quality signals | new | Verified-scenario share, changed-lines coverage, mutation score, test-quality findings, flake rate | Add one panel each, with a 30-run trend |
| Timing | `run_tests.py --json` per gate, shard JUnit | Duration per gate, shard and test | Upload per-gate `duration_s` as an artifact (time analysis §5) and feed shard balancing |
| Mutation | nightly shard JSON | Kills, survivors, per layer | Publish even when survivors fail the run |
| Product quality (phase 1) | `po_journey_run.py` (agentic PO journeys) | Per-journey screenshot report, execution and experience scores | Add the feature quality matrix and a Pages page that publishes scores and cited text, not raw screenshots |

**Per-layer metrics.** A single pass rate mixes browser tests with Rust, Flutter widget and API/SQL tests, so `ci_test_report.py` also publishes per-layer counts (`test_layers` in `summary.json` and `product-status.json`, a "Tests by layer" table in `test-report.md`, the job summary and the Pages dashboard): Playwright UI, Flutter Widget, E2E API/SQL (with an api/math/cargo breakdown) and Rust Backend; harness self-tests, API system checks and money fixtures count as Other. Every `e2e/tests` test that never opens a browser carries `@pytest.mark.layer("api"|"math"|"cargo")` (API/SQL only, pure Python, cargo wrapper); browser tests are inferred from the Playwright `page` fixture, directly or through a fixture. `scripts/test_layers.py --check` rejects a label that contradicts the test body or two same-named tests in one module, and each scenario evidence case carries its `layer`. The same check runs as gate `test-layers-lint` in the `lint` group. It finds 107 api tests where the source evaluation estimated 117 API/SQL: that estimate used file-level heuristics, this count is per test with browser use traced through fixtures.

**Evidence rules.** CI artifacts are the evidence of record. Committing a recorded run per task stays switched off (`require_recorded_run` in `settings.json`), as AGENTS.md rule 13 says. Shards merge into one run id. The master recorder matches gate and acceptance results to the same Actions run, attempt and commit. The `rust` job runs database gates as the non-superuser `sitepulse_runtime` so row-level security applies. `ci_scenario_evidence.py` compares stable `covers:` links with named CI cases across all lanes, adds a scenario evidence section to `test-report.md`, and writes `scenario-evidence.json` and `scenario-evidence.md` into the artifact. The same resolver drives product dashboard scenario, story and epic totals; the snapshot also retains the browser step history. A matched case from an incomplete, reused, mixed-attempt or mismatched-commit suite cannot verify a scenario, and any linked failure remains visible even when another linked case passes. The matcher compares full case names and sanitizes every case name it publishes. It reads each link's test from the gate's lexical resolver (so multi-line declarations and markers inside a test body resolve), matches an API system check by its registry key, and matches an interpolated Dart title only where each interpolated value is one word. A `@pending` scenario is reported as planned in the evidence artifact and as pending in product-status totals, with any linked cases listed, even when they pass; nightly-only scenarios are scheduled, wrapper/file-level links are coarse, and unresolved links remain unresolved. Product-status trend points mark the switch to `named-ci-evidence-v1`; earlier snapshots used browser step history alone.

**Run reports and task evidence answer different questions and now have separate Pages views.** The product dashboard and PR `e2e-test-report` show suite outcomes, named cases, and scenario coverage. The master `record-evidence` job writes per-task results and an updated DAG into the `sitepulse-evidence` artifact. `build-pages` waits for that artifact from the current run. `build-pages` still runs when recording fails so the failure is visible, but the Pages build and deploy jobs are skipped if the workflow is cancelled. The builder writes `task-evidence.html` only when the incoming report is the latest run and preserves the existing latest page for a late older run. If a legacy site has no task-evidence page, it emits an unavailable-evidence placeholder bound to the persisted latest run. The product dashboard links to it. The page separates DAG task status from current passing evidence, qualifies declared RTM `VERIFIED` labels as `NOT RE-PROVEN` when evidence is absent, stale, dirty, or failed, and shows expandable gate/test outcomes. Its summary label "Without current passing evidence" includes failed, stale and dirty records. It omits commands and raw diagnostics.

Current consumers of those task results:

| Result | Actual consumer | What it does today |
| --- | --- | --- |
| Task status in the modified DAG | `ci_record_task_evidence.py` | Checks dependency completion to decide whether the next task can be recorded. |
| `.specify/evidence/<task>.json` | `harness/rtm_validator.py`, when run against a checkout containing those files | Validates RTM rows already marked `VERIFIED` against evidence SHA, pass state and named acceptance tests. In CI, this validator runs in the earlier `verify` job, before this run's `record-evidence` output exists. |
| `sitepulse-evidence` artifact | `build-pages` on master pushes | Supplies the task DAG and per-task evidence used to generate `task-evidence.html`; raw files remain available as a CI artifact. |
| Pages product dashboard | `e2e-test-report` / product status snapshots | Shows run, suite, case and scenario evidence, separate from DAG task results. |
| SitePulse application runtime | None | No application runtime reads the harness evidence files. |

`harness_cli.py status` renders status stored in the task DAG; it does not read evidence JSON. The durable engineering-harness page at `harness/` is a separate report and does not consume the SitePulse task artifact. The new `task-evidence.html` is the user-visible SitePulse consumer for these results.

```mermaid
flowchart LR
  CI[CI suite jobs] -->|e2e-test-report| Product[Pages product report\nscenarios and test cases]
  Verify[verify job] -->|reads checkout evidence before recording| RTM[RTM validator]
  CI -->|passing gate and named test results| Record[master record-evidence job]
  Verify -->|final gate result| Record
  Record -->|writes| Files[task DAG + per-task evidence]
  Files -->|dependency status within same job| Record
  Files -->|sitepulse-evidence artifact| PagesBuild[build-pages]
  PagesBuild --> TaskPage[task-evidence.html\nDAG and RTM results]
  TaskPage --> Product
```

**Pages task-evidence view.** The view is now implemented to make task-level results visible rather than leaving them in an artifact only. It complements the scenario report. The builder accepts the artifact as untrusted input and publishes only an allowlisted summary. It binds the view to the current published commit and Actions run, and keeps detailed JSON, commands and diagnostics out of the public page. Follow-up hardening or changes to this view are tracked in [issue #774](https://github.com/gurkanindibay/ai-powered-engineering/issues/774).

**Evidence recording on master.** In [run 48636451234](https://github.com/gurkanindibay/ai-powered-engineering/actions/runs/48636451234), the old job took 11m 37s, including 10m 41s in its sequential verification step. The recorder now validates and projects existing CI results onto the DAG in dependency order. Every gate command must have passed, and named acceptance checks require complete results with exact Rust test names, Flutter file paths, or API check names. Browser acceptance uses the current scenario results exported by `test-report` after it verifies the shard attempt and completeness. Missing, stale, incomplete, skipped, or failing acceptance evidence cannot complete a task. If a partial rerun reuses earlier producer jobs, rerun all jobs to generate matching evidence for the new attempt.

**Linked-evidence audits.** Principle 1 stops at "a named test runs in CI"; whether its assertions prove the rule needs a reading. [linked-evidence-audit-2026-11-26.md](linked-evidence-audit-2026-11-26.md) records that reading for the financial, tenant-isolation and multi-scenario links, with the verdict, the assertion inspected and the gaps, and it names the follow-ups for the scenarios still only partly proven. Re-run the selection it documents when the link set changes materially.

**Cucumber/Serenity decision.** The four-scenario pilot met parity on outcomes, example identity and failure attribution. Arm B ran 36 s against arm A's 44 s, but it adds Node, TypeScript, 8 npm packages and a Java runtime, and gives no stronger verification. **pytest-bdd stays the only browser runner.** `e2e-cucumber/` is archived to its existing git tag `pilot/cucumber-serenity-arm-b` and removed from the tree, together with its opt-in workflow. Step-level narrative evidence comes from the pytest-bdd records, not from a second test toolchain.

**Serenity report.** The published Serenity BDD site is a second view of the same CI results, not of the pilot. Job `serenity-report` runs no test: `scripts/serenity_report.py` turns the `e2e-test-report` artifact into one outcome per catalogue scenario, and the Serenity command line tool locked in `e2e-cucumber/package-lock.json` renders it (so Java, Node and that lock file stay until the tool is pinned elsewhere). Only scenarios pytest-bdd executed show per-step results; others list their matched test cases; planned ones are Pending, and scheduled or unmatched ones are Ignored, never passed. Raw error text and stack traces are left out because the site is public. The job runs on PRs too (artifact `serenity-site`), never gates, and only master pushes publish it.

# Current-state assessment (2026-12-20)

The sections below are the evidence behind the strategy above: what exists, how it runs, and where it falls short. Re-run the scanner in Method and reproduction each quarter, and update only these sections.

## Test inventory and how it runs in CI

Every test function was parsed from source (Rust attributes, Dart `test`/`testWidgets` calls, Python AST) and matched against the gate commands in `harness/loop/verification_gates.py` and `.github/workflows/sitepulse-ci.yml`.

| Suite | Location | Tests | CI gate (group) | Runs in CI | Not run |
| --- | --- | --- | --- | --- | --- |
| Rust unit | `backend/src/**` `#[cfg(test)]` | 204 | `rust-test` (rust) | 204 | 0 |
| Rust integration | `backend/tests/it/*.rs` modules | 404 | `rust-test` (rust) | 404 | 0 |
| Rust PostgreSQL | `backend/tests/it/db_*`, `#[ignore]` + 2 env opt-ins | 70 | `rust-db-test` (rust) | 70 | 0 |
| Rust, never reached | `sale_clearance_tests`, `payments_phase2_tests`, `e2e_clock*` | 6 | none | 0 | **6** |
| Flutter | `flutter/test/*_test.dart` | 366 | `flutter-test`, `money-fixtures` (flutter) | 366 | 0 |
| Browser E2E | `e2e/tests/**` | 301 | `gui-e2e`, 8 shards (e2e) | 301 | 0 |
| E2E suite wrappers | `e2e/tests/test_linked_backend_suites.py` | 21 | ignored in CI (`PYTEST_ADDOPTS --ignore`) | 0 | 21 by design |
| SitePulse harness | `harness/tests` | 267 | `harness-selftest` (lint) | 267 | 0 |
| Engineering harness | `tests/**` | 143 | `engineering-harness-ci.yml` | 143 | 0 |
| Cucumber/Serenity pilot | `e2e-cucumber/` | 5 cases, 4 scenarios | on-demand `sitepulse-cucumber-pilot.yml` only | 0 | reference only; its lock file supplies the Serenity report tool |
| Mutation catalogue | `scripts/mutation_scenarios.py` | 66 mutants | `mutation-testing.yml`, direct PR changes and nightly 02:00 UTC | PR and nightly | report only on PRs |
| Engineering harness mutation catalogue | `config/engineering-harness/mutation-scenarios.toml` | 53 mutants | `engineering-harness-ci.yml`, full catalogue on harness PRs and `master` pushes | PR and master | 0: `--strict` |

CI is structured well. Five gate groups (lint, rust, flutter, e2e, final) run as parallel jobs, and `test_run_tests_groups.py` fails if a gate is dropped from CI. The `rust` job runs its database gates (`rust-db-test`, `schema-integrity`, `api-system`) against PostgreSQL with the application connected as a non-superuser runtime role (`DB_USER=sitepulse_runtime`, `NOSUPERUSER NOBYPASSRLS`) and the schema owner (`DB_ADMIN_USER`) provisioning: an unbound tenant query returns no rows there, so it fails a test instead of passing because CI was a superuser (see `docs/database/runtime-role-setup.md`). Coverage runs in its own jobs, `rust-coverage` (one instrumented `e2e` build for unit, integration and DB tests) and `python-coverage` (master pushes only), so the browser suite does not wait for it; `verify` still requires both whenever they are selected. PR runs cancel superseded pushes. The `continue-on-error: true` flags sit only on artifact and metadata steps, so they never mask a red gate. The six env-conditional harness tests (`HARNESS_DOCKER_IMAGE`, workflow-file presence) do run in CI, because CI sets those preconditions.

## Tags and markers: xfail, ignore, skip, pending

There are no active xfail markers. `e2e/pytest.ini` keeps `xfail_strict = true` and `--strict-markers`. Historical execution notes describing old xfails have been removed; the GUI scenario catalogue remains in `GUI_TEST_PLAN.md`.

| Marker | Where | Count | Effect in CI | Verdict |
| --- | --- | --- | --- | --- |
| `@pytest.mark.xfail` / `expectedFailure` | e2e, harness | 0 | n/a | No active markers |
| `#[ignore = "needs PostgreSQL"]` | 8 `db_*` files | 66 | Run by `rust-db-test --ignored` | Good |
| `#[ignore = "needs PostgreSQL… run by the rust-db-test gate"]` | `sale_clearance_tests.rs` | 2 | **Never run**: file missing from the gate's `--test` list | Bug: the message is false |
| `#[ignore = "visual review helper"]` | `payments_phase2_tests.rs` `sample_receipt_pdf` | 0 | Moved to `examples/sample_receipt_pdf.rs` (#369) | Resolved |
| `#![cfg(feature = "e2e")]` | `e2e_clock_tests.rs`, `e2e_clock_reset_tests.rs` | 3 | **Never run**: only `run_tests.py --area` passes `--features e2e` | Add to `rust-test` |
| `SITEPULSE_PG_TESTS=1` early return | `accrual_corrections`, `finance_store_pg` | 0 | Replaced with `#[ignore = "needs PostgreSQL"]` and added to `rust-db-test` (#369) | Resolved |
| `pytest.skip` when `GOOGLE_CLIENT_ID` is unset | `test_p2_edge.py` Google redirect | 1 | **Always skipped**: CI never sets it | Stub the provider or mark it pending |
| `skipUnless` / `skipIf` | harness, engineering harness | 6 | Run (CI meets the conditions) | Good |
| Gherkin `@pending` | `.specify/features` | 39 scenarios (8364ead3f3) | Deselected | See mis-coverage |
| Gherkin `@linked` | `.specify/features` | 425 scenarios | Deselected, verified through `covers` | Check what the link points at |
| Gherkin `@smoke` / `@core` / `@edge` | features | 38 / 266 / 101 tag uses | Priority only; no CI lane selects on them | Use them for PR vs nightly lanes |
| pytest `smoke` / `core` / `edge` | e2e | 31 / 141 / 51 | Declared "P0 every change, P1 each merge, P2 nightly" | Implemented in #377: PR selects smoke/core plus impacted epics, master runs all, nightly selects edge |
| Flutter `@Tags([...])` | `flutter/test` | 40 of 53 files | `--area` runs select by tag | 13 files untagged, so `--area` skips them |

The untagged Flutter files are `money_format`, `dues_models_penalty_row`, `sale_clearance`, `unit_state`, `unit_registration_person_refs`, `unit_directory_row`, `unit_directory_benchmark`, `resident_directory`, `person_components`, `person_directory_repository`, `responsible_contact_selection`, `sp_directory_scaffold` and `standardized_logging`. `money_format` and `sale_clearance` are finance tests, so a `--area finance` run misses them. Smaller issue: `pytest.ini` declares `depth`, `state` and `layer` twice.

## Shortcuts

Most tests assert precisely, using exact Decimal amounts, IDs and row counts. The shortcuts cluster in three places: error-path checks that accept any error, GUI tests that only wait for an element, and time and env handling that makes tests order- or clock-dependent.

| Shortcut | Count | Example | Why it matters | Fix |
| --- | --- | --- | --- | --- |
| Error check accepts any error | 17 `assert!(x.is_err())` | `when_google_token_is_unsigned_then_account_takeover_is_impossible` (integration\_tests.rs:4627) | A missing `GOOGLE_CLIENT_ID` or a config error passes the same as a rejected signature. This is a security test. | Match the variant: `assert!(matches!(err, AuthError::InvalidToken))`, or assert the HTTP status and error code |
| "Accepted" proven only by `.unwrap()` | 3 | `when_payment_date_is_within_the_backdating_window_then_it_is_accepted` (:4737) | Passes if nothing panics; never checks that the payment was allocated or for how much | Assert the allocation result, ledger rows and balances |
| Weak-only assertions (`is_ok`, `is_some`, `isNotNull`, `isTrue`) | 9 | `advance_exit_settlement_service.rs` `request_requires_*` (3 tests) | Proves "something" happened, not the rule | Assert the specific rejection reason and field |
| GUI test only waits for an element | 5 | `test_confirming_matched_rows_keeps_the_unmatched_ones`: sleeps 1.5 s, then waits for the first "assign unmatched" button | Never counts matched vs unmatched rows or checks the confirmed payments | `expect(locator).to_have_count(n)` plus an API read-back of what was confirmed |
| Fixed sleeps | 2 `wait_for_timeout` (50 ms, 100 ms) in `e2e/support/flutter.py`; 2 `time.sleep` in `e2e/support/stack.py` | E2E support helpers, not test bodies | Short, but still timing-based waits in shared code | Wait on state: `expect(...).to_be_visible()`, a network response, or an API poll with a deadline |
| Process-env mutation in parallel tests | 15 `set_var`/`remove_var` lines in 4 test files, no `serial_test` | The Google token test removes `GOOGLE_CLIENT_ID` while other tests run in parallel threads | Order-dependent results, and `remove_var` becomes `unsafe` in Rust 2024 | Inject config through `AppState`/a settings struct; `#[serial]` as a stopgap |
| Wall-clock dates | 89 `Utc::now()` in `backend/tests`, 12 `DateTime.now()` in `flutter/test` | Backdating-window tests compute `now - 10 days` | Fails at month and period boundaries and around UTC+3 midnight, which the suite itself tests for | One injectable `Clock` (the `e2e` clock exists); freeze dates per test |
| Results discarded | 16 tests (`let _ = ….await`, `.ok();`, `unwrap_or_default()`) | `billing_period_lifecycle_tests` reopen test | Some are legitimate cleanup; others hide a failed setup step | Make setup `expect("…")`; keep `let _` for teardown only |
| One test claims many scenarios | Up to 7 per test (26 per wrapper) | `when_command_is_illegal_for_the_state_then_nothing_changes` claims 7 | A single failure hides which rule broke; a pass over-reports coverage | One scenario per test, or a parameterised table with one case id per row |
| Constructor-only check | 1 | `test_project_dag_is_valid` builds a `TaskDag` and asserts nothing | Acceptable smoke, but silent on content | Assert node count, no cycles, known roots |

## Mis-coverage

> Historical (`2f16868`): the figures and tables in this section and in "Pending scenarios" are the manual read made at that commit. Current counts are in the Executive summary and the KPI table.

`feature_traceability.py check` proves that a `covers:` line exists for each `@linked` scenario. It does not prove the linked test runs in CI, asserts the rule, or is even a test. Following each of the 642 links to its test produced 16 scenarios that look covered but are not, plus 30 that are openly pending.

### Scenarios that look covered but are not (16)

| Scenario | Priority | What the link points at | Fix |
| --- | --- | --- | --- |
| SC-08-05-07, SC-08-05-09 (sale override approved / rejected) | edge | `#[ignore]` tests in `sale_clearance_tests.rs`, which the DB gate never runs | Add `--test sale_clearance_tests` to `rust-db-test` |
| SC-06-03-02, SC-06-05-01 (Google sign-in offered / starts flow) | edge | One E2E test that always skips in CI (`GOOGLE_CLIENT_ID` unset) | Fake OIDC provider in the E2E stack, or set the env to a stub client id |
| SC-07-09-01, -02, -04, -05, -06 (occupancy proration) | 2 core, 3 edge | Only the wrapper that runs all of `occupancy_proration_tests`, which CI ignores; no proration test declares `covers` | Add `// covers:` on the 7 proration tests |
| SC-11-07-03 (payments phase 3, API) | none | Wrapper plus `api_system_check.py` as a whole | Link the specific API check case |
| SC-09-05-02 | none | `scripts/api_system_check.py` (a script, not a test) | Same |
| SC-12-08-01, SC-12-08-02 (person merge, GUI) | core | `// covers:` above `main()` in `person_merge_test.dart`, attached to no test | Move the comment onto the merge tests |
| SC-06-02-02, SC-06-02-03, SC-06-05-03 (login reaches cockpit / dashboard) | smoke | Tests that only wait for a page object; no assertion on role, name or data | Assert the signed-in role and one tenant-scoped value |

Three systemic gaps sit behind these:

- **82 links are attached only by proximity.** The comment sits inside a test body or more than 6 lines above it, so the repo's own report records the link with no test name.
- **100 links point at the 21 wrapper tests.** CI ignores the wrapper file, so in CI those scenarios get no per-scenario evidence. The wrapped suites still run in their own gates, but a scenario passes as soon as its file does. The wrappers also run `cargo test` without `--ignored`, so an ignored test inside a wrapped file is never exercised.
- **Layer drift (gate `feature-traceability`, issue #1368):** every non-`@pending` `@layer:gui` scenario must be browser-backed: executed by pytest-bdd (`e2e/tests/test_features.py`) or linked to an `e2e/tests` test that opens a Playwright page (directly or through a fixture, classified by `scripts/test_layers.py`). The 63 scenarios that were covered only by Flutter widget, Rust or API/SQL tests were retagged `@layer:flutter`, `@layer:backend` or `@layer:api`. `feature_traceability.py check` now fails a new `@layer:gui` scenario without browser evidence unless its id is listed in `.specify/features/gui-browser-baseline.json`. The baseline starts empty, may only shrink, and `check` also fails when a listed id gains browser evidence or stops being `@layer:gui`.

### Pending scenarios (25)

18 of the 25 are EPIC-13 journey scenarios. Only SC-13-08-01 is `@smoke`, and it blocks confidence in the main manager journey.

| Scenario | Priority | Layer | Blocker (from the feature file's `Pending:` note) |
| --- | --- | --- | --- |
| SC-13-08-01 First sign-in unlocks a populated site after password change | smoke | gui | Journey automation pending |
| SC-13-03-02 Tenant replaced mid-month keeps the old debt | core | backend | **Product gap**: accrual splits by role, not person |
| SC-13-03-21 Every liability row names who owes it | core | backend | **Product gap**: owner and split rows carry no liable person id |
| SC-13-14-10 Owners keep joint exposure without double counting | core | backend | **Product gap**: joint-liability marker only on some tenant rows |
| SC-13-03-03 Former tenant sees own debt only | core | gui | Needs SC-13-03-02 first |
| SC-13-04-13, SC-13-05-17, SC-13-08-02, SC-13-08-04, SC-13-11-05, SC-13-13-05 | core | gui | GUI journeys not written (#273, #251) |
| SC-02-02-02, SC-02-03-05, SC-02-05-02 | core | gui | Badge has no semantics id; scenario outdated (activation link); resident feed not opened |
| SC-13-03-07, -09 (same-day handover, kuruş rounding) | edge | backend | **Product gap**: accrual splits by role |
| SC-13-03-14 Failed replacement rolls everything back | edge | backend | Needs fault injection at the persistence boundary |
| SC-13-05-10, SC-13-08-06, SC-13-08-07, SC-13-10-08 | edge | gui | Excel import, lost-response, stale-action and late-response isolation journeys |
| SC-05-02-01 Concurrent balance modification | none | backend | No test runs two concurrent payments on one unit |
| SC-10-06-03, SC-10-06-04 | none | gui/flutter | Capital card detail; banner text not implemented |

Six pending scenarios are blocked by product gaps, not by missing tests. They belong on the product backlog with the scenario as the acceptance test. Beyond the catalogue, `GUI_COVERAGE_GAPS.md` lists about 20 UI features with no browser scenario. EPIC-11 (payments phase 3) has no GUI scenarios at all.

# Improvement plan

## Suggestions to make the tests better and more effective

The highest-leverage change is to make the traceability check verify evidence, not links. The repo already has the parts: the catalogue, the gate list, CI case results and recorded executions.

| # | Suggestion | Concretely | Effort | Impact |
| --- | --- | --- | --- | --- |
| 1 | **Evidence-based traceability** | Extend `feature_traceability.py check` to fail when a link (a) has no resolvable test name, (b) points at an `#[ignore]` test outside the `rust-db-test` list, a `cfg(feature)` file no gate builds, or an env-skipped test, (c) points at the wrapper file or a file-level comment, or (d) has no PASS case in the latest CI `ci_case_results` artifact | M | Closes every mis-coverage class found here and stops it recurring |
| 2 | **Test-quality lint with a ratcheting baseline** | Same pattern as `rust_standards_lint` and `ui_style_lint`: flag `assert!(x.is_err())`, unwrap-only tests, `wait_for_timeout`, no-assertion tests, `env::set_var` in tests, `Utc::now()` / `DateTime.now()` in tests. Start from today's counts and only allow them to go down | S | Stops new shortcuts; burns down the old ones |
| 3 | **Measure code coverage** | `cargo llvm-cov` for the backend, `flutter test --coverage` (lcov), coverage.py for harness and scripts. Publish to the existing Pages report. Gate on **changed-lines coverage ≥ 80%** for `backend/src/{domain,services}` and `flutter/lib`; no global threshold until a baseline exists | M | Finds unexecuted code that scenario counts can't see |
| 4 | **Property-based tests for money rules** | `proptest` over allocation, proration, installments, heat share, late fees and capital apportionment. Invariants: totals preserved to the kuruş, no negative balances, re-running is idempotent, order of payments never changes the total. Mirror the key ones in Dart with generated cases from the shared `financial_fixtures` | M | Catches the rounding and split bugs that hand-picked examples miss (SC-13-03-09 is exactly this class) |
| 5 | **Deterministic time and config** | One injectable `Clock` (the `e2e` clock already exists) and a settings struct in `AppState` instead of process env. Then remove `remove_var` from tests | S–M | Removes a whole class of date-boundary and parallel-thread flakes |
| 6 | **Precise error assertions** | Every negative test asserts the error variant or HTTP status plus error code (`PASSWORD_CHANGE_REQUIRED`-style codes already exist) | S | Security and validation tests stop passing for the wrong reason |
| 7 | **Contract tests at the Flutter ↔ API seam** | `openapi_tests.rs` already pins the spec. Validate every Flutter test fixture JSON against that OpenAPI schema in a Dart test, so widget-test mocks cannot drift from the real API | S | Lets you trust cheap widget tests instead of re-proving in the browser |
| 8 | **One scenario, one test case** | Keep `covers:` on the test that asserts that rule. For tables of cases use `rstest` / parameterised tests with one case id per row, and cap claims at 3 scenarios per test in the lint | S | Failures point at the broken rule; coverage numbers stop inflating |
| 9 | **Honest xfail and quarantine** | Every `xfail(strict=True)` and every quarantined flaky test must reference an open issue, checked against GitHub by the existing `closed_issue_warnings`. Reconcile `GUI_TEST_PLAN.md` and `GUI_COVERAGE_GAPS.md` with code today | S | Docs and runners tell the same story |
| 10 | **Flake tracking from recorded runs** | 36 recorded runs already hold per-test status and duration. Compute pass→fail→pass flips per test over the last 30 runs; anything above 2% goes to quarantine with an issue and an expiry date | S | Keeps the slow tier trustworthy |

## Roadmap and KPIs

The plan has four phases over about 12 weeks: stop the leaks, make the evidence honest, make it fast, then add depth. Each phase ends at a measurable gate. Durations are a proposal sized for one or two engineers alongside feature work.

### Phases and exit gates

```mermaid
flowchart LR
    P1["1 Stop the leaks<br/>week 1<br/>DB gate + e2e feature<br/>fix covers links<br/>retire 15 old docs"] --> G0{{"G0: 0 never-run tests"}}
    G0 --> P2["2 Honest evidence<br/>weeks 2–4<br/>evidence-based check<br/>test-quality lint<br/>coverage, report-only"] --> G1{{"G1: bad links fail"}}
    G1 --> P3["3 Make it fast<br/>weeks 4–8<br/>build once, auth once<br/>no sleeps, nextest<br/>PR / merge / nightly lanes"] --> G2{{"G2: PR path −30%"}}
    G2 --> P4["4 Add depth<br/>weeks 8–12<br/>property + model tests<br/>ledger oracle, faults<br/>perf, a11y, mutation"] --> G3{{"G3: diff coverage 80%"}}
```
Ongoing: close pending scenarios (smoke first) · product-gap backlog · flake quarantine · quarterly re-scan.

1. **Stop the leaks (week 1).** Add `sale_clearance_tests` to `rust-db-test`. Run the `e2e`-feature clock tests in `rust-test`. Put `covers:` on the 7 proration tests and the person-merge tests. Stub Google OIDC or mark its scenarios `@pending`. Convert the two `SITEPULSE_PG_TESTS` guards to `#[ignore]`. Apply the Governance table: retire or narrow the 15 documents, archive e2e-cucumber, and reconcile the xfail references in `GUI_TEST_PLAN.md` and `GUI_COVERAGE_GAPS.md`. **Gate G0:** zero never-run tests; 16 mis-covered scenarios down to 5 (3 login checks and 2 script-only links, fixed in phase 2).
2. **Make the evidence honest (weeks 2–4).** Evidence-based traceability check (suggestion 1). Test-quality lint with today's counts as the baseline. Coverage instrumentation, report-only (implemented in #373 via `cargo-llvm-cov`, `flutter test --coverage`, `coverage.py`, `diff-cover`, and `scripts/ci_coverage_report.py`). Precise error assertions in auth and validation tests. Runtime regression tests for security findings S3, S4 and S7. Injectable clock and config; no env mutation in tests. **Gate G1:** the check fails on a non-running or file-level link; line and branch coverage published per layer; zero `is_err()`-only checks in auth tests.
3. **Make it fast (weeks 4–8).** Build E2E artifacts once. Role `storage_state` and API seeding. Remove fixed waits. `cargo nextest` with one integration crate. PostgreSQL template databases. PR / merge / nightly lanes. CI durations feeding shard balance. Debug-profile backend for E2E, checkpointed journeys, evidence gates once per commit (time-analysis steps F, N, M). **Gate G2:** PR critical path down 30% from the measured baseline; shard spread under 30 s; zero `wait_for_timeout`.
4. **Add depth (weeks 8–12).** Shared liability decision table. Property tests on 6 money rules. Model-based occupancy. Calendar matrix. Ledger-oracle fixture. Concurrency and fault-injection DB tests. Mutation tier 1 on PRs. Nightly performance against the SLOs, axe accessibility, Firefox and WebKit smoke, OpenAPI tenant fuzz. The eight catalogue candidates from `mutation-coverage-improvement.md`. **Gate G3:** changed-lines coverage gate at 80% enforced; mutation catalogue at 66 or more mutants with at least 95% killed; SC-05-02-01 and SC-13-03-14 automated.
5. **Ongoing.** Close pending scenarios, smoke first, then the about 20 UI features with no scenario and the missing EPIC-11 GUI scenarios from the old gaps document. Track the product-gap scenarios as product work, with the scenario as the acceptance test. Run flake quarantine with expiry dates. Repeat this review each quarter with the scanner below.

### KPIs

| KPI | Today | G1 (week 4) | G3 (week 12) |
| --- | --- | --- | --- |
| Scenarios linked to a verified test (traceability) | 854 of 893 (96%); precision read not repeated | All non-pending | All non-pending |
| Pending scenarios (smoke / core) | 39 (0 / 9) | 37 (0 / 9) | 15 or fewer (0 / 5) |
| Tests that never run in CI | 0 (scanner) | 0 | 0 |
| Shortcut-lint findings (weak, unwrap-only and wait-only assertions, sleeps, env mutation) | At `8364ead3f3` the scanner flags 3 unwrap-only, 6 weak-only, 3 wait-only; the two grep commands in Method step 5 count 4 fixed waits in `e2e/support` (none in E2E test bodies). Any-error and env-mutation lines were not re-measured (`2f16868`: 17 and 15; the 43 sleeps of that read are superseded) | 45 | 10 or fewer |
| Line / branch coverage | Not measured | Published | Changed lines ≥ 80% |
| Mutation score (mutants) | 96.6% (58, nightly) | Unchanged | ≥ 95% (66+) plus PR in-diff |
| E2E median per test | 6.9 s | 6.9 s | 4 s or less |
| Flake rate | Not measured | Measured | Under 2% |

## Method and reproduction

The assessment covers master at `8364ead3f3` (2026-12-20). Scenario, pending, E2E test-function, `wait_for_timeout`, `time.sleep` and Pages-deploy counts were re-measured at that commit with the commands in step 5 below; the other rows keep their `2f16868` figures unless marked. Nothing was executed against PostgreSQL or a browser. GitHub Actions timings were not reachable, so CI durations come from the repo's own records: `test-time-analysis.md`, `mutation-coverage-improvement.md` and 36 recorded runs in `.specify/executions/runs`.

1. **Inventory.** `scripts/test_strategy_scan.py` parses Rust test attributes and bodies, Dart `test`/`testWidgets` calls and Python test functions through the AST. It reads the gate commands from `harness/loop/verification_gates.py` to classify each test as running in CI, running in the DB gate, conditional, or never run.
2. **Shortcuts.** Per test it counts explicit assertions, unwrap-only bodies, weak-only assertions, wait-only GUI checks, fixed sleeps, swallowed results and env-guarded early returns. Every flagged item quoted in this report was opened and read by hand. Heuristic flags that turned out wrong were reclassified (for example, the suite wrappers fail through `pytest.fail`).
3. **Mis-coverage.** It loads the catalogue and links through the repo's own `feature_traceability.py`, resolves each of the 642 links to the enclosing or next test by line range, and classifies the scenario by the strongest running, asserting link.
4. **Rerun** from `apps/development-time/SitePulse`: `python3 -I scripts/test_strategy_scan.py` prints totals, never-run tests and mis-covered scenarios; `--json` gives the summary as JSON and `--output scan.json` writes every test and scenario row. `harness/tests/test_test_strategy.py` keeps the strategy wired into AGENTS.md, the tester agent and the harness policy.
5. **Refresh (2026-12-20).** `python3 -I scripts/test_strategy_scan.py --json` gives the scenario and test totals. `python3 scripts/feature_traceability.py --json check` gives verdicts and warnings. E2E test functions: count `def test_` / `async def test_` in `e2e/tests/**` (AST, 322 in 60 files, 21 in the suite wrapper). `grep -rn 'wait_for_timeout(' e2e --include=*.py` and `grep -rn 'time\.sleep(' e2e --include=*.py` give fixed waits. Pages deployment: `sitepulse-ci.yml` job `build-pages` uploads with `actions/upload-pages-artifact` (v5.0.0) and deploys with `actions/deploy-pages` (v5.0.1, step `Deploy Pages artifact`), and that step runs only while the candidate is still master's head; `engineering-harness-pages.yml` also deploys with `actions/deploy-pages`.

`python3 scripts/feature_traceability.py --json check` and the scanner report the same
`verified_scenarios` count. This is a static count of Gherkin scenarios and linked scenarios
with a named, asserting test selected by CI. Actual pass and fail results come from the CI
case results artifact. Use a covers declaration inside a test or immediately above its declaration
and attributes. Put a scenario's coverage on an individual test, even when a suite wrapper records
that scenario for local history. An API system check can supply evidence when registered as a
named case in its CI gate. Other standalone script and file declarations are rejected.


**Limits.** Assertion strength is judged statically, so a helper that asserts internally counts as an assertion only if its name starts with `assert`, `expect`, `check` or `verify`. Dynamic skips inside helpers can be missed. Line, branch and mutation coverage were not measured in this review; their numbers come from the repo documents cited.

Finance hub workflow widget tests cover blank new dunning intervals and unknown adjustment debt references.

Registration approval coverage checks that an existing tenant can activate a login without creating or replacing the active occupancy.

Historical payment regression coverage checks exact designations in Flutter and the PostgreSQL audit guard for former residents, including unauthorized writes. Exact designation is also intentional for current residents: payment cannot exceed the selected balance or turn a debt settled before capture into an advance.
