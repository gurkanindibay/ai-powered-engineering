# Epic: Management Terms, Elections, Assembly Schedule, Adopted Budget & Handovers

> **Epic ID:** EPIC-15
> **Module:** `backend-rust`, `flutter-ui`, `flutter-domain`
> **Status:** IMPLEMENTED (`V81`–`V85` backend, migrations, and API surface)
> **Target Audience:** `SITE_MANAGER`, `AUDITOR`, `HOME_OWNER`, `HOME_RESIDENT`, `SAAS_ADMIN`
> **Governance:** Turkish Condominium Law (634 Sayılı KMK — management terms, general assembly schedules, release votes, adopted budgets, and management handovers; Rules `TM-1`–`TM-13`)
> **Business Value:** Tracks elected management and auditor terms, automates role-holder governance from decisions-book elections with optional handover overlap windows, enforces general assembly schedule overrides and overdue warnings, binds manager release votes and adopted operating budgets to assembly decisions, and freezes auditable book-and-document snapshots for dual-party management handovers.

---

## 1. Epic Overview & Architectural Context

Under Turkish Condominium Law (KMK), site managers and auditors serve for fixed statutory or management-plan terms (1 or 2 years), must stand for re-election or replacement at the general assembly, and undergo formal discharge (*ibra* / manager release) and book handover (*devir teslim*). Before `V81`–`V85`, SitePulse relied solely on static user role assignments without term dates, election history, assembly schedule configuration, budget effective-date cutovers, or handover snapshots.

This epic formalizes the complete management term and handover domain implemented across migrations `V81`–`V85` and the 9 routes under `/api/v1/management-terms*`, `/api/v1/management-handovers*`, and `/api/v1/fiscal-years/{fy}/management` (plus `V82`/`V84` extensions on `/api/v1/fiscal-years/{fy}/assembly-decision`).

---

## 2. User Stories & Acceptance Criteria

### STORY-15-01: Management & Auditor Term Tracking, Settings & Accountable Roster
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager, Auditor, SaaS Admin
- **Database & API:** `V81`; `GET /api/v1/management-terms`, `PUT /api/v1/management-terms/settings`, `GET /api/v1/fiscal-years/{fiscal_year}/management`
- **Requirements:**
  1. **Term Length Configuration:** `sites.management_term_years` (`SMALLINT`, constrained to `1` or `2`, default `1`) is updated via `PUT /api/v1/management-terms/settings` (`Require(SiteManage)`).
  2. **Term Records (`management_terms`, `V81`):** Tracks `(site_id, user_id, role IN ('SITE_MANAGER', 'AUDITOR'), starts_on, ends_before, decision_ref, recorded_by, recorded_at)` with `ends_before > starts_on` and tenant RLS (`site_id = sp_tenant_site()`). Terms are half-open intervals `[starts_on, ends_before)`.
  3. **Governed vs. Pre-Election Fallback (`TM-1`, `TM-2`):** Before any election is recorded for a role on a site, accounts holding that role act as in-office holders. Once an election is recorded for the role, only holders with an active term in force on `today` hold office (no fallback to stale user role rows).
  4. **Overdue Assembly Warning & Accountable Roster (`TM-1`, `TM-4`, `TM-8`, `TM-10`):** `GET /api/v1/management-terms` returns recorded terms, configured term years, and `ASSEMBLY_OVERDUE` warning when applicable. `GET /api/v1/fiscal-years/{fiscal_year}/management` returns the accountable managers and auditors whose terms overlap the fiscal year (determining audit sign-off eligibility per `TM-4` and manager-split reporting in Part 9 of the Year-End Pack per `TM-8`).
- **Acceptance Criteria:**
  - `PUT /api/v1/management-terms/settings` accepts `1` or `2` and rejects other values.
  - `GET /api/v1/management-terms` and `GET /api/v1/fiscal-years/{fiscal_year}/management` return tenant-scoped term rosters and `ASSEMBLY_OVERDUE` status when overdue.
  - Once a role is governed by recorded elections, expired terms no longer confer active office.

### STORY-15-02: General Assembly Elections & Co-Management Handover Overlap Window
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager, Auditor, SaaS Admin
- **Database & API:** `V81`; `GET /api/v1/management-terms/election-options`, `POST /api/v1/management-terms/elections`
- **Requirements:**
  1. **Election Options (`TM-2`):** `GET /api/v1/management-terms/election-options` (`Require(SiteManage)`) lists eligible assembly decisions and site candidate accounts (including unit owners and residents, since the assembly decides who is elected).
  2. **Recording Elections (`POST /api/v1/management-terms/elections`, `Require(RoleGrant)`):** Records elected `SITE_MANAGER` and/or `AUDITOR` user IDs anchored to a decisions-book entry (`Karar No <decision_number>`). Concurrent elections serialize under transaction lock (`lock_election_in_tx`).
  3. **Initial Baseline & Re-Election (`TM-7`):** On the very first election for a role, prior role holders receive a baseline term (`BEFORE_RECORDED_TERMS`) ending on the election date. Re-electing an incumbent closes their prior term at `date` and starts a new term on `date` without revoking access (`TM-7`).
  4. **Handover Overlap Window:** For replaced `SITE_MANAGER`s, an optional `handover_days` (up to `MAX_HANDOVER_DAYS = 30` days) sets `ends_before = max(date, today) + handover_days` so outgoing and incoming managers can co-manage during transition.
  5. **Anti-Self-Audit & Chronology Guards:** Rejects empty elections, non-site candidates, elections on or before an already-recorded election date, and any combination where the same person is simultaneously in office as `SITE_MANAGER` and `AUDITOR`.
- **Acceptance Criteria:**
  - `POST /api/v1/management-terms/elections` creates `management_terms` rows and rejects `handover_days > 30` or self-audit conflicts (`SITE_MANAGER` == `AUDITOR`).
  - Replaced managers remain active until `ends_before` when `handover_days > 0`, while re-elected managers experience zero access interruption.

### STORY-15-03: Assembly Schedule Override & Overdue Detection
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager
- **Database & API:** `V83`; `PUT /api/v1/management-terms/assembly-schedule`
- **Requirements:**
  1. **Management-Plan Schedule Override (`TM-13`, `V83`):** `sites.assembly_plan_month` (1–12) and `sites.assembly_plan_article` allow a site's management plan to override the statutory general assembly month.
  2. **Paired Constraint:** PostgreSQL constraint `assembly_plan_month_article_pair` enforces that `assembly_plan_month` and `assembly_plan_article` are either both `NULL` or both present with a non-empty article reference.
  3. **Overdue Computation (`TM-10`):** `PUT /api/v1/management-terms/assembly-schedule` (`Require(SiteManage)`) updates the override and recalculates `ASSEMBLY_OVERDUE` warnings accordingly.
- **Acceptance Criteria:**
  - Providing `assembly_plan_month` without a non-blank `assembly_plan_article` (or vice versa) is rejected.
  - Clearing both fields reverts the site to the statutory assembly schedule.

### STORY-15-04: Assembly Manager Releases & Adopted Operating Budget
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager, General Assembly
- **Database & API:** `V82`, `V84`; `GET/POST /api/v1/fiscal-years/{fiscal_year}/assembly-decision`
- **Requirements:**
  1. **Manager Release Votes (`TM-5`, `TM-9`, `V82`):** `fiscal_year_assembly_decisions.manager_releases` (`JSONB` array) records each accountable manager's release (*ibra*) vote (`manager_user_id`, `released`). Duplicate votes for the same manager are rejected. If any manager's release is refused (`released = false`), `APPROVED` outcome is blocked (`TM-9`) and the fiscal year cannot transition to `LOCKED`.
  2. **Adopted Operating Budget & Effective Month (`TM-5`, `TM-11`, `V84`):** `fiscal_year_assembly_decisions.adopted_budget` (`JSONB` object) captures the budget and dues adopted by the assembly, and `operating_budgets.effective_from` / `superseded_from` (`V84`) record the month from which the new budget applies so the superseded budget remains the legal basis for earlier months.
  3. **Accountable Prerequisite:** Recording an assembly election alongside a fiscal-year assembly decision requires accountable management for that fiscal year to exist first.
- **Acceptance Criteria:**
  - Recording an `APPROVED` fiscal-year assembly decision with any manager marked `released = false` returns a `409 Conflict` (`TM-9`).
  - Duplicate manager release entries for the same `manager_user_id` return `400/422` validation error.
  - Adopted operating budgets set `effective_from` and mark prior budgets `superseded_from` without retroactively rewriting earlier months' legal basis.

### STORY-15-05: Management Handovers, Snapshot Freeze & Dual Acknowledgements
- **Status:** `IMPLEMENTED`
- **Target Role:** Incoming Site Manager, Outgoing Site Manager
- **Database & API:** `V85`; `GET /api/v1/management-handovers`, `POST /api/v1/management-handovers/{handover_id}/acknowledge`, `POST /api/v1/management-terms/handover-complete`
- **Requirements:**
  1. **Handover Creation (`TM-6`, `TM-7`, `V85`):** Every election naming at least one `SITE_MANAGER` creates a `management_handovers` row (`kind IN ('YEAR_END', 'INTERIM')`, `fiscal_year`, `handover_date`, `decision_number`, `snapshot`, unique per `(site_id, handover_date, decision_number)`, tenant RLS). Auditor-only elections create no handover. Re-election of the same manager still produces a handover (`TM-7`).
  2. **Frozen Book & Document Snapshot (`TM-6`):** `snapshot` (`JSONB` object) freezes financial balances on `handover_date` (including per-unit advance balances), open operational items, and handed-over documents (`DECISION`, `EXPENSE_DOCUMENT`, `AUDIT_REPORT`).
  3. **Dual-Side Party Acknowledgements (`management_handover_parties`):** Records one row per `(handover_id, user_id, side IN ('OUTGOING', 'INCOMING'))`. A re-elected manager appears on both `OUTGOING` and `INCOMING` sides (`TM-7`). Calling `POST /api/v1/management-handovers/{handover_id}/acknowledge` idempotently stamps `acknowledged_at` for every side held by the caller.
  4. **Access Rules (`TM-3`, `TM-4`):** `GET /api/v1/management-handovers` lists handovers newest first; an account no longer in office sees only handovers that name it (`TM-3`), while an out-of-office auditor receives `403 Forbidden` (`TM-4`).
  5. **Early Overlap Completion:** `POST /api/v1/management-terms/handover-complete` (`Require(RoleGrant)` + step-up authentication required) allows an active incoming manager (`ends_before IS NULL`) to end an outgoing co-manager's overlap window early once handover is complete.
- **Acceptance Criteria:**
  - Manager elections (including re-elections) produce a `management_handovers` record with `OUTGOING` and `INCOMING` `management_handover_parties` rows and a valid frozen `snapshot` JSON object.
  - `POST .../acknowledge` succeeds idempotently for named parties and forbids unrelated callers.
  - `POST /api/v1/management-terms/handover-complete` rejects callers without step-up auth or without an open incoming manager term.
