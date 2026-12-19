# Security and Audit Screen: Usability and Functionality Analysis

> **Date:** 2026-12-19
> **Scope:** The **Security and audit** button in the profile sheet and the screen it opens (`SecurityCenterPage`), together with its data source and backend endpoints.
> **Normative standard:** [UX_USABILITY_STANDARDS.md](../standards/UX_USABILITY_STANDARDS.md) (`UX-01` – `UX-12`)
> **Intended behaviour:** [ROLE_BASED_AUTH_AND_AUDIT_ARCHITECTURE_REPORT.md §6.4–6.5](../architecture/ROLE_BASED_AUTH_AND_AUDIT_ARCHITECTURE_REPORT.md)
> **Method:** I read the source code. I did not run the screen or test it with users.

---

## 1. Summary

The screen does two separate jobs:

1. **Step-up verification.** The user re-enters their password, and sensitive actions are then allowed for five minutes.
2. **Audit log viewer.** Users with `AUDIT_LOG_READ` see a list of events. Users with `AUDIT_LOG_EXPORT` can also open an "export".

The security model underneath is sound. Routes check permissions (`Require(AuditLogRead)` and `Require(AuditLogExport)`), results are limited to the user's tenant, and audit records cannot be changed. Every read and export also writes its own audit event.

The screen itself is still a **developer-grade prototype**. It shows raw database values. It is in English inside a Turkish app. Its "export" does not export anything. It has no filters, even though the architecture report requires bounded filters (§6.4). The step-up form is mostly redundant, because the app already asks for the password on demand through `showStepUpPrompt` exactly when an action needs it.

| Dimension | Rating | Main reason |
| --- | :---: | --- |
| Security / authorization correctness | **Good** | Permission-gated routes, tenant scope, immutable evidence, rate-limited step-up |
| Functional completeness (audit) | **Weak** | No filters, no detail view, export is an on-screen JSON dump |
| Functional value (step-up) | **Low** | Duplicates the on-demand prompt; no visible state or expiry |
| Information readability | **Poor** | Raw action codes, ISO timestamps, actor IDs, raw outcome enums |
| Language / copy consistency | **Poor** | English screen in a Turkish UI; the sibling prompt is Turkish |
| Feedback and error states | **Weak** | Misleading messages for rate limits and server errors; empty state shown on failure |
| Discoverability / IA | **Weak** | Shown to every role; residents see only a password box with no context |

---

## 2. Feature inventory

| Piece | Location | Behaviour |
| --- | --- | --- |
| Entry button | `flutter/lib/ui/components/profile_role_sheet.dart:433-445` | `OutlinedButton` "Security and audit", shown **to every role** with no permission check |
| Screen | `flutter/lib/ui/components/security_center_page.dart:12-149` | Fullscreen page: "Your current authorized scope" |
| Step-up | `security_center_page.dart:46-66` → `POST /api/v1/auth/step-up` (`backend/src/security.rs:596`) | Password is checked with argon2, at most 10 attempts per minute per session; on success sets `auth_sessions.stepped_up_at` |
| Event list | `security_center_page.dart:68-102` → `GET /api/v1/audit/events?limit=100&before=<id>` (`backend/src/authorization.rs:480-508`) | Newest first, cursor pagination by `event_id`; writes an `AUDIT_LOG_READ` event |
| Export | Same handler via `/api/v1/audit/export` | Always the latest 100 rows, all columns (`row_to_json`), shown as `SelectableText`; writes an `AUDIT_LOG_EXPORTED` event |
| On-demand step-up | `flutter/lib/ui/components/step_up_prompt.dart` | Turkish, gives the reason, validates input, and retries the action. Used by finance, people, management terms, fiscal year and professionals |

Role access (`backend/src/models/permissions.rs:181-205`): **SiteManager** can read and export. **SaasAdmin** can read, but only events with no site attached (platform events). **Residents and owners** can only use step-up.

---

## 3. Functional findings

### F-1. Export is not an export (High)
- The button label says "Open recent events for export" and shows a download icon (`security_center_page.dart:130-133`). It opens an on-screen page of indented JSON (`:79-81`). No file is created, and there is no CSV/JSON download, share or copy action.
- The export ignores pagination and filters. It always returns the latest 100 rows, although the backend allows up to 1000 (`authorization.rs:493`).
- The architecture catalog says `AUDIT_LOG_EXPORTED` should record a *filter summary and row count* (§6.5). The handler records neither (`authorization.rs:506`).
- The export shows **every column**, including `source_ip`, `user_agent`, `session_reference` and `changes`. These are PII and session data, and they sit in selectable on-screen text with no step-up check.

### F-2. No filtering, search or date range (High)
§6.4 requires "bounded filters and pagination". Only pagination exists. To find "who reversed payment X last month", a manager has to page backwards 100 events at a time, with no way to filter by action, actor, resource, outcome or date.

### F-3. Viewing the log adds noise to the log (Medium)
Every list fetch and every "Load older events" click writes an `AUDIT_LOG_READ` row (`authorization.rs:501-506`). The next time the manager opens the screen, their own earlier reads sit at the top of the feed. Recording reads is required, but the default view should hide audit-of-audit events or let the user toggle them.

### F-4. The step-up section adds little value (Medium)
- The real flow is on demand. The server answers `STEP_UP_REQUIRED`, `showStepUpPrompt`/`runWithStepUp` asks for the password, and the action is retried.
- Verifying in advance on this screen gives no feedback on **what** becomes unlocked, **whether** the session is already verified, or **when** it expires. After the message there is no countdown or status. Once the user leaves the screen, there is no trace of it.
- Residents and owners see only this section, a lone password field with no explanation (the test confirms this layout: `flutter/test/session_security_test.dart:172-180`).

### F-5. Error handling hides the real cause (Medium)
- `verifyStepUpPassword` returns `false` for **any** non-200 response (`flutter/packages/sitepulse_data/lib/data/datasources/auth_security_remote_datasource.dart:78`). Rate limiting (429), server errors (5xx) and an expired session (401) all show "Verification failed. Check your password", which sends the user to retype a password that may be correct.
- An empty password is sent to the server. The sibling `StepUpPromptPage` checks for this first (`step_up_prompt.dart:68-71`).
- `fetchAuditEvents` has **no timeout**, unlike the other calls in the same datasource (15 s). A request that hangs leaves the progress bar running forever.
- After a failed load, `_events` is empty and `_busy` is false, so the screen shows **both** "Audit access is unavailable…" and "No events in your scope." (`security_center_page.dart:139`). The second line suggests the log is empty when it simply failed to load.
- `_more` starts as `true` and stays `true` after an error, so "Load older events" appears even when nothing has loaded.

### F-6. Shared busy flag (Low)
One `_busy` flag covers verify, list and export. Verifying disables "Load older events" and the export button, and the reverse. The `LinearProgressIndicator` sits at the bottom of the column, so on a long list the user cannot see it after scrolling.

### F-7. Type fragility (Low)
`rows.last['event_id'] as int` (`:85`) and untyped `Map<String, dynamic>` rows everywhere. If the backend changes a field type or name, the screen fails at runtime or shows the text `null`, not a compile error. A typed `AuditEvent` domain model would catch this.

---

## 4. Usability findings

### U-1. Language mismatch (`UX-10`) (High)
The profile sheet around the button is Turkish ("Şifre Değiştir", "Görünüm"), and so is the sibling `StepUpPromptPage` ("Şifrenizi doğrulayın", "Doğrula ve devam et"). This screen is entirely English: button label, title, subtitle, section headings, buttons, messages and empty state.

### U-2. Raw, unreadable event rows (`UX-08`, `UX-10`) (High)
Each row (`security_center_page.dart:134-138`) shows:
- **title:** raw action code, for example `payment_entries.UPDATE`, `AUDIT_LOG_READ`, `PAYMENT_REVERSED`
- **subtitle:** raw ISO timestamp `2026-12-19T10:14:03.512+00:00` · actor UUID or `SERVICE`, then `resource_type resource_id`
- **trailing:** `SUCCESS` / `DENIED` / `FAILURE` as plain text

A site manager cannot tell who did what. Needed changes: human-readable Turkish action labels, localized relative or absolute time, actor **name**, a resource link, and colour or icon coding for the outcome (with text kept for accessibility).

### U-3. No detail view (Medium)
The `changes` JSONB (field-level before/after), `actor_role`, `support_grant_id` and `request_id` are fetched but never shown. Tapping a row does nothing. Support-grant use in particular, where a platform operator accessed tenant data, should stand out and be easy to inspect.

### U-4. Unclear purpose and entry point (`UX-06`) (Medium)
- "Security and audit" groups two unrelated jobs: a personal password re-check and an organisation-wide compliance log.
- The button is shown to all roles. For residents, the screen has no audit content and no explanation of why they would verify.
- The subtitle "Your current authorized scope" does not say what that scope is (which site, which permissions).
- The button style differs from its neighbour. "Şifre Değiştir" uses a full-width, cyan-accented outlined button. This one uses a default `OutlinedButton.icon` that is not full width (`profile_role_sheet.dart:404-445`).

### U-5. Weak form and feedback patterns (`UX-05`, `UX-09`) (Medium)
- The password field has no visibility toggle, no inline validation and no `errorText`. Feedback is a plain `Text` below the button, not the semantic `SpToast`/guidance components.
- The busy state of the verify button only disables it. There is no spinner, unlike `StepUpPromptPage`.
- The section headings use inline `TextStyle(fontWeight: w600)`, not `TextTheme`/design-system tokens (`UX-04`).

### U-6. Export view is hard to use (`UX-09`) (Medium)
Up to 100 events of indented JSON in one `SelectableText`. Copying it means manually selecting a very long text on a phone. There is no "Copy all", even though `sp_clipboard.dart` exists for this, and no file share.

### U-7. Accessibility (`UX-01`) (Low)
The outcome is shown only as uppercase text in the trailing slot, with no semantic label. The two-line subtitle joins values with `·` and `\n`, so a screen reader reads it as one long string. Rows are `ListTile`s with no `onTap`, so they are not focusable as actionable items.

---

## 5. What works well

- Server-side enforcement is correct and does not depend on the UI. Hiding the audit section in Flutter is only cosmetic.
- Tenant isolation (`site_id IS NOT DISTINCT FROM $1`) and immutable, transactional audit evidence (V19 triggers).
- Audit reads and exports are themselves audited, as the architecture requires.
- Step-up uses argon2 in a bounded `spawn_blocking` pool, is rate-limited per session, rejects oversized passwords, and clears the field right after submit.
- Cursor pagination by `event_id` is stable and uses the `audit_events_site_time` index.
- Test IDs exist for every interactive element, and a widget test covers resident gating.

---

## 6. Recommendations (prioritised)

| # | Recommendation | Addresses | Effort |
| --- | --- | --- | :---: |
| R-1 | Localize the screen to Turkish and align copy with `StepUpPromptPage` | U-1 | S |
| R-2 | Show audit rows in readable form: action label map, localized time, actor display name (resolve server-side), outcome chip | U-2, U-7 | M |
| R-3 | Add filters to `/audit/events` and the UI: date range, action category, actor, outcome; record the filter summary and row count on export | F-2, F-1 | M–L |
| R-4 | Make export real: generate CSV/JSON server-side for the current filter, download or share it via the platform, require step-up, and leave out or mask `source_ip`/`user_agent` unless explicitly asked for | F-1, U-6 | M |
| R-5 | Add an event detail sheet: `changes` before/after diff, request ID (copy via `sp_clipboard`), support grant highlight | U-3 | M |
| R-6 | Hide `AUDIT_LOG_READ`/`AUDIT_LOG_EXPORTED` events by default (toggle "Show audit access events") | F-3 | S |
| R-7 | Map step-up errors by status code (401 → session expired, 429 → "too many attempts, wait a minute", 5xx → server unreachable); add an empty-input check; add a 15 s timeout to `fetchAuditEvents` | F-5 | S |
| R-8 | Fix the state logic: no empty state after an error, set `_more` from the first successful page, separate busy flags, inline loader per section | F-5, F-6 | S |
| R-9 | Rethink step-up on this screen: either remove it (rely on the on-demand prompt) or show the current status and expiry countdown ("Doğrulandı · 4:12 kaldı") and list what it unlocks | F-4, U-4 | S–M |
| R-10 | Show the entry button only to roles with `AUDIT_LOG_READ`. Rename it to "Denetim kayıtları" (audit log). Match the full-width style of the neighbouring button | U-4 | S |
| R-11 | Introduce a typed `AuditEvent` model in `sitepulse_domain` and parse in the datasource | F-7 | S |
| R-12 | Tests: widget tests for error vs empty states, step-up status mapping, filter round-trip; a Gherkin scenario for audit access under the relevant epic (tag `@pending` until automated) | All | M |

**Suggested order:** R-1, R-7, R-8 and R-10 are small, low-risk wins and fit in one PR. R-2, R-5 and R-6 make the viewer usable. R-3 and R-4 close the gap with the architecture spec (§6.4–6.5) and need backend changes.

---

## 7. Open questions

1. Should SaaS administrators see tenant events here during an active support grant, or only platform events (current behaviour)?
2. Is an on-device export acceptable under KVKK, or should exports go out as a time-limited server-side file only?
3. Is there a separate view for `GET /api/v1/kvkk/access-log` (also `AuditLogRead`), and should it be merged into this screen to avoid two audit surfaces?
4. Retention period for audit events (architecture decision D8 is still open). The UI should say how far back the log goes.

## Implementation notes

- R-3 (#1287): V93 adds `audit_events(site_id, occurred_at DESC)` with a plain `CREATE INDEX`, which blocks writes to `audit_events` while it builds. That is acceptable at current volumes. The migration runner applies each migration inside a transaction, so `CREATE INDEX CONCURRENTLY` cannot be used there; if the audit table grows large in production, build the index out of band with `CONCURRENTLY` before deploying and keep V93 as the (then no-op) record. V93 itself is not edited because that would change its checksum.
