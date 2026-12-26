# J-MGR-09: chase an overdue unit

**Execution 75/100 · Experience 61/100 · Quadrant: Rework**

24 December 2026 · build 5010196d · preset F7 · Turkish UI · 1280×800 and 375×812 · agentic product-owner retest (#1440).

## Goal

Dunning, legal case, payment plan and waiver for late flats.

## Steps taken

1. Finans Masası > Tahsilat > Hatırlatma planını çalıştır (preview, send).
2. Checked history and downloaded an İhtarname PDF.
3. Yaşlandırma: debtor list; tried a payment plan for D:2.
4. Opened a collection case for D:5.
5. Requested a late-fee waiver for D:3.

Click count: about 3 to remind all, 5 for a case, 7 for a waiver

## Result

Reminders, notice PDF, case and waiver request work and address the right people. The payment plan cannot be created.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 20 / 40 | Three of four tools; payment plan blocked |
| Numbers match | 30 / 30 | Debts ₺4.797,50 / 3.122,50 / 1.675,00 / 1.522,50 and fees match |
| Ledger invariants | 15 / 15 | pm_ledger_health GREEN |
| Console and network | 10 / 15 | One 400 on the plan |

## Experience score

| Dimension | 1-5 | Reason (screen or tree evidence) |
|---|---|---|
| Findability (UX-06) | 3 | Tools split between Finans Masası and Aidat tabs |
| Efficiency (UX-07) | 4 | Preview-and-send covers all at once |
| Form and error prevention (UX-05, UX-11) | 2 | Raw user ID field (screen 2) |
| Money readability (UX-08) | 5 | Principal, fee and age shown everywhere |
| Feedback and states (UX-09) | 3 | Waiver card has no flat (screen 3) |
| Copy and language (UX-10) | 3 | Mostly clear Turkish; 'KAPALI' misleading |
| Accessibility and layout (UX-01..04, 12) | 4 | Works at 375px |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| High | fact | Payment plan needs a hand-typed internal user ID | #1802 |
| Medium | fact | Waiver card, last reminder and status wording | #1803 |

## Verified from earlier runs

- #1654 fixed (right person addressed)
- #1655 fixed (no raw codes seen)
- #1656 fixed (preview, confirmation, amounts in the picker)

## Suggestions

- Approver picker.
- One overdue-flat page with all actions.
- Show flat and period on approval cards.

## Ambiguities

- E-mail and letter reminders are marked 'Gönderildi' although nothing external was sent in this environment; delivery status semantics are unclear.

## Not covered

- Real e-mail/SMS delivery; second-manager approvals.

## Screens

![Dunning preview](screens/J-MGR-09-1.jpg)

![Payment plan refused](screens/J-MGR-09-2.jpg)

![Waiver card without the debt](screens/J-MGR-09-3.jpg)
