# J-SAAS-03: platform health across sites and spotting a problem site

Build `b94fac72`, SaaS admin, 1280x800 and 375x812, sites F1, F2, F5 plus "PO Test Çınar Sitesi" (8 flats, one October accrual of ₺625,00 each, one ₺1.000,00 cash payment on D:1 recorded as an advance) and one empty site, simulated clock 2026-11-23.

**Goal:** see how the platform is doing and find the site that needs attention.

## Steps
Setup as the Çınar manager: flats without a tariff, accrual attempts (API and screen), then tariff and owners and the October accrual on screen. As admin: read the KPI card; sort "Gecikmiş alacağa göre" ([1](screens/J-SAAS-03-1.jpg)); "Dikkat gerektirenler"; "Detay" and "Düzenle" and back; "Siteler" tab; detail at 375 px ([2](screens/J-SAAS-03-2.jpg)).

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: ₺34.250,00 billed, ₺18.750,00 allocated collections, ₺15.500,00 overdue principal, %54,7 and 29 flats equal the site cards (F5 ₺29.250,00 / ₺18.750,00 / ₺10.500,00 + Çınar ₺5.000,00 / ₺0,00 / ₺5.000,00); ledger 15; no unexpected errors 15).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | KPIs and attention filter on the landing screen |
| efficiency | 5 | 2 clicks to the problem site |
| form_and_error_prevention | 4 | Read-only; filters reversible |
| money_readability | 4 | Footnote says principal only; an unallocated advance does not appear as collected |
| feedback_and_states | 5 | Reason chips ("Gecikmiş borç", "Dairesi yok", expired password) |
| copy_and_language | 4 | Sort box shows its full value ([1](screens/J-SAAS-03-1.jpg)) |
| accessibility_and_layout | 4 | Both widths fit ([2](screens/J-SAAS-03-2.jpg)) |

## Previous findings
- F1-2 (#2118, an accrual with every flat skipped still records the month): **fixed**. No `dues_periods` row, the retry is not "already accrued", and October was accrued on screen (8/8, ₺5.000,00) after the tariff was set.

## Findings
- New (Medium, fact), met in the setup as the manager: an accrual that creates nothing shows a green success toast with a check mark, and its reasons are in English with internal unit numbers ("A Blok D:1: Unit 22 has no per-unit tariff and no house-type tariff") ([3](screens/J-SAAS-03-3.jpg)).

## Suggestions
- Age of the overdue per site; late fees next to overdue principal.

## Ambiguities
- "Toplam Tahsilat" excludes the unallocated advance. Assumed intended.
- The setup cash payment was sent by API without a payer role; it was booked as a tenant advance although D:1 owed ₺625,00. Not tested on screen, so not filed.
