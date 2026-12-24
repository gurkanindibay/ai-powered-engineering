# J-SAAS-05: spot-check tenant isolation in admin views

Build 5010196d, SaaS admin, 1280x800 and 375x812, four sites (one with money data, two seeded without accruals, one new) and one deleted. Role issue #1444.

**Goal:** be sure one site's data never appears under another.

## Steps
Edit form of F5 then of "PO Test Çınar Sitesi" (stale values); site cards and health detail; role routes `#/manager/home`, `#/accountant/home`, `#/auditor/home`; audit records with the site filter; with the admin token, call resident, person, unit, export and occupancy endpoints.

**Result:** goal completed unaided. No cross-site value appeared. All three role routes redirect to `#/admin/home`. All PII, unit and resident endpoints answered 403. Audit rows carry the right site and the filter shows only that site.

## Scores
Execution **100** (goal 40; numbers 30: each card shows only its own totals; ledger GREEN 15; no unexpected errors 15).
Experience **79**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 4 | Audit records sit under the profile menu |
| efficiency | 5 | Filter in three clicks ([1](screens/J-SAAS-05-1.jpg)) |
| form_and_error_prevention | 5 | No stale values between edit forms |
| money_readability | 4 | Little money in this flow |
| feedback_and_states | 4 | Detail sheet omits the site ([2](screens/J-SAAS-05-2.jpg)) |
| copy_and_language | 3 | English account name, relative time only, identical site names |
| accessibility_and_layout | 4 | Filters wrap one per row ([3](screens/J-SAAS-05-3.jpg)) |

## Verified fixes
#1611 site name and filter: fixed. #1599 "Site silindi" with plain Turkish changes: fixed. #1596 no `-` or `Unassigned` pre-filled: fixed. #1569 plan value: fixed. #1612 could not be rechecked (the form requires a manager, so no manager-less site exists on this build).

## Findings
- #1750 (enhancement, Medium, fact): relative time only, detail without site name, deleted sites unmarked, filter layout.

## Suggestions
- Export of audit records for a date range.

## Ambiguities
- The admin can read the platform audit trail including manager and person events. Assumed permitted.
