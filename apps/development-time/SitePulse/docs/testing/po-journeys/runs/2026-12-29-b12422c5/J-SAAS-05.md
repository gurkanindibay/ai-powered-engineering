# J-SAAS-05: spot-check tenant isolation in admin views

Build `b12422c5`, SaaS admin, 1280x800 and 375x812, five live sites and one deleted.

**Goal:** be sure one site's data never appears under another.

## Steps
Edit forms of F1, "PO Test Çınar Sitesi", F2; role routes `#/manager/home`, `#/accountant/home`, `#/auditor/home`, `#/resident/home`; audit records with the site filter and event detail ([1](screens/J-SAAS-05-1.jpg)), 375 px ([2](screens/J-SAAS-05-2.jpg)); with the admin token, resident list, units, export, dues periods, receipt and its PDF, bank queue, debt aging, resident statements and overview of F5.

**Result:** goal completed unaided. Each edit form shows only its site's values. All role routes redirect to `#/admin/home`. Every existing money and personal-data endpoint tried answered 403. The site filter showed only the chosen site.

## Scores
Execution **100** (goal 40; numbers 30: each card shows only its own totals; ledger 15; no unexpected errors 15).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 4 | Audit records sit under the profile menu |
| efficiency | 5 | Filter in three clicks |
| form_and_error_prevention | 5 | No stale values between edit forms |
| money_readability | 4 | Little money in this flow |
| feedback_and_states | 4 | "Site güncellendi" after an address change lists only "Durum: Aktif, Aktif" |
| copy_and_language | 5 | Field names and values in Turkish |
| accessibility_and_layout | 4 | Filters wrap on both widths ([2](screens/J-SAAS-05-2.jpg)) |

## Previous findings
- None open for this journey.

## Findings
- New (Low, fact): the audit detail of a site address change shows only "Durum" with the same value before and after; the address change is missing.

## Suggestions
- Export of audit records for a date range.

## Ambiguities
- The admin reads the platform audit trail including person events. Assumed permitted.
- The edit form shows the seeded address "Kadıköy, İstanbul" as "Kadıköy", and any save stores it without the city. City is kept in its own field; treated as intended.
