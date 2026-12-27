# J-MGR-05: clear the bank reconciliation queue

**Execution 80/100 · Experience 50/100 · Quadrant: Rework**

26 December 2026 · build 5cb020f8 · preset F9_RECON · 1280x800 and 375x812.

## Goal

Match, assign or reject unmatched transfers using payer hints.

## Steps

1. Aidat Yönetimi > Excel / Ekstre Yükle: 7-line, ₺9.050,00 Kuveyt Türk .xlsx.
2. Preview: 5 matched; tried "kiracı borcuna işle" on D:5.
3. Tam Ekran Detay: approved the 5 matches, assigned the flat-3 stranger, rejected ₺250,00 with a reason.
4. Re-uploaded the same file (all 7 recognised), then a new file with a new D:5 transfer.
5. Checked the phone layout; signed in again and re-uploaded.

Clicks about 25 including probes.

## Result

The queue is cleared, but a new, legitimate transfer for an already-paid flat is then refused (T1-11).

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | 5 approved, 1 assigned, 1 rejected |
| Numbers | 10/30 | ₺7.000,00 posted to debt as expected, but the full view promises ₺1.800 against the tenant and posts it to advance; the new ₺1.520 transfer is dropped |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | none unexpected |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | upload button on the dues screen |
| Efficiency | 4 | bulk approve |
| Form and error prevention | 2 | warning missing on the approval screens (screens/J-MGR-05-2.jpg) |
| Money readability | 3 | preview excellent; full view names the wrong debtor |
| Feedback and states | 2 | false "already uploaded" (screens/J-MGR-05-1.jpg) |
| Copy and language | 3 | "1 Blok D:3" |
| Accessibility and layout | 3 | nested link not reachable in the accessibility tree |

## Since the previous run

Fixed: #1774 (preview), #1775 (no overlap), #1776 (period panel refreshes), #1777 (rejected line stays rejected). #1778 label wrong again.

## Findings

T1-11 (Critical), T1-12 (High), T1-13 (Medium), T1-14 (Low).

## Ambiguities

- An owner's transfer on a flat whose charge is the tenant's goes to advance by default; accepted as designed if it is said on every approval screen.

## Not covered

- CSV, MT940, pasted text, bank feed and webhook paths.

![False duplicate on a new transfer](screens/J-MGR-05-1.jpg)
![Full view without the advance warning](screens/J-MGR-05-2.jpg)
