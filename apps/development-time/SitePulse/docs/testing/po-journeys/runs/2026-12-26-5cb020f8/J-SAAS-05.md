# J-SAAS-05: spot-check tenant isolation in admin views

Build 5cb020f8, SaaS admin, 1280x800 and 375x812, five live sites (two with the same name) and one deleted.

**Goal:** be sure one site's data never appears under another.

## Steps
Edit forms of F1 and then "PO Test Çınar Sitesi" (#4); role routes `#/manager/home`, `#/accountant/home`, `#/auditor/home`, `#/resident/home`; audit records with the site filter ([1](screens/J-SAAS-05-1.jpg)), an event detail ([2](screens/J-SAAS-05-2.jpg)), 375 px ([3](screens/J-SAAS-05-3.jpg)); with the admin token, resident, dues, occupancy, export, dispute and statement endpoints.

**Result:** goal completed unaided. No cross-site value appeared. All role routes redirect to `#/admin/home`. All existing PII and money endpoints answered 403. The site filter showed only site #4.

## Scores
Execution **100** (goal 40; numbers 30: each card shows only its own totals; ledger 15; no unexpected errors 15).
Experience **79**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 4 | Audit records sit under the profile menu |
| efficiency | 5 | Filter in three clicks |
| form_and_error_prevention | 5 | No stale values between edit forms |
| money_readability | 4 | Little money in this flow |
| feedback_and_states | 5 | Detail names the site; picker marks deleted and numbers duplicate names |
| copy_and_language | 3 | Raw column names in event changes (T6-05) |
| accessibility_and_layout | 3 | Filters wrap one per row even at 1280 px (T6-04) |

## Previous findings
- #1750: absolute time, site name in detail, deleted sites marked: fixed. Filter layout: still broken (T6-04).
- #1611, #1569, #1596: still fixed.

## Findings
- T6-04 (ux, Low): audit filter buttons stack one per row.
- T6-05 (ux, Medium): event changes show database column names and raw values.

## Suggestions
- Export of audit records for a date range.

## Ambiguities
- The admin reads the platform audit trail including manager and person events. Assumed permitted.
