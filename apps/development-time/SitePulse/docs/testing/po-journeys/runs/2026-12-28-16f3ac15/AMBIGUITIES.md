# Ambiguities, run 2026-12-28-16f3ac15

Unclear requirements the testers met, with the choice each made. Each needs a product decision.

- **Import creates a new flat (B Blok D:9) on floor 5 of a 2-floor block** Decision: Accepted: the check lists the row first
- **Application history dates show the host date 28.12.2026 while the preset date is 19.11.2026** Decision: Treated as a test-clock artefact
- **A payment with value date 30.09 is allocated to October and November debts with fees to the booking date** Decision: Treated as intended booking-date rules
- **'AHMET YILMAZ D:4' stays unmatched: name points to D:2, number to D:4** Decision: Treated as correct caution
- **New capital project dates default from the device date (28.01.2027), not the site date** Decision: Test-clock effect, not filed
- **Statement says debt stays with seller but new-owner-moves-in files a day split of November dues** Decision: Checkbox text announces it; not filed
- **Should Tahsil Et on a project row pay that project/owner only or the flat's oldest debt?** Decision: It must never pay another person's debt; filed as defect
- **Seeded statement receipts read 'Avans' / 'Ödenen ay Avans' although they paid monthly dues** Decision: Suspected harness defect, not filed as product finding: scripts/pm_scenarios/seeder.py writes allocation_breakdown amounts as JSON numbers (app writes strings), so backend likely drops them; receipts created in the app show months
- **No mail locally, so the invited auditor could not set a password** Decision: Test setup only: copied the manager's test password hash to the invited auditor row in my own journey database
- **J-RES-01 persona Ayşe owes nothing in F5** Decision: Payment walked as tenant Selin.
- **Household invite creates an account without manager approval** Decision: Intended.
- **Owner sees only 'Kiracı ödedi' for the tenant's own payment** Decision: Intended privacy rule.
- **Month with status 'kapatılabilir' (Aralık) has no 'Ayı kapat' button until its deadline passes (auto-close date shown)** Decision: Not filed; coordinator may want to check.
- **Manual cash collection opened on the current month applies the money to that month while an older month is overdue (preview 'Aralık 2026 ... Pay yok')** Decision: Not filed (manager journey, period preselection may be intended); coordinator may want to check against TBK ordering.
- **Capital projects API gives residents contractor details and site collected total** Decision: Site-level information.
- **Does 'clearing a blocked auto-close' need an accountant control?** Decision: No: being told why and closing manually
- **Correction request time shows real server date, not the simulated clock** Decision: Treated as test-clock artefact, not filed
- **Legacy transfer-ownership API fields (new_owner_name/email without new_owner card) return 200 but raise no capital-installment transfer request and no sale split; only the new_owner PersonRef form does** Decision: API-only path with no screen observed to use it; not filed, coordinator may want to check
- **T5-20 verified with an advance that arose from a manual cash payment under a non-matching payer name while debts stayed open, not from an overpayment** Decision: Same year-end code path (advance held at 31.12); counted as FIXED
- **Clipboard copy fails in headless browser** Decision: Environment, not filed (the error toast does stick across screens).
- **Optional "Açılış bakiyeleri" step not counted in setup 0/4** Decision: Accepted
- **Overdue total is principal only** Decision: Per footnote
- **Delete dialog says irreversible while delete is soft** Decision: Accepted
- **Admin audit includes person events; future months invoiceable; auditor may resolve own finding; badge hidden while list expanded** Decision: Treated as intended
- **Raw bank text with sender IBAN visible to auditor** Decision: Intended
- **Ledger "Yetkilerim" says no changes while listing approvals** Decision: Consistent
- **Closing opening balances after months are closed returns a generic conflict message** Decision: Not filed; unusual order
- **F2 2026 fiscal year row set to CLOSING by one SQL insert (no scheduler in test stack), as in the previous run** Decision: Accepted setup step
- **Auditor card November open 35,07 vs frozen pack 33,35** Decision: Late fees after close; expected
- **Capital installment accrued after its due date carries late fees from the due date** Decision: Not filed; caused by the API accrual step
