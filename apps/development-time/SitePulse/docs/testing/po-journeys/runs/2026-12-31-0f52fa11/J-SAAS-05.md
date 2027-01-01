# J-SAAS-05: spot-check tenant isolation in admin views

Build `0f52fa11`, SaaS admin, 1280x800 and 375x812, four live sites and two deleted.

**Goal:** be sure one site's data never appears under another.

## Steps
Edit forms of F1, "PO Test Çınar Sitesi", F2; role routes `#/manager/home`, `#/accountant/home`, `#/auditor/home`, `#/resident/home`; F1 address and manager e-mail change, then audit records, event detail, site filter, 375 px; with the admin token and F5's site id: units, persons, export, overview, dues periods, summary, collection, closing pack, receipt and PDF, bank queue, debt aging, resident statement, debtor export. Then the F1 manager's audit records ([1](screens/J-SAAS-05-1.jpg)).

**Result:** goal completed unaided. Each edit form shows only its site's values. All role routes return to `#/admin/home`. All 17 site money and personal-data reads answered 403. The audit site filter shows only the chosen site.

## Scores
Execution **100** (goal 40; numbers 30: each card shows only its own totals; ledger 15; no unexpected errors 15: the 403s were deliberate).
Experience **79**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 4 | Audit records sit under the profile menu |
| efficiency | 5 | Filter in three taps |
| form_and_error_prevention | 5 | No stale values between edit forms |
| money_readability | 4 | Little money in this flow |
| feedback_and_states | 3 | The admin's audit list has no entry with the old or new manager e-mail ("Kullanıcı güncellendi" lists unchanged values only); the masked entry is visible only to the site manager ([1](screens/J-SAAS-05-1.jpg)) |
| copy_and_language | 4 | Admin screens are plain Turkish; the e-mail change event reads "Bilinmeyen işlem" / "Bilinmeyen kullanıcı" where it does appear |
| accessibility_and_layout | 4 | Filters wrap onto several rows; at 375 px the first record starts near mid-screen |

## What would make each score a 5
- findability (4): Add a "Denetim kayıtları" action on the site card or site detail page, pre-filtered to that site.
- money_readability (4): Show the site's totals on the edit screen header so the admin can tell the site apart by its figures.
- feedback_and_states (3): Show the e-mail change to the platform admin who made it, with old and new addresses that can be told apart (keep the first letters and the last before @).
- copy_and_language (4): Label it "Yönetici e-postası değiştirildi" and show the actor's name.
- accessibility_and_layout (4): At 375 px collapse the six filters into one "Filtreler" button.

## Previous findings
- #2221 G1-6 (manager e-mail change not shown in audit): **not fixed** for the journey's user. A `SITE_MANAGER_EMAIL_CHANGED` record is now written, but the SaaS admin's audit list (also with the site filter) does not include it, and in the site manager's list it reads "Bilinmeyen işlem" by "Bilinmeyen kullanıcı" with "Önce p***@sitepulse.test, Sonra p***@sitepulse.test".
- D1-3 (#2175, address change hidden): still fixed, "Adres: Önce Kadıköy, İstanbul, Sonra Moda Cad. 7".

## Findings
- Regression of #2221 (Medium, fact): the manager e-mail change record is invisible to the platform admin, has no action label or actor name, and its masked before and after values are identical.

## Ambiguities
- The admin reads the platform audit trail including person events. Assumed permitted.
- Whether a tenant-scoped audit row should be listed to the platform admin: taken as yes, because the admin performs the change and the finding asked for it to be visible there.
