# J-SAAS-05: spot-check tenant isolation in admin views

Build `abfdfb10`, SaaS admin, 1280x800 and 375x812, four live sites and one deleted.

**Goal:** be sure one site's data never appears under another.

## Steps
Edit forms of F1, "PO Test Çınar Sitesi", F2; role routes `#/manager/home`, `#/accountant/home`, `#/auditor/home`, `#/resident/home`; address change, then audit records, event detail ([1](screens/J-SAAS-05-1.jpg)), site filter, 375 px ([2](screens/J-SAAS-05-2.jpg)); with the admin token and F5's site id: units, persons, export, dues periods, receipt, bank queue, debt aging, overview.

**Result:** goal completed unaided. Each edit form shows only its site's values. All role routes return to `#/admin/home`. Every existing money and personal-data endpoint tried answered 403. The site filter showed only the chosen site.

## Scores
Execution **100** (goal 40; numbers 30: each card shows only its own totals; ledger 15; no unexpected errors 15).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 4 | Audit records sit under the profile menu |
| efficiency | 5 | Filter in three clicks |
| form_and_error_prevention | 5 | No stale values between edit forms |
| money_readability | 4 | Little money in this flow |
| feedback_and_states | 4 | A manager e-mail change leaves no visible old and new value |
| copy_and_language | 5 | Field names and values in Turkish |
| accessibility_and_layout | 4 | Filters wrap on both widths |

## Previous findings
- D1-3 (#2175, address change hidden in audit): **fixed**. "Adres: Önce ..., Sonra ..." ([1](screens/J-SAAS-05-1.jpg)).

## Findings
- New (Low, fact): after changing a manager e-mail, the "Site güncellendi" and "Kullanıcı güncellendi" entries show no e-mail; the user entry lists only four unchanged values.

## Suggestions
- Export of audit records for a date range.

## Ambiguities
- The admin reads the platform audit trail including person events. Assumed permitted.
- A save of the edit form stores "Kadıköy, İstanbul" as "Kadıköy"; city is kept in its own field, treated as intended.
