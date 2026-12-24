# J-MGR-03: collections, late payers and reminders

**Execution 100/100 · Experience 71/100 · Quadrant: Ship-ready**

24 December 2026 · build 5010196d · preset F5 · Turkish UI · 1280×800 and 375×812 · agentic product-owner retest (#1440).

## Goal

Review this month's collections, filter who is late, and send payment reminders.

## Steps taken

1. Signed in; read the November card and the all-periods total on home.
2. Aidat Yönetimi: read the period and performance blocks.
3. Geciken filter: 4 flats.
4. Hatırlat on A Blok D:2 (tenant), then repeated it.
5. Yaşlandırma tab: aging buckets, per-flat list, Toplu Hatırlat with preview, Tümüne Gönder.
6. Checked 'Son hatırlatma' in the work area.
7. Repeated the dues screen on a 375px phone.

Click count: 10 (desktop and phone together)

## Result

Completed unaided. All earlier findings are fixed: totals include older debt, the late list is complete and actionable, reminders are honest and visible.

## Execution score

| Signal | Points | Evidence |
|---|---|---|
| Goal completed | 40 / 40 | Reviewed, filtered, single and bulk reminders sent |
| Numbers match | 30 / 30 | ₺4.567,50 overdue, ₺1.250,00 advance, ₺5.250/₺9.750; per-flat totals sum to ₺11.117,50 |
| Ledger invariants | 15 / 15 | pm_ledger_health GREEN |
| Console and network | 15 / 15 | No 4xx/5xx or console errors during the journey |

## Experience score

| Dimension | 1-5 | Reason (screen or tree evidence) |
|---|---|---|
| Findability (UX-06) | 4 | Filter and Hatırlat are on the dues screen; bulk action is on another tab (j03-aging2) |
| Efficiency (UX-07) | 3 | Three summary blocks before the content (j03-aging) |
| Form and error prevention (UX-05, UX-11) | 4 | Single and bulk previews with names, amounts, channel |
| Money readability (UX-08) | 3 | TUTAR shows the month only; A Blok D:3 reads ₺0,00 (j03-late) |
| Feedback and states (UX-09) | 5 | Sent, already-sent and mixed bulk results are all explicit |
| Copy and language (UX-10) | 4 | Dot decimals %53.5 |
| Accessibility and layout (UX-01..04, 12) | 4 | Phone layout fits; period chip clipped horizontally (j03-m2) |

## Findings

| Severity | Kind | Finding | Issue |
|---|---|---|---|
| Low | fact | Overdue list shows only the month's amount and other polish | # |

## Verified from earlier runs

- #1499 fixed (all-periods total on home and dues)
- #1500 fixed (repeat reminder says not sent)
- #1501 fixed (last reminder updates)
- #1503 fixed (chip counts match rows)
- #1504 fixed (bulk preview lists flats, amounts, channel)
- #1505 fixed (two rates are now labelled)
- #1642 fixed (tenant reminder works)
- #1643 fixed (older-debt-only flat has actions)

## Suggestions

- Show total owed per late flat.
- Mark 'reminded today' on the row.
- Collapse the summary blocks on secondary tabs.

## Ambiguities

- Should 'Son hatırlatma' follow the simulated clock? It shows the real date (test-environment clock), treated as an artefact.

## Not covered

- Actual e-mail delivery (log-only sender).

## Screens

![Geciken list with actions](screens/J-MGR-03-1.jpg)

![Bulk reminder preview](screens/J-MGR-03-2.jpg)

![Phone](screens/J-MGR-03-3.jpg)
