# Ambiguities, run 2026-12-31-0f52fa11

Requirements that were unclear, with the decision the tester took. These are not filed as defects.

| # | Question | Decision |
|---|---|---|
| 1.1 | Does the top-up preview total mean the month or this run? | This run (J-MGR-01) |
| 1.2 | History dated by host clock, not preset date | Test-clock effect |
| 1.3 | Unit types 'Flat'/'Large flat' shown in Turkish UI | Preset seed data, not a product defect |
| 1.4 | Value date 30.09 allocated to later debts with fees to booking date | Intended |
| 1.5 | Virtual-IBAN transfer pays flat debt; name-only non-debtor goes to advance | Intended |
| 1.6 | Should a split share keep the original due date? | No for a tenant not present then |
| 1.7 | Host-clock dates on requests | Test-clock effect |
| 2.1 | Requester approved the sale-month split alone | Single-manager fallback by design; not filed |
| 2.2 | Project start date defaults to first due date | Intended; not filed |
| 2.3 | Pending payment plan keeps the pre-waiver total | Not filed; approval needs a second person and could not be tried |
| 2.4 | Announcement dates use server date, not the simulated site date | Test-clock limitation |
| 2.5 | Preview ignores other pending reassignments to the same debtor | Stated as informative; not filed |
| 2.6 | 'Geri' on a workspace opened from a person card returns to the flat list | Not filed |
| 3.1 | Sandbox provider page logs a CSP inline-style console error | Non-production test page; not counted against execution |
| 3.2 | Sandbox provider popup cannot be driven by the tester browser | Approved by HTTP POST to the sandbox completion endpoint |
| 3.3 | Accrual of the next month is needed to see the advance offset | Run through the manager API with the simulated clock as setup |
| 3.4 | 'Kat maliki ile müşterek sorumluluk' on tenant dues | Taken as intended |
| 3.5 | Owner sees 'Kiracı ödedi' without the tenant's receipt | Intended privacy rule |
| 3.6 | Household invite creates an account without manager approval | Taken as intended |
| 3.7 | Seeded receipt PDFs carry 'Site Yönetimi' as issuer | Seed artefact |
| 3.8 | English capital project title/description | Seed data, not a product finding |
| 3.9 | Google account linking is not offered in the app | Accepted; the message says so |
| 3.10 | Fault report timestamp uses the real clock, not the simulated date | Test-clock artefact |
| 3.11 | F5 seed manifest expects A-2 1.522,50 but the screens show 3.122,50 before payment | Screens reconcile (1.600,00 + 1.522,50); test-tool manifest inaccuracy, not a product finding |
| 4.1 | Is 'clearing a blocked auto-close' an accountant action? | No control exists; taken as being told why and closing manually. |
| 4.2 | Who decides a reopen request with no auditor? | The single site manager; the screen says so. |
| 4.3 | Account 120 is negative because early receipts are booked to receivables | Pack explains it; booking rule left to the owner, not scored. |
| 4.4 | Should the accountant run the heating split? | Read-only view taken as intended. |
| 4.5 | Should contacts include phone or e-mail without a grant? | Privacy by default taken as intended. |
| 4.6 | December dues accrued by the 15.01 tick show as not yet due | Test-clock artefact. |
| 4.7 | Year start is not run by the E2E tick | Test-stack limitation; 2026 set to CLOSING in the database, not scored. |
| 4.8 | Accountant board says 'Denetçi bekliyor' after the year is locked | Monthly reviews are still pending; taken as intended. |
| 4.9 | Reload returns to the sign-in page | Stated on screen as a security rule; not counted. |
| 5.1 | SaaS dashboard overdue amount is computed with the database now(), not the simulated clock | Test-clock limit only (production has one clock); not reported as a defect. Coordinator may treat as testability gap: backend/src/db/site_repository.rs SAAS_DUES_TOTALS_SQL. |
| 5.2 | Should a tenant-scoped audit row written by the platform admin be listed to the platform admin? | Yes: the admin performs the change and G1-6 asked for it in the audit entries. |
| 5.3 | Two fully paid flats showed a 10,00 residual debt in the first J-AUD-02 set-up | Artifact of moving the test clock back one day after accruals; a rebuild without the rewind showed 0,00. Not reported. |
| 6.1 | Refund and decision stamps use the real clock (01.01.2027), so the year file still shows the refunded 500,00 advance | Test-clock effect, not filed |
| 6.2 | December close 'Kalan borc' includes the later cancelled 750,50 | Month-end position, expected per #2172/#2216 |
| 6.3 | Year-end auditor review check passed while December was not yet marked reviewed | Assumed a review period longer than a month; not filed |
