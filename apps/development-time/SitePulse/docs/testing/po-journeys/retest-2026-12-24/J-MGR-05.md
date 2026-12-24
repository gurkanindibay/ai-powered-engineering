# J-MGR-05: clear the bank reconciliation queue

**Execution 80/100 · Experience 43/100 · Quadrant: Rework**

24 December 2026 · build 5010196d · preset F9_RECON · Turkish UI · 1280×800 and 375×812 · agentic product-owner retest (#1440).

## Goal

Match, assign or reject unmatched transfers using payer hints.

## Steps taken

1. Aidat Yönetimi > Excel / Ekstre Yükle with a 7-line, ₺9.050,00 Kuveyt Türk statement.
2. Read the preview (5 matched, 2 unmatched), opened Tam Ekran Detay.
3. Approved the five matches with the listed confirmation.
4. Assigned the flat-3 stranger by hand; rejected the unknown ₺250,00.
5. Uploaded the same file again; checked the preview on a 375px phone.

Click count: about 12 for the queue itself

## Result

Goal completed. All J-MGR-05 blockers from 22 December are fixed. One transfer was posted entirely to advance although the preview promised to settle the debt, and the preview sheet draws rows over its buttons.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Five approved, one assigned, one rejected |
| Numbers match | 10 / 30 | D:5: ₺1.520,00 debt announced as paid, ₺0,00 applied; period panel stale |
| Ledger invariants | 15 / 15 | pm_ledger_health GREEN |
| Console and network | 15 / 15 | No unexpected 4xx/5xx |

## Experience score

| Dimension | 1-5 | Reason (screen or tree evidence) |
|---|---|---|
| Findability (UX-06) | 4 | Upload button on the dues screen |
| Efficiency (UX-07) | 4 | Bulk approve, pick a flat, reject with reason |
| Form and error prevention (UX-05, UX-11) | 3 | Confirmation lists flats; rejected line returns on re-upload |
| Money readability (UX-08) | 2 | Preview differs from posting; summary panel stale (screens 2, 3) |
| Feedback and states (UX-09) | 2 | '%0 Güven / Belirlenemedi' after assigning; stale panel |
| Copy and language (UX-10) | 3 | Tenant called 'Ev Sahibi' |
| Accessibility and layout (UX-01..04, 12) | 1 | Rows painted over the approve buttons (screen 1) |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| High | fact | Preview promises to settle the debt, money goes to advance | #1774 |
| High | fact | Import result rows overlap the summary and buttons | #1775 |
| Medium | fact | Period summary stale after approval | #1776 |
| Medium | fact | Rejected line returns on re-upload | #1777 |
| Low | fact | Manual assignment labels | #1778 |

## Verified from earlier runs

- #1514 fixed (queue kept on the server)
- #1515 fixed (full screen keeps rows)
- #1516 fixed (confirmation lists flats)
- #1517 fixed (reject with reason)
- #1518 fixed (delay fee shown)
- #1519 fixed (virtual IBAN matched)
- #1520/#1651 fixed (receipt names the sender)
- #1649 fixed (Turkish status labels)
- Duplicate upload detected for posted lines

## Suggestions

- Preview with the same debtor rules as posting and offer to redirect to the tenant's debt.
- Clip the result list and keep actions fixed.
- Treat rejected references as handled.

## Ambiguities

- When an owner pays for a flat whose charge belongs to the tenant, should it settle the tenant's debt? I judged that the preview and the posting must agree either way.

## Not covered

- CSV, MT940, pasted text, bank feed and webhook paths.

## Screens

![Rows painted over the sheet's buttons](screens/J-MGR-05-1.jpg)

![Owner's ₺1.800 posted to advance](screens/J-MGR-05-2.jpg)

![Stale period panel](screens/J-MGR-05-3.jpg)
