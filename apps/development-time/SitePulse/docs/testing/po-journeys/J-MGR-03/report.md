# J-MGR-03: collections, late payers and reminders

**Execution 75/100 · Experience 39/100 · Quadrant: Rework**

22 December 2026 · commit `91df37b9fa` · preset F5 (seeded clock 2026-11-19) · Turkish UI · desktop and emulated 375×812 phone. Stories 02-01, 02-02, 02-04. Agentic product-owner journey (#1440).

## Findings

| Severity | UX rule | Finding | Screens | Issue |
|---|---|---|---|---|
| High | UX-08 | Home and the dues list answer for one month only. Home shows 3 late flats and ₺4.567,50 remaining; the site is owed ₺11.117,50 by 4 flats. Flat 3 owes ₺1.675,00 from September, is counted as paid and is missing from the overdue filter. The all-periods figure is only in small text on the dues screen. | S1, S2, S4, S5 | #1499 |
| Medium | UX-09 | A second reminder to the same flat on the same day sends nothing (the message is de-duplicated and the notification count stayed at 4), but from the code the screen still reports it as sent. The repeat toast was not captured on screen. | S9 | #1500 |
| Medium | UX-09 | After sending, 'last reminder: none' stays on screen until the page is reloaded. | S8, S10 | #1501 |
| Medium | UX-08 | Filter counts are wrong: 'All' changes from 7 to the number of filtered rows (3 or 4), and 'Paid (3)' lists 4 rows. | S3, S4 | #1503 |
| Medium | UX-07 | The overdue filter offers only 'record payment'. Reminders are on the Aging tab, below three summary blocks. | S3, S6 | #1504 |
| Medium | UX-11 | Remind all confirms only a flat count: no names, amounts or channel. | S7 | #1504 |
| Medium | UX-10 | The 1-30 day bucket says an SMS reminder, but manual reminders are sent by e-mail only (from the code and the recorded rows). | S5 | #1506 |
| Medium | UX-08 | The same month shows two collection rates and totals on one screen: 53,5% of ₺9.817,50 (with late fees) and 54% of ₺9.750,00. | S2 | #1505 |
| Low | UX-07 | On a 375px phone the overdue filter is about three screens down. | S11, S12 | #1506 |
| Low | UX-10 | The last reminder date is printed as 2026-12-22. | S10 | #1506 |

## What worked (fact)

- Overdue filter is two clicks from home and lists each late flat with days late and old debt.
- November figures match preset F5: ₺4.567,50 overdue, ₺1.250,00 advance.
- Aging buckets add up: principal ₺10.500,00 plus late fees ₺617,50 equals ₺11.117,50, matching the ledger rows.
- Remind all reached all 4 debtors; each message states that flat's full overdue amount.
- The single-flat confirmation names the resident and the amount.

## Execution score: 75

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 30 / 40 | Reviewed, filtered and reminded; the reminder had to be found on another tab and one debtor is missing from the filter. |
| Numbers match | 20 / 30 | November matches the preset; home understates the site's debt. |
| Ledger invariants | 15 / 15 | pm_ledger_health: GREEN, 5 passed, 0 failed, 7 need a GUI journey. |
| Console and network | 10 / 15 | No 5xx seen. Repeated 404 on the bank-account read; 401 on session refresh before sign-in. |

## Experience score: 39

| Dimension | 1-5 | Reason |
|---|---|---|
| Findability (UX-06) | 2 | Reminder action is away from the late list. |
| Efficiency (UX-07) | 3 | Few clicks, long scrolling, especially on a phone. |
| Form and error prevention (UX-05, UX-11) | 3 | Confirmations exist; the bulk one says too little. |
| Money readability (UX-08) | 2 | Month and all-time figures disagree; two rates. |
| Feedback and states (UX-09) | 2 | Stale last-reminder date; repeat reported as sent. |
| Copy and language (UX-10) | 3 | SMS claim and raw date. |
| Accessibility and layout (UX-01 to UX-04) | 3 | Phone layout fits; touch targets and semantics not audited. |

Judgment. Mean of the seven ratings is 2.57 of 5, mapped to 0–100 as (mean − 1) / 4.

## Limits of this run

- One walk by one judge, scored once. Not scenario evidence; no scenario is marked verified.
- Messages used the log-only sender, so e-mail delivery was not tested.
- The backend was restarted mid-walk to switch the sender; the clock was set back to 2026-11-19.
- Reminder timestamps use the real clock, not the seeded one.
- Preset F5's expected totals cover November only, so they cannot check the all-periods figures; those were checked against ledger rows.
- Phone check covered home, dues and the overdue filter, not the reminder flow.

## Screens

### S1

Home: November only, 3 late, 4.567,50 remaining

<img src="screens/S1.jpg" width="800" alt="Home: November only, 3 late, 4.567,50 remaining">

### S2

Dues: two collection rates and the all-periods total 11.117,50

<img src="screens/S2.png" width="800" alt="Dues: two collection rates and the all-periods total 11.117,50">

### S3

Overdue filter: 3 flats, All chip shows 3, no reminder action

<img src="screens/S3.png" width="800" alt="Overdue filter: 3 flats, All chip shows 3, no reminder action">

### S4

Paid filter: 4 rows under Paid (3); flat 3 has old debt

<img src="screens/S4.png" width="800" alt="Paid filter: 4 rows under Paid (3); flat 3 has old debt">

### S5

Aging tab: 4 debtors, bucket text promises SMS

<img src="screens/S5.jpg" width="800" alt="Aging tab: 4 debtors, bucket text promises SMS">

### S6

Aging tab: per-flat reminders and Remind all

<img src="screens/S6.jpg" width="800" alt="Aging tab: per-flat reminders and Remind all">

### S7

Bulk confirmation: only the number of flats

<img src="screens/S7.jpg" width="800" alt="Bulk confirmation: only the number of flats">

### S8

Sent message; last reminder still says none

<img src="screens/S8.jpg" width="800" alt="Sent message; last reminder still says none">

### S9

Single confirmation: name and amount, no channel

<img src="screens/S9.jpg" width="800" alt="Single confirmation: name and amount, no channel">

### S10

After reload the last reminder date appears, as 2026-12-22

<img src="screens/S10.jpg" width="800" alt="After reload the last reminder date appears, as 2026-12-22">

### S11

Phone home

<img src="screens/S11.jpg" width="300" alt="Phone home">

### S12

Phone: overdue filter after about three screens of summaries

<img src="screens/S12.jpg" width="300" alt="Phone: overdue filter after about three screens of summaries">
