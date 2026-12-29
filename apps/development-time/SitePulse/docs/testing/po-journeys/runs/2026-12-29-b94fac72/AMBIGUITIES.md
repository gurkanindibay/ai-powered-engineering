# Ambiguities, run 2026-12-29-b94fac72

Requirements that were unclear, with the decision the tester took. These are not filed as defects.

| # | Question | Decision |
|---|---|---|
| 1.1 | Owner and tenant on one flat refused because is_resident defaults to yes | Correct; message says what to change |
| 1.2 | Application history dates use the host clock (29.12.2026) while preset date is 19.11.2026 | Test-clock effect |
| 1.3 | A 30.09 value date is still allocated to October and November debts with fees up to the booking date | Treated as intended |
| 1.4 | Virtual-IBAN transfer from another flat owner pays the flat debt, name-only non-debtor goes to advance | Intended: the virtual IBAN identifies the flat |
| 1.5 | Correction and refund dates use the host clock (29.12.2026), preset date 19.11.2026 | Test-clock effect |
| 2.1 | Single manager may approve own correction/waiver with password ('Tek yönetici onayı') but not payment plans/refunds | Designed fallback; not filed |
| 2.2 | Correction, waiver, announcement and workspace-reminder timestamps show the server date 29.12.2026, not the site date 19.11.2026 | Simulated-clock limitation; not filed |
| 2.3 | Capital project start date defaults to the first due date, not the site date | Intended; not filed |
| 2.4 | Reminders show 'Gönderildi' with no real delivery on this stack | Test environment; not filed |
| 2.5 | Is data reload after goto to the same hash URL (and 401s after it) a defect | Test-driver artifact, not a user path; not filed. Real logout produced no 401 |
| 3.1 | Ayşe owes nothing in F5 (J-RES-01) | Payment walked as tenant Selin. |
| 3.2 | Household invite creates an account without manager approval | Intended. |
| 3.3 | Owner sees only 'Kiracı ödedi' for tenant payments, no receipt | Intended privacy rule. |
| 3.4 | Capital projects API gives residents contractor tax no, IBAN and site collected total | Site-level information, not filed. |
| 3.5 | Fault report stamped 29.12.2026 while simulated date is 19.11.2026 | Test-clock artefact, not filed. |
| 3.6 | Sandbox payment page logs a CSP inline-style console error | Non-production test provider page; not filed, not counted against execution. |
| 3.7 | Unit-shares now 403 even for an owner's own unit | Acceptable: the issue allowed 403 and owner screens do not need it. |
| 4.1 | J-ACC-01: total open debt includes months not yet overdue | intended |
| 4.2 | J-ACC-02: clearing a blocked auto-close has no accountant control | being told and closing manually is enough |
| 4.3 | J-ACC-03: account 120 negative because receipts for not yet accrued months are booked to receivables | accepted as explained in the pack; needs owner decision |
| 4.4 | J-ACC-04: reopened month shows Otomatik kapanis tamamlanmadi - Eylul 2026 | normal retry notice, not filed |
| 4.5 | J-ACC-06: requester pending waiver offers Reddet, not Geri cek | taken as withdraw action |
| 4.6 | J-ACC-10: does the contacts need include phone/e-mail without grant | privacy by default intended |
| 4.7 | J-ACC-09: should the accountant run the heating split | read-only view intended |
| 4.8 | J-ACC-05: scripted setup (year row CLOSING, tick, auditor password) - deduct as recovery? | not deducted (execution 100); previous run's convention would give 80 |
| 4.9 | J-ACC-05: December dues accrued late by the tick show nominal due 15.12 and 16 days overdue with no late fee | test clock artefact, not filed |
| 5.1 | Manual cash payment sent by API without payer_role was booked as tenant advance although the flat owed 625,00 | Setup-only API behaviour, not filed; not tested on screen |
| 5.2 | Manager Aidat page all-months total ₺29.122,50 omits off-period ₺123,75 that home names | Per-month figure, not filed |
| 6.1 | Refund stamped 29.12.2026 while the site date was 10.11.2026 | Test-clock effect, not filed |
| 6.2 | Is the year-end pack an acceptable answer to 'Tüm daireleri indir'? | Yes, it now has an Avans column |
| 6.3 | 4-character bank reference AB-7 replaced by AUTO | Parser rule requires 5 characters; not filed |
| 6.4 | 'tahakkuku tamam' line persists across visits | Status line, not a stale banner |

The question on contractor tax number, IBAN and collected total visible to residents was filed as #2152 after review.
