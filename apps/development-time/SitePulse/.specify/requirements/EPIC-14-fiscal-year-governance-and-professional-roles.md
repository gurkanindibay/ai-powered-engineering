# Epic: Fiscal Year Lifecycle, Period Governance, Audit & Professional Roles

> **Epic ID:** EPIC-14
> **Module:** `backend-rust`, `flutter-ui`, `flutter-domain`
> **Status:** IN PROGRESS (`STORY-07-14`..`07-26` & `STORY-14-01`..`14-04` implemented; `STORY-07-27` `PLANNED` with 4 `@pending` scenarios; `STORY-07-28` `DRAFT` with 10 `@pending` scenarios)
> **Target Audience:** `SITE_MANAGER`, `ACCOUNTANT`, `AUDITOR`, `HOME_OWNER`, `HOME_RESIDENT`, `SAAS_ADMIN`
> **Governance:** Turkish Condominium Law (634 Sayılı KMK), KVKK (6698 Sayılı Kanun), Period & Year-End Close Rules (`T1`–`T7`, `Y1`–`Y6`, `CL-*`, `RL-*`, `SM-*`, `RO-*`, `RC-*`, `NT-*`, `TM-*`)
> **Business Value:** Separates fiscal-year lifecycle management, period close/reopen governance, immutable closing & year-end packs, independent audit reporting, external accountant/auditor access control, and site-mode simplification from bank integration (`EPIC-07`).

---

## 1. Epic Overview & Traceability Note

This epic owns the fiscal-year lifecycle (`OPEN` → `CLOSING` → `CLOSED` → `AUDITED` → `LOCKED`), monthly period governance (closing packs, reopen approval precedence, multi-period reopens, change notes, and responsibility transfers), audit board review & annual audit signatures, external accountant/auditor account management with KVKK contact grants, and simple vs. standard site mode.

> **Story ID Preservation:** Stories `STORY-07-14` through `STORY-07-27` were extracted from [`EPIC-07-bank-integration-and-automated-reconciliation.md`](EPIC-07-bank-integration-and-automated-reconciliation.md) while retaining their original `STORY-07-xx` identifiers so existing Gherkin files under [`.specify/features/EPIC-07/`](../features/EPIC-07/) and `covers: SC-07-*` test links remain intact in `scripts/feature_traceability.py`. New domains identified by the requirements compatibility audit (`V70`, `V72`, `V86`, `V89`, `V90`, reopen impact, and withdrawal) are documented in `STORY-14-01` through `STORY-14-04`.

---

## 2. User Stories & Acceptance Criteria

### STORY-07-14: Monthly Closing Pack
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager
- **Requirements:**
  1. Every closing record has a PDF closing pack (`GET /api/v1/dues/periods/{period_id}/closing-pack`) with no manual step (`T2`).
  2. After a re-close, the pack is marked as a revision and lists the difference from the previous version, the reopen reason, and the mandatory change note (`T6`, `V89`).
  3. Every accepted warning (`V69`, `dues_period_snapshots.accepted_warnings`) is stored in PostgreSQL and printed with its written reason (`CL-8`).
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-14-monthly-closing-pack.feature`](../features/EPIC-07/STORY-07-14-monthly-closing-pack.feature).

### STORY-07-15: Month Close Wizard
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager
- **Requirements:**
  1. Closing runs through checklist and preview (`GET /api/v1/dues/close-checks`), warning reasons, confirmation, and result (`UX-4`).
  2. A clean month closes in at most three taps from the dashboard (`FB-2`).
  3. Closing a later month (`POST /api/v1/dues/periods/{period_id}/close-through`) closes earlier open months oldest first (`CL-4`), and every accepted warning carries a written reason (`CL-8`).
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-15-month-close-wizard.feature`](../features/EPIC-07/STORY-07-15-month-close-wizard.feature).

### STORY-07-16: Accountant Role, Multi-Site Access & KVKK Contact Grants
- **Status:** `IMPLEMENTED`
- **Target Role:** Accountant, Site Manager, SaaS Admin
- **Database & API:** `V73`, `V76`; `POST/DELETE /api/v1/saas/accountants/assignments`, `POST/DELETE /api/v1/site-admin/accountants/{user_id}`, `POST/DELETE /api/v1/collections/cases/{id}/accountant-contact-access`
- **Requirements:**
  1. **Accountant Role & Multi-Site Assignment (`RL-1`):** `ACCOUNTANT` is a first-class role in `users`, `persons`, and `user_site_roles` (`V73`). An accountant can be assigned to multiple sites, switches between assigned sites, and is refused finance access to unassigned sites.
  2. **KVKK Contact Redaction & Case Grants (`RL-4`):** Without a current grant, an accountant sees resident names and unit labels while contact data (phone/email/TCKN) remains redacted. Time-limited, per-case grants in `accountant_contact_grants` (`valid_from`, `expires_at > valid_from`, `reason`, `revoked_at`, `revoked_by`) expose contact details solely for that collection case and are fully audited.
  3. **Close Authority & Permission Boundaries (`CL-3`, `PM-1`):** When an active accountant with an active data processing agreement is assigned to a site, the accountant holds primary period- and year-close authority (`PeriodClose`) while the manager serves as fallback only when no accountant is assigned. Site setup, fiscal-year start configuration, and payment reversals remain forbidden to the `ACCOUNTANT` role.
- **Acceptance Criteria:**
  - `SC-07-16-01`..`04` pass, verifying multi-site assignment, KVKK contact redaction with case-scoped grants, accountant close precedence, and role permission boundaries.
  - Executable scenarios: [`STORY-07-16-accountant-role-and-permissions.feature`](../features/EPIC-07/STORY-07-16-accountant-role-and-permissions.feature).

### STORY-07-17: Fiscal Year Close
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager, Accountant
- **Database & API:** `V68`, `V74`; `GET /api/v1/fiscal-years`, `GET /api/v1/fiscal-years/{year}`, `GET /api/v1/fiscal-years/{year}/close-preview`, `POST /api/v1/fiscal-years/{year}/close`, `GET/PUT /api/v1/fiscal-year-settings`
- **Requirements:**
  1. `sites.fiscal_year_start_month` (1–12, default 1) and `fiscal_year_start_effective_on` govern fiscal year boundaries (`V68`). The `fiscal_years` table tracks `OPEN`, `CLOSING`, `CLOSED`, `AUDITED`, and `LOCKED` states with `snapshot_version`, `snapshot_voided`, `audit_signature_voided`, and `rejection_flag`.
  2. A fiscal year page shows the 12-month strip, the year state, and the `YC1`–`YC6` readiness checks (`UX-9`, `FY-6`).
  3. One wizard session closes the remaining open months and then closes the fiscal year (`FB-4`).
  4. Year close (`Y2`) stores an immutable, versioned snapshot (`fiscal_year_snapshots`, `V74`) of income, expense, per-unit balances, debtors, reserve fund, and capital project balances.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-17-year-close.feature`](../features/EPIC-07/STORY-07-17-year-close.feature).

### STORY-07-18: Accountant Board Across Sites
- **Status:** `IMPLEMENTED`
- **Target Role:** Accountant
- **API:** `GET /api/v1/accountant/board` (`SelfOnly`)
- **Requirements:**
  1. Displays one row per assigned site showing oldest open month, checklist status, automatic close date, and days past the close day (`UX-7`).
  2. Provides filters for blocked, ready to close, waiting for auditor, and year-end due.
  3. Opening a row switches the active session to that site (`RL-1`), exposing the month close wizard and the fiscal year page.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-18-accountant-board.feature`](../features/EPIC-07/STORY-07-18-accountant-board.feature).

### STORY-07-19: Period Reopen Approvals & Auditor Precedence
- **Status:** `IMPLEMENTED`
- **Target Role:** Auditor, Site Manager, Accountant
- **Database & API:** `V75`, `V86`; `POST /api/v1/dues/periods/{period_id}/reopen`, `POST /api/v1/dues/periods/{period_id}/reopen-with-later-months`, `GET /api/v1/dues/periods/{period_id}/reopen-impact`, `GET /api/v1/dues/period-reopen-requests`, `POST /api/v1/dues/period-reopen-requests/{request_id}/decide`, `POST /api/v1/dues/period-reopen-requests/{request_id}/withdraw`
- **Requirements:**
  1. **Site Isolation & Single Pending Request (`RL-2`, `RO-2`):** Auditors only view reopen requests for their assigned site(s); residents cannot list reopen requests. At most one pending reopen request is permitted per site.
  2. **Locked Fiscal Year Guard (`RC-8`, `FY-5`):** Closed billing periods belonging to a `LOCKED` fiscal year refuse reopen requests without creating a request row.
  3. **Auditor Precedence & Serialized Roster (`T5`, `SM-5`, `EC-17`, `V75`):** Roster changes (`SITE_MANAGER`, `AUDITOR`, `ACCOUNTANT`) serialize with reopen decisions under `sp_lock_site_manager_roster` (`V75`) and `sp_lock_professional_roster` (`V76`). When an active auditor is assigned, only the auditor can approve a reopen request. When no auditor is assigned, a sole manager's self-approval requires recent password verification (`STEP_UP_REQUIRED`), and an accountant-initiated request is approved by the manager with step-up (never self-approved by a requesting manager).
  4. **Reopen Impact Preview, Multi-Period Bundling & Withdrawal:** See [`STORY-14-01`](#story-14-01-multi-period-reopen-impact-preview-withdrawal--reclose-change-note) for `GET .../reopen-impact` (`RO-7`), `POST .../reopen-with-later-months` (`RO-1`, `RC-7`, `V86`), and `POST .../withdraw` requirements.
- **Acceptance Criteria:**
  - `SC-07-19-01`..`08` pass, covering auditor isolation/precedence, sole-manager step-up, locked-year refusal, single-pending constraint, accountant-manager flow, impact preview, and multi-period reopen.
  - Executable scenarios: [`STORY-07-19-period-reopen-approvals.feature`](../features/EPIC-07/STORY-07-19-period-reopen-approvals.feature).

### STORY-07-20: Year-End Pack PDF (8 Parts) & Final Per-Unit Year Statements
- **Status:** `IMPLEMENTED`
- **Target Role:** Accountant, Site Manager, Resident
- **Database & API:** `V74`, `V87`; `GET /api/v1/fiscal-years/{fiscal_year}/year-end-pack`, `GET /api/v1/fiscal-years/{fiscal_year}/unit-statements`, `GET /api/v1/fiscal-years/{fiscal_year}/units/{unit_id}/statement`, `GET /api/v1/fiscal-years/{fiscal_year}/units/{unit_id}/statement/pdf`
- **Requirements:**
  1. **Snapshot-Only Rendering (`FY-3`, `FY-4`, `Y2`, `Y4`):** The year-end pack PDF and per-unit year statements are generated exclusively from the immutable `fiscal_year_snapshots` record (`V74`), never mutating after later live edits. Draft snapshots at `Y2` are labeled `"Denetim için taslak"`; reopening a month (`Y5`) voids the snapshot (`"Geçersiz (Y5)"` / `VOIDED`) across persistence reloads.
  2. **Eight Required Parts (+ Conditional Part 9):**
     - Part 1: Income and expense report (`1. Gelir ve gider raporu`).
     - Part 2: Per-unit year-end balance summary (`2. Daire bazında yıl sonu hesap özeti`).
     - Part 3: Debtors list and aging (`3. Borçlu listesi ve yaşlandırma`).
     - Part 4: Reserve fund and capital projects (`4. Yedek akçe ve sermaye projeleri`).
     - Part 5: Prior-period adjustments, responsibility transfers, and reopens (`5. Geçmiş dönem düzeltmeleri, sorumluluk devirleri ve yeniden açmalar`), tagging `self_approved` actions (`V87`) with `"kendi onayı"` (`SM-5`, `EC-12`).
     - Part 6: Audit report, findings, and audit board dissent notes (`6. Denetim raporu ve bulgular`).
     - Part 7: Next-year operating budget (`7. Gelecek yıl işletme projesi`).
     - Part 8: Monthly closing history (`8. Aylık kapanış geçmişi`), printing Turkish review labels in the `"Denetim"` column rather than raw status codes.
     - Part 9 (Conditional `TM-8`): Figures split by manager (`9. Yönetici bazında rakamlar`) when management changed mid-year (omitted on re-election or joint managers serving the entire year).
  3. **Prior-Year Debts (`FY-4`):** Unpaid prior-year liabilities remain attached to their original month and due date and appear in `opening_balance` and `carried_forward_debts`.
- **Acceptance Criteria:**
  - `SC-07-20-01`..`08` pass, verifying draft/final/voided snapshot lifecycle, all 8 parts + conditional Part 9, `"kendi onayı"` and Turkish review labels, `carried_forward_debts`, and HTTP PDF/JSON endpoints.
  - Executable scenarios: [`STORY-07-20-year-end-pack-and-statements.feature`](../features/EPIC-07/STORY-07-20-year-end-pack-and-statements.feature).

### STORY-07-21: Period Timeline
- **Status:** `IMPLEMENTED` (debt month state on the resident statement only)
- **Target Role:** Site Manager, Resident
- **Requirements:**
  1. Every month shows its state, one next step, and its owner (`UX-1`).
  2. An unavailable action stays visible, disabled, with its rule and the alternative (`UX-2`).
  3. Manager screens use the simple state labels and hide `DRAFT` (`SM-4`).
  4. A debt on a resident statement shows its month and that month's state (`UX-8`).
  5. With an accountant assigned, the manager sees the accountant as the closer and cannot close (`CL-3`).
  6. Months are grouped by fiscal year, newest first, under the year's state, next step, owner, and 12-month strip (`UX-3`, `FY-6`). The running year is included before it has a stored record.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-21-period-timeline.feature`](../features/EPIC-07/STORY-07-21-period-timeline.feature).

### STORY-07-22: Accountant and Auditor Accounts
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager, SaaS Admin, Accountant, Auditor
- **Database & API:** `V76`; `GET/POST/DELETE /api/v1/site-admin/professionals*`, `PUT /api/v1/site-admin/professionals/{user_id}/agreement`, `GET/POST/DELETE /api/v1/saas/sites/{site_id}/professionals*`, `PUT /api/v1/saas/sites/{site_id}/professionals/{user_id}/agreement`
- **Requirements:**
  1. A manager (or SaaS admin, for any site) invites by e-mail; the person sets their own password through a single-use activation link, and the response never reveals whether an account already existed (`RL-7`).
  2. One account can hold multiple `(site, role)` profiles (`auth_sessions.active_role`, `V76`) and switch between them (`RL-8`).
  3. The same person is never both `SITE_MANAGER` and `AUDITOR` of one site (`RL-9`, enforced by database trigger `sp_forbid_self_audit`).
  4. An accountant has no access to a site until the signed data processing agreement (`accountant_data_agreements`, `V76`) is recorded (`RL-4`).
  5. Removing someone revokes access and open sessions for the site immediately while preserving historical records (`RL-7`).
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-22-accountant-auditor-accounts.feature`](../features/EPIC-07/STORY-07-22-accountant-auditor-accounts.feature).

### STORY-07-23: Site Mode
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager, Accountant
- **Database & API:** `V77`; `GET/PUT /api/v1/site-mode`
- **Requirements:**
  1. A site is in `SIMPLE` mode while no accountant is assigned and in `STANDARD` mode while one is (`accountant_present`); the manager can switch either way, and every switch writes `SITE_MODE_CHANGED` (`SM-1`, `PM-1`).
  2. The mode never weakens a lock, check result, correction path, or year transition (`SM-2`).
  3. In `SIMPLE` mode, auto-close is on until the close policy is saved (`auto_close_chosen`), and automatic close accepts `C7` and `C8` with the system reason while `C9` and every blocking check still halt it (`SM-3`).
  4. A simple-mode manager has no period task until a month's auto-close date has passed with the month still open; the dashboard shows the year card and the close wizard lists only failing and warning checks (`SM-4`, `FB-1`).
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-23-site-mode.feature`](../features/EPIC-07/STORY-07-23-site-mode.feature).

### STORY-07-24: Audit Report Signature for the Year (Y3)
- **Status:** `IMPLEMENTED`
- **Target Role:** Auditor, Site Manager
- **Database & API:** `V78`; `GET /api/v1/fiscal-years/{fiscal_year}/audit-report`, `POST /api/v1/fiscal-years/{fiscal_year}/audit-report/sign`, `GET /api/v1/fiscal-years/{fiscal_year}/audit-report/pdf`, `PUT /api/v1/fiscal-year-settings/audit-board`
- **Requirements:**
  1. **Single-Auditor Signature (`Y3`):** A `CLOSED` fiscal year with an active auditor and zero open blocking findings transitions to `AUDITED` when the auditor signs `fiscal_year_audit_reports` (`PENDING` → `SIGNED`) and produces the audit report PDF.
  2. **Blocking Finding Enforcement (`Y3`):** Any active auditor on the site may record or resolve a blocking finding by ID; open blocking findings refuse audit report signature and keep the year `CLOSED`.
  3. **No Independent Review Fallback (`RL-3`):** Only when a site has no active auditor may the site manager record `"no independent review"` (`no_independent_review = true`), transitioning the year `CLOSED` → `AUDITED`.
  4. **Audit Board Majority & Unanimity (`RL-5`):** On sites with a multi-person audit board, majority approval signs the report by default unless `sites.audit_board_unanimity_required` is enabled (`PUT /api/v1/fiscal-year-settings/audit-board`), which requires all board members to approve. Dissenting votes and written notes are captured in `signatures` and printed in Part 6 of the year-end pack.
- **Acceptance Criteria:**
  - `SC-07-24-01`..`06` pass, covering single-auditor sign-off, blocking finding refusal, no-independent-review fallback, board majority with dissent notes, board unanimity, and HTTP endpoints.
  - Executable scenarios: [`STORY-07-24-audit-report-signature.feature`](../features/EPIC-07/STORY-07-24-audit-report-signature.feature).

### STORY-07-25: Auditor Monthly Review
- **Status:** `IMPLEMENTED`
- **Target Role:** Auditor, Site Manager
- **Database & API:** `V79`, `V90`; `POST /api/v1/dues/periods/{period_id}/review`
- **Requirements:**
  1. Closed months await auditor review; findings are recorded and reported, and a reopened month requires a fresh review (`UX-6`, `T3`, `LC-2`, `RO-6`, `RL-6`, `FB-5`).
  2. The site configures `sites.auditor_review_interval_months` (1–12, default 3 / quarterly, `V79`).
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-25-auditor-monthly-review.feature`](../features/EPIC-07/STORY-07-25-auditor-monthly-review.feature).

### STORY-07-26: Fiscal Year Assembly Decision Capture (Y4, Y6, T7, FY-5)
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager
- **Database & API:** `V80`; `GET/POST /api/v1/fiscal-years/{fiscal_year}/assembly-decision`
- **Requirements:**
  1. Records the general assembly's approval (`Y4`, transitioning `AUDITED` → `LOCKED`, finalizing the year snapshot, and cascading `LOCKED` via `T7` to all months, refusing reopens via `FY-5` / `RC-8`) or rejection (`Y6`, keeping the year `AUDITED` with `rejection_flag = true` and `"Genel kurul onaylamadı"`), linked to an `assembly_decisions` entry (`decision_id`, `decision_number`, `call_number` 1 or 2).
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-26-assembly-decision.feature`](../features/EPIC-07/STORY-07-26-assembly-decision.feature).

### STORY-07-27: Usability Release Gates (UT-1–UT-4)
- **Status:** `PLANNED`
- **Target Role:** Small-site manager, Accountant
- **Requirements:**
  1. Three small-site managers and one accountant untrained on SitePulse finish the slice's tasks unaided within the friction budget (`UT-1`, `UT-2`, `UT-3`; `UT-4` before Slice 6).
  2. Each participant performs only the parts permitted by their role: an accountant closes months and a year but never records the manager-only assembly decision.
  3. A failed task becomes an issue against the causing rule or screen; sessions follow [USABILITY_TEST_PROTOCOL.md](../../docs/testing/USABILITY_TEST_PROTOCOL.md), and passing gates release the slice without marking Gherkin scenarios verified.
- **Acceptance Criteria:**
  Executable scenarios: [`STORY-07-27-usability-and-release-gates.feature`](../features/EPIC-07/STORY-07-27-usability-and-release-gates.feature).

---

### STORY-07-28: Opening Balances & First Fiscal Year of a Mid-Year Site (#1739)
- **Status:** `DRAFT`, waiting for product-owner review.
- **Specification:** [SPEC-010](../specs/010-opening-balances-first-fiscal-year/spec.md) (rules `OB-1`–`OB-16` and open questions).
  Executable scenarios: [`STORY-07-28-opening-balances-first-fiscal-year.feature`](../features/EPIC-07/STORY-07-28-opening-balances-first-fiscal-year.feature).

---

### STORY-14-01: Multi-Period Reopen, Impact Preview, Withdrawal & Reclose Change Note
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager, Accountant, Auditor
- **Database & API:** `V86`, `V89`; `GET /api/v1/dues/periods/{period_id}/reopen-impact`, `POST /api/v1/dues/periods/{period_id}/reopen-with-later-months`, `POST /api/v1/dues/period-reopen-requests/{request_id}/withdraw`
- **Requirements:**
  1. **Multi-Period Reopen (`V86`, `RO-1`, `RC-7`):** `dues_period_reopen_requests.additional_period_ids` (`BIGINT[]`) anchors on the earliest closed period (`period_id`) and stores all later closed months in the same fiscal year so one approval reopens the entire contiguous tail; requesting an earlier closed month without `include_later_months` returns `RC-7` conflict.
  2. **Reopen Impact Preview (`RO-7`):** `GET /api/v1/dues/periods/{period_id}/reopen-impact` inspects sent `PERIOD_CLOSED_STATEMENT` / `PERIOD_RECLOSED_REVISED_STATEMENT` notifications across the target (and optional later) periods to report affected unit numbers and threshold warnings without blocking submission.
  3. **Requester Withdrawal:** Only the original requester of a `PENDING` reopen request may withdraw it via `POST /api/v1/dues/period-reopen-requests/{request_id}/withdraw`.
  4. **Mandatory Reclose Change Note (`V89`, `T6`):** `dues_period_snapshots.change_note` is required (minimum 10 trimmed characters) when a user re-closes a reopened period (`PeriodTransition::Reclose`), is omitted for initial closes and system auto-closes, and is printed in the closing pack and history.
- **Acceptance Criteria:**
  - Reopening an earlier month without `include_later_months` is refused with `RC-7`; `reopen-with-later-months` persists `additional_period_ids` and reopens all covered months atomically on approval.
  - Cross-fiscal-year later months cannot be bundled into a single reopen request.
  - `reopen-impact` returns sorted affected units and `exceeds_threshold` flag accurately.
  - `withdraw` rejects non-requesters (`403`) and non-pending requests (`409`).
  - Manual re-close rejects missing or `< 10` char `change_note` and persists valid notes to `dues_period_snapshots.change_note`.

### STORY-14-02: Responsibility Transfer Accrual Correction
- **Status:** `IMPLEMENTED`
- **Target Role:** Site Manager, Accountant
- **Database & Backend:** `V70`; `correction_service.rs`, `sale_clearance_service.rs`, `occupancy_service.rs`
- **Requirements:**
  1. `accrual_corrections_kind_check` (`V70`) permits `'RESPONSIBILITY_TRANSFER'` alongside `'CANCEL'`, `'REISSUE'`, `'SPLIT_REISSUE'`, and `'CREDIT_NOTE'`.
  2. Sale clearance and occupancy transitions can issue `RESPONSIBILITY_TRANSFER` corrections to transfer liability responsibility between owner/tenant parties without altering or deleting closed-period historical facts.
  3. Self-approved adjustments/corrections (`V87`, `self_approved BOOLEAN`) and responsibility transfers are surfaced in Part 5 of the Year-End Pack (`5. Geçmiş dönem düzeltmeleri, sorumluluk devirleri ve yeniden açmalar`).
- **Acceptance Criteria:**
  - `RESPONSIBILITY_TRANSFER` corrections persist cleanly in `accrual_corrections` and respect closed/locked period guards.
  - Year-End Pack Part 5 lists responsibility transfer events and tags self-approved actions with `"kendi onayı"`.

### STORY-14-03: Period & Fiscal-Year Notification Categories & KVKK Routing
- **Status:** `IMPLEMENTED`
- **Target Role:** Closer, Site Manager, Auditor, Accountant, Requester, Owner, Tenant
- **Database & Backend:** `V72`; `period_notification_service.rs`
- **Requirements:**
  1. `notifications.category` (`VARCHAR(50)`, `V72`) enforces `chk_notification_category` covering all 15 period/fiscal-year lifecycle categories (8 `PERIOD_*`: `PERIOD_CLOSE_DEADLINE`, `PERIOD_AUTO_CLOSE_FAILED`, `PERIOD_CLOSED_STATEMENT`, `PERIOD_RECLOSED_REVISED_STATEMENT`, `PERIOD_FINDING_RAISED`, `PERIOD_REOPEN_REQUESTED`, `PERIOD_REOPEN_APPROVED`, `PERIOD_REOPEN_REJECTED`; `YEAR_END_PACK_READY`; and 6 `FISCAL_YEAR_*`: `FISCAL_YEAR_CLOSING_STARTED`, `FISCAL_YEAR_CLOSED`, `FISCAL_YEAR_AUDITED`, `FISCAL_YEAR_LOCKED`, `FISCAL_YEAR_REOPENED`, `FISCAL_YEAR_ASSEMBLY_REJECTED`) plus `KMK22_TENANT_OVERDUE_NOTICE`.
  2. `chk_notification_debt_personal` ensures `PERIOD_CLOSED_STATEMENT` and `PERIOD_RECLOSED_REVISED_STATEMENT` are delivered only via personal channels (`EMAIL`, `SMS`, `PUSH`, `WHATSAPP`, `LETTER`) or marked `BLOCKED` under KVKK consent/opt-out rules.
  3. Role dispatch follows the `NT-1` matrix in `PeriodNotificationEvent::expected_roles` (14 active `PERIOD_*` / `FISCAL_YEAR_*` runtime events; e.g., `ReopenRequested` → `Auditor` + `SiteManager`; `YearLocked` → `Owner` + `Accountant` + `Auditor` + `SiteManager`; `YearReopened` → `Auditor` + `Accountant`).
- **Acceptance Criteria:**
  - All 15 period/fiscal-year `V72` categories (and the 14 dispatched `PeriodNotificationEvent` variants) pass PostgreSQL check constraints and route through `NotificationService::deliver`.
  - Monthly statement and revised statement deliveries respect personal-channel KVKK rules and mark opted-out recipients `BLOCKED`.

### STORY-14-04: Audit Board Monthly Review Voting
- **Status:** `IMPLEMENTED`
- **Target Role:** Auditor
- **Database & API:** `V90`; `POST /api/v1/dues/periods/{period_id}/review`, `billing_period_review_service.rs`
- **Requirements:**
  1. `dues_periods.review_votes` (`JSONB`, `V90`) stores the open monthly review round as `{"user_id", "target_status", "note"}` entries (`REVIEWED | FINDING_RAISED | FINDING_RESOLVED`).
  2. On multi-auditor sites (`RL-5`), `plan_board_review` aggregates board votes using majority by default or unanimity when `sites.audit_board_unanimity_required` is enabled; single-auditor sites resolve immediately on one vote.
  3. `FINDING_RAISED` requires a non-blank comment (≤ 500 chars) and notifies `Closer` + `SiteManager`.
  4. The open `review_votes` round clears once the round outcome is applied or when the period is reopened/reclosed, while every individual vote remains in the audit trail as a `DUES_PERIOD_REVIEW_VOTED` event.
- **Acceptance Criteria:**
  - Multi-auditor monthly review holds pending votes in `dues_periods.review_votes` until majority/unanimity threshold is met.
  - Blank finding comments or comments over 500 characters are rejected; non-auditors receive `403`.
  - Applying an outcome or reopening/reclosing the month clears `review_votes` while preserving `DUES_PERIOD_REVIEW_VOTED` audit records.

---

## 3. Verification & Traceability

- `STORY-07-14`..`07-27` remain traced by `python3 apps/development-time/SitePulse/scripts/feature_traceability.py check` via `.specify/features/EPIC-07/STORY-07-14..27*.feature` and linked backend/Flutter tests.
- All governance tables (`fiscal_years`, `fiscal_year_snapshots`, `fiscal_year_audit_reports`, `fiscal_year_assembly_decisions`, `accountant_contact_grants`, `accountant_data_agreements`) enforce PostgreSQL tenant RLS (`site_id = sp_tenant_site()`).
