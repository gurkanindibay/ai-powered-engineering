# Ambiguities, run 2026-12-30-abfdfb10

Requirements that were unclear, with the decision the tester took. These are not filed as defects.

| # | Question | Decision |
|---|---|---|
| 1.1 | Does 'Tahmini toplam' on a top-up accrual mean the month total or the amount added? | Treated as the amount this run adds |
| 1.2 | Refund and correction records carry host-clock dates (30.12.2026), preset date is 19.11.2026 | Test-clock effect, not a defect |
| 1.3 | Virtual-IBAN transfer from another flat's owner pays that flat's debt while a name-only non-debtor goes to advance | Treated as intended |
| 2.1 | Requester approved the sale-month split alone ('Tek yönetici onayı') | Single-manager fallback by design; not filed |
| 2.2 | Pending D:2 payment plan still ₺3.122,50 after a ₺100,00 late-fee waiver reduced the debt to ₺3.022,50 | Approval needs a second manager; effect could not be tried, not filed |
| 2.3 | Reminder from the flat workspace is dated with the server date (30.12.2026), dunning run with the site date | Simulated-clock limitation, not filed |
| 2.4 | D:6 transfer offers 'Avansı kiracı hesabına aktar' although the flat has no tenant | Not filed, option not submitted |
| 3.1 | #2173 extra check is not a catalogue step; does it lower J-RES-04 scores? | No: J-RES-04 is scored on its goal; the failure is filed as a High regression |
| 3.2 | #2177 F1-1 allows either a true reason or no invite for an empty flat | True reason shown, so FIXED although the invite is still offered |
| 3.3 | The F5 seed manifest's expected balances (A-2 1.522,50, total 4.567,50) differ from dues_liabilities and the screens (A-2 3.122,50) | Screens reconcile with the database and the previous run; treated as a test-tool manifest inaccuracy, not a product finding |
| 3.4 | F8 card flows: the sandbox page cannot be driven by the tester browser | Approved by HTTP POST to the sandbox completion endpoint |
| 4.1 | Is declining the multi-debt correction request acceptable for #2185 item 2? | Yes, the issue allows an explicit decline; reported as not changed, not as a defect |
| 4.2 | Year row and auditor setup cannot be done through the UI on the test stack | Inserted CLOSING year row, added auditor by API, reset test passwords in the test database; not deducted from execution |
| 5.1 | Deletion says it cannot be undone while the record is soft deleted | intended |
| 5.2 | Admin reads platform audit including person events | permitted |
| 5.3 | Edit form stores "Kadıköy, İstanbul" as "Kadıköy" | intended, city is a separate field |
| 5.4 | Invoice issue date is the real date under the test clock | test-clock limit |
| 5.5 | Auditor who raised a finding may resolve it | accepted |
| 5.6 | Raw bank line shown to the auditor | intended |
| 5.7 | Closing pack v1 prints findings raised after close although footer says later activity is excluded | reported as ambiguity only |
| 5.8 | Closed-month card "Tahakkuk" includes late fees (₺9.810,00 vs accrual ₺9.750,00) | intended |
| 5.9 | Signature time 05.01.2027 03:00 under the simulated clock | test-clock limit |
| 5.10 | J-AUD-02/05 setup: months closed and decision 1 recorded by API, fiscal_years row set to CLOSING because the start job does not run in e2e mode; year close, signature and year-end resolution done on screen | accepted as setup |
| 6.1 | Decisions and refunds are stamped with the real clock, not the site date | Test-clock effect |
| 6.2 | Should a month closed after a later-dated cancellation still list the charge | Yes, following the #2172 expectation; reported as partly fixed |
| 6.3 | Join invite still offered to an empty flat's owner | Acceptable because submit now gives the real reason |
