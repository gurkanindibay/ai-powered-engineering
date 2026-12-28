# J-MGR-05: clear the bank reconciliation queue

**Execution 80/100 · Experience 64/100 · Quadrant: Rework**

28 December 2026 · build 16f3ac15 · preset F9_RECON · 1280x800 and 375x812.

## Goal

Match, assign or reject unmatched transfers using payer hints.

## Steps

1. Aidat Yönetimi > Excel / Ekstre Yükle: 7-line, ₺9.050,00 Kuveyt Türk .xlsx. A first file with the header on another row was refused; its red banner stayed over the next, successful preview.
2. Preview: 4 matched, 3 unmatched. Tried "kiracı borcuna işle" on D:5 and switched back.
3. Tam Ekran Detay: approved the 4 matches, assigned "3 NOLU DAİRE" to D:3 and the D:4 line to D:4, rejected ₺250,00 with a reason.
4. New file with a new D:5 transfer of ₺1.520,00: matched and booked. Same file again: "Mükerrer / Zaten Yüklendi".
5. With Eylül selected, pasted a D:3 virtual-IBAN line (sender name of another flat's owner) and a second D:1 transfer.
6. Checked the phone layout.

## Result

The queue is cleared. Two approvals did something other than the screen said: the D:2 line (from the tenant who had moved out) and the D:4 line (from another flat's owner) went fully to the sender's advance although both screens described a part payment of the flat's debt.

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | 4 approved, 2 assigned, 1 rejected |
| Numbers | 10/30 | TAH-2026-000002 and 000006: ₺0,00 to debt, ₺1.500,00 to advance; D:2 and D:4 still owe |
| Ledger | 15/15 | pm_ledger_health GREEN |
| Console/network | 15/15 | none unexpected |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | upload button on the dues screen |
| Efficiency | 4 | bulk approve |
| Form and error prevention | 3 | no warning when the sender is not the flat's debtor (screens/J-MGR-05-2.jpg) |
| Money readability | 3 | owner warning is now on every view (screens/J-MGR-05-1.jpg); confirmation list scrolls in a small box |
| Feedback and states | 3 | stale rejection banner; "no open debt in the selected period" beside "Mevcut Borç: ₺20,03" |
| Copy and language | 4 | plain Turkish |
| Accessibility and layout | 4 | redirect link has its own button; phone layout readable |

## Since the previous run

Fixed: #1969 (a new transfer for a paid flat is booked, the same file is refused), #1972 (owner warning in full view and confirmation), #1973 (virtual IBAN wins over the name, redirect link works, "A Blok D:3" with owner and resident). New: non-debtor sender case below.

## Findings

- High (fact): a transfer from someone who is not the flat's debtor is previewed and confirmed as paying the debt, then posted fully to advance.
- Low (judgment): the approval confirmation shows about three rows of the list; the owner warning and the fourth flat need scrolling with no cue.
- Low (fact): the "Format Reddedildi" banner stays over a later successful import.
- Low (fact): with another month selected, a row says there is no open debt in the selected period and also shows the open debt.

## Ambiguities

- "AHMET YILMAZ D:4" stays unmatched because the name points to D:2 and the number to D:4. Treated as correct caution.

## Not covered

CSV, MT940, bank feed and webhook paths.

![Owner warning in the full view](screens/J-MGR-05-1.jpg)
![Confirmation without any advance warning for D:2](screens/J-MGR-05-2.jpg)
![New transfer for a paid flat](screens/J-MGR-05-3.jpg)
