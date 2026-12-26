# J-MGR-11: undo a wrong payment and reassign it

**Execution 100/100 · Experience 61/100 · Quadrant: Works but painful**

24 December 2026 · build 5010196d · preset F5 · Turkish UI · 1280×800 and 375×812 · agentic product-owner retest (#1440).

## Goal

Cancel a payment recorded on the wrong flat and record it on the right one.

## Steps taken

1. Tahsilat Gir on A Blok D:4 (wrong flat), saved.
2. Canlı Kasa > the receipt > İptal / iade > reason > password.
3. Checked dues totals and the old receipt.
4. Tahsilat Gir on A Blok D:2, saved.

Click count: about 8 to cancel and re-record

## Result

Goal completed. Money and ledger are right; the cancelled receipt and reversal are misleading.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Cancelled and re-recorded |
| Numbers match | 30 / 30 | D:4 back to ₺1.522,50 overdue, D:2 paid; totals refresh |
| Ledger invariants | 15 / 15 | pm_ledger_health GREEN |
| Console and network | 15 / 15 | Only the expected step-up 403 |

## Experience score

| Dimension | 1-5 | Reason (screen or tree evidence) |
|---|---|---|
| Findability (UX-06) | 4 | Receipt found in Canlı Kasa |
| Efficiency (UX-07) | 4 | Reason plus password |
| Form and error prevention (UX-05, UX-11) | 5 | Clear warning, reason required, step-up |
| Money readability (UX-08) | 2 | Reversal shown as +₺1.522,50 (screen 1) |
| Feedback and states (UX-09) | 2 | No cancelled mark on the original (screen 2) |
| Copy and language (UX-10) | 3 | English 'Reversal of' |
| Accessibility and layout (UX-01..04, 12) | 4 | Receipt fits 375px |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| High | fact | Cancelled receipt unmarked; reversal listed as income | #1804 (regression of #1676) |

## Verified from earlier runs

- #1648 fixed (dues totals update after cancel)
- #1676 not fixed on Canlı Kasa and the receipt

## Suggestions

- Stamp 'İPTAL EDİLDİ', hide the cancel button, show reversals negative.
- Add a 'Başka daireye aktar' step that cancels and re-records together.

## Ambiguities

- Should a wrong-flat correction keep the original payment date? The new receipt takes today's server date.

## Screens

![Reversal listed as income](screens/J-MGR-11-1.jpg)

![Cancelled receipt looks valid](screens/J-MGR-11-2.jpg)
