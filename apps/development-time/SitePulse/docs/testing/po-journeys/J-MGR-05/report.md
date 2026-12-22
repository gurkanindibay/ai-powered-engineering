# J-MGR-05: clear the bank reconciliation queue

**Execution 70/100 · Experience 25/100 · Quadrant: Rework**

23 December 2026 · commit `7881da5fd1` · preset F9_RECON (seeded clock 2026-11-19) · Turkish UI · desktop 1280×800 and a short emulated 375×812 phone pass. Stories 09-10, 11-09, 11-17. Agentic product-owner journey (#1440).

## The task

The preset seeds no bank transfers, so a seven-line Kuveyt Türk statement (₺9.450,00) was built and uploaded through the app: an owner with a unit note, a tenant by name, a stranger naming flat 3, an overpayment, a part payment, a transfer carrying flat 4's virtual IBAN, and an unknown ₺250,00.

## Findings

| Severity | UX rule | Finding | Evidence | Issue |
|---|---|---|---|---|
| Blocker | UX-09 | The queue is not saved. Uploaded rows that are not yet approved live only in the browser. After a reload the unmatched ₺250,00 is gone and the unmatched tab says "Great! No unmatched bank transfers. All incoming transfers were matched." The server's queue held no rows. | S6 | #1514 |
| Blocker | UX-05 | Opening "full screen detail" from the import result discards all five matched rows (₺7.700,00): the counters go from 5 to 0 and only the unmatched rows remain. The file has to be uploaded again. | S1, S2, S3 | #1515 |
| High | UX-11 | "Approve & save matched (5)" posts five payments with one press. The dialog shows only counts and totals: no flat, name or amount. The only screen that would list them is the one that discards them. | S1, S8 | #1516 |
| High | UX-05 | A transfer cannot be rejected. The server has a reject endpoint; the app has no button and no call to it, so junk cannot be cleared from the queue. | S5, S11 | #1517 |
| High | UX-08 | The delay fee is not shown before matching. The flat picker says ₺1.500,00 debt and "100% amount match", but posting takes ₺20,00 as delay fee first and the flat stays unpaid by ₺20,00. Four flats that paid their exact dues ended this way. | S4, S9 | #1518 |
| Medium | UX-07 | Virtual IBANs are ignored on upload. The transfer carrying flat 4's virtual IBAN stayed unmatched. The server matcher reads virtual IBANs, but the app matches files itself (`reconciliation_controller.dart`) and never looks at them. | S3 | #1519 |
| Medium | UX-11 | Flat 3's transfer says it was sent by Sevgi Şahin; the receipt names the tenant, Oya Çelik, as payer. | S10 | #1520 |
| Low | UX-08 | The same screen showed ₺1.500,00 (15.4%) and ₺1.480,00 (15%) collected for November (see #1505). | observed, no capture | #1521 |
| Low | UX-07 | On a phone the unmatched transfer sits several screens below the tab that announces it. | S11 | #1521 |

## What worked (fact)

- A correct file is read and split into matched and unmatched with totals that add up.
- Uploading the same file again flags the posted transfer as already uploaded; it was not booked twice (S7).
- The manual assignment confirmation names the flat, person, debt, amount and message before posting.
- Money reconciles: ₺9.200,00 posted = ₺8.850,00 principal + ₺130,00 delay fees + ₺220,00 advance.
- An unmatched count badge and a warning strip appear while the page stays open.

## Execution score: 70

| Signal | Points | Kind | Evidence |
|---|---|---|---|
| Goal completed | 20 / 40 | fact + judgment | Six transfers posted; one needed a manual match, a second upload was needed, and the seventh could not be rejected. |
| Numbers match | 20 / 30 | fact + judgment | Totals reconcile. Four exact payers unexpectedly still owe ₺20,00; one screen disagreed with itself. |
| Ledger invariants | 15 / 15 | fact | pm_ledger_health: GREEN, 5 passed, 0 failed, 7 need other journeys. |
| Console and network | 15 / 15 | fact | No 5xx. One 401 on session refresh before sign-in. |

## Experience score: 25

One judge's 1–5 ratings, shown as (mean−1)/4.

| Aspect | Rating | Why |
|---|---|---|
| Finding the entry point | 4 | Upload button and unmatched tab are on the dues screen. |
| Seeing what will be posted | 1 | Bulk approval lists nothing. |
| Feedback and trust | 1 | Rows vanish and the app reports success. |
| Money readability | 2 | Hidden delay fee; two collected figures. |
| Error recovery | 2 | Re-upload works, but nothing says it is needed; no reject. |

## Not covered and caveats

- One walk, one judge. This is not scenario evidence (TEST_STRATEGY principle 1).
- The bank feed and webhook path was not walked, only file upload. CSV, MT940 and pasted text were not walked.
- The phone pass covered the unmatched tab only.
- The full-screen detail loss was seen once in the UI; the code path is `fetchReconciliationQueue`, which replaces the local list with the server's and keeps only unmatched rows.
- Screenshots are half scale. The file picker was held back by a script so the file could be set from the test browser.
