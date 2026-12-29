# Ambiguities, run 2026-12-29-a4fca20a

Requirements that were unclear, with the decision the tester took. These are not filed as defects.

| # | Question | Decision |
|---|---|---|
| 1.1 | Should an ownerless flat count in 'Borcu Kalmayan'? | Treated as a Low label inconsistency |
| 1.2 | Value date 30.09 allocated with fees up to booking date | Intended |
| 1.3 | Virtual-IBAN transfer from another flat's owner pays the flat's debt | Intended; receipt names the debtor as on-behalf-of |
| 1.4 | Refund and correction dates show host date 29.12.2026 | Test-clock effect |
| 1.5 | Duplicate capital project title accepted | Dues matched by project link; not filed |
| 2.1 | J-MGR-07: requester can approve the sale-month split alone ('Tek yönetici onayı') although the transfer form says second approval | Treated as single-manager fallback by design; not filed |
| 2.2 | Is approving an exit refund (money payout) without a password step-up intended, unlike reassignments and title transfers? | Not filed; noted only. |
| 2.3 | How to finish the exit refund on a one-manager seed to verify #2080 A4-5 | Promoted the D:1 owner to manager in the own throwaway DB (test data only). |
| 2.4 | Exit refund ledger row is dated with the real date 29.12.2026, not the simulated site date | Not filed; likely an artefact of the simulated clock. |
| 3.1 | Ayşe owes nothing in F5 (J-RES-01). | Payment walked as tenant Selin. |
| 3.2 | Sandbox provider tab cannot be driven. | Approved by HTTP on the checkout form. |
| 3.3 | Does an ASCII spelling of a Turkish name count as the account name (G1-3)? | Yes; reported Low. |
| 3.4 | Household invite creates an account without manager approval. | Intended. |
| 3.5 | Owner sees only 'Kiracı ödedi' for tenant payments, no receipt. | Intended privacy rule. |
| 3.6 | Fault report stamped 29.12.2026 while simulated date is 19.11.2026. | Test-clock artefact, not filed. |
| 3.7 | J-RES-10 scoring when screens are clean but the API leaks. | Goal scored 0. |
| 4.1 | Do F5 board totals include months not yet overdue? | Taken as intended |
| 4.2 | Requester's own pending waiver offers 'Reddet' rather than 'Geri cek' | Treated as the withdraw action, not filed |
| 4.3 | Correction request time shows the server's real date (29.12.2026) while the site clock is 19.11.2026 | Test-clock artefact, not filed |
| 4.4 | Accountant cannot create the heating split | Read-only view taken as intended |
| 4.5 | Year-end pack still prints [Uyari] next to warnings in the findings section | Taken as intended (#2088 F1-3 was about the audit report) |
| 4.6 | Manual setup for year close: fiscal year row set to CLOSING in DB, auditor password set in DB | Same workaround as the previous run; test-stack timers are off |
| 5.1 | Does G1-3 require near variants of the account name (denizkaya1) to be refused? | No; exact full name is refused, variants listed as a suggestion only. |
| 5.2 | Should a payment held as advance count in SaaS 'Toplam Tahsilat'? | No; assumed allocated collections only. |
| 5.3 | Frozen closing pack prints findings raised after the close while its footer says later activity is excluded | Accepted; findings are review data, not ledger activity. |
| 6.1 | Exit refund stamped with real clock 29.12.2026, not site date | Test-clock effect; not filed. Still before year end |
| 6.2 | Payment plan debt 1.791,30 vs aging 1.793,06 | Late fee as of last tick; not filed |
| 6.3 | How to score an exit refund that needed a database step | Goal 20 of 40; numbers 15 of 30 |
