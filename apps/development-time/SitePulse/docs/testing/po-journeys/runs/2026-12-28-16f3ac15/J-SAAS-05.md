# J-SAAS-05: spot-check tenant isolation in admin views

Build `16f3ac15`, SaaS admin, 1280x800 and 375x812, four live sites and one deleted.

**Goal:** be sure one site's data never appears under another.

## Steps
Edit forms of F1, then "PO Test Çınar Sitesi"; role routes `#/manager/home`, `#/accountant/home`, `#/auditor/home`, `#/resident/home`; audit records with the site filter, event details ([1](screens/J-SAAS-05-1.jpg)), 375 px ([2](screens/J-SAAS-05-2.jpg)); with the admin token, resident, dues, receipt, statement, export and bank queue endpoints of another site.

**Result:** goal completed unaided. No cross-site value appeared. All role routes redirect to `#/admin/home`. Every existing money and personal-data endpoint answered 403. The site filter showed only the chosen site.

## Scores
Execution **100** (goal 40; numbers 30: each card shows only its own totals; ledger 15; no unexpected errors 15).
Experience **89**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 4 | Audit records sit under the profile menu |
| efficiency | 5 | Filter in three clicks |
| form_and_error_prevention | 5 | No stale values between edit forms |
| money_readability | 4 | Little money in this flow |
| feedback_and_states | 5 | Detail names the site; picker marks the deleted site |
| copy_and_language | 5 | Field names and values in Turkish ([1](screens/J-SAAS-05-1.jpg)) |
| accessibility_and_layout | 4 | Filters wrap together on both widths ([2](screens/J-SAAS-05-2.jpg)) |

## Previous findings
- T6-05 (database column names in event detail, #2001): **fixed**.
- T6-04 (one filter per row, #2005): **fixed**.

## Findings
- None new.

## Suggestions
- Export of audit records for a date range.

## Ambiguities
- The admin reads the platform audit trail including person events. Assumed permitted.
