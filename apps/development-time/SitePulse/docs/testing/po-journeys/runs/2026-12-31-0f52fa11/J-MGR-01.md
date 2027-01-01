# J-MGR-01: set up a new site on day one

**Execution 100/100 · Experience 71/100 · Quadrant: Ship-ready**

1 January 2027 · build 0f52fa11 · preset F0 · Turkish UI · 1280x800 and 375x812.

## Goal

Blocks and units in bulk, house types, import residents from Excel.

## Steps

1. Signed in to the empty site; setup checklist.
2. House types 1+1 ₺1.250,50 and 2+1 ₺1.750,75; adding 2+1 again at ₺900 refused.
3. A Blok 6 flats / 3 floors, B Blok 4 / 2; adding A Blok 1 again refused.
4. Before any owner: Aidat Yönetimi chips, then accrued Eylül 2026 (nothing billable, month stays open).
5. Downloaded both templates, checked an 8-row .xlsx (3 bad rows, 1 new flat), imported 5.
6. Gave A Blok D:1 the 1+1 type with "Daire tipi ata", accrued Eylül 2026 (2 flats). Gave D:2 the same type, opened the accrual again and confirmed. Phone home and dues.

## Result

Completed unaided. Eylül 2026 holds ₺1.750,75 (A/12) + ₺1.250,50 (A/1) + ₺1.250,50 (A/2) = ₺4.251,75 on screen and in the database (3 liabilities).

| Execution signal | Points | Evidence |
|---|---|---|
| Goal | 40/40 | blocks, types, import done |
| Numbers | 30/30 | posted amounts exact (preview total is wrong, see findings) |
| Ledger | 15/15 | 3 liabilities = ₺4.251,75 |
| Console/network | 15/15 | only the deliberate 409 probes and the known dev/users 404 |

## Experience

| Dimension | 1-5 | Evidence |
|---|---|---|
| Findability | 4 | setup checklist and "Daire tipi ata" (screens/J-MGR-01-3.jpg); the import is under Kişiler, not in the Daireler actions |
| Efficiency | 4 | bulk forms and import; flats without a tariff are fixed one by one |
| Form and error prevention | 4 | check step names bad rows; it does not say which flats have no tariff |
| Money readability | 3 | second-run preview says ₺4.251,75 when the run adds ₺1.250,50 (screens/J-MGR-01-1.jpg) |
| Feedback and states | 4 | import result and accrual result name flats (screens/J-MGR-01-2.jpg) |
| Copy and language | 4 | "Blok A içinde şu daireler zaten mevcut: [1]" |
| Accessibility and layout | 4 | phone nav labels fit; header chips are cut to "SitePu…" |

## What would make each score a 5

- Findability: an "İçe aktar" entry on the Sakinler & Malikler (Daireler) screen itself.
- Efficiency: assign a house type to several flats at once.
- Form and error prevention: "Kontrol et" marks the rows whose flat has no tariff, before the import.
- Money readability: "Tahmini toplam" shows only what this run adds, with the already billed amount on its own line.
- Feedback and states: the import result summarises "N flats have no tariff" with one action to assign it.
- Copy and language: duplicate refusal reads "A Blok D:1 zaten var" without brackets.
- Accessibility and layout: the phone header shows the role and site name without truncation.

## Closed findings verified

| Item | Verdict | Seen |
|---|---|---|
| #2217 C1-1 | FIXED | rows say the flat has no tariff and is not billed from the tariff; flat shows ₺0,00 |
| #2219 E1-1 | NOT_FIXED | "Tahmini toplam: ₺4.251,75" with "Tahakkuk edilmemiş: 9 / 11 daire"; only ₺1.250,50 was added |
| #2221 G1-7 | FIXED | "Daire tipi ata" on Daire Bilgileri set ₺1.250,50 |
| #2227 UX6-5 | FIXED | bottom labels "Ana Sayfa, Aidat, Sakinler, Finans" complete at 375 px |

## Findings

- Medium (fact, regression of #2219): the second accrual preview of a month still counts flats already billed, also after a fresh sign-in.
- Low (judgment): the duplicate flat refusal prints the numbers as a bracketed list.

## Ambiguities

- Whether "Tahmini toplam" on a top-up run means the month's total or the amount this run adds. Treated as the amount the run adds, as #2219 did.

## Not covered

A file saved by Microsoft Excel (converted with LibreOffice); activation e-mail; second-site registration; opening balances.

![Second-run preview](screens/J-MGR-01-1.jpg)
![Import result](screens/J-MGR-01-2.jpg)
![House type assigned](screens/J-MGR-01-3.jpg)
