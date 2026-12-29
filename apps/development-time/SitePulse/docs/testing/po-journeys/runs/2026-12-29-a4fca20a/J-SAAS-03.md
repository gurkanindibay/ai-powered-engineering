# J-SAAS-03: platform health across sites and spotting a problem site

Build `a4fca20a`, SaaS admin, 1280x800 and 375x812, sites F1, F2, F5 plus "PO Test Çınar Sitesi" (8 flats, one October accrual of ₺625,00 each, one ₺1.000,00 cash payment taken while flat D:1 had no owner) and one empty site, simulated clock 2026-11-23.

**Goal:** see how the platform is doing and find the site that needs attention.

## Steps
Read the KPI card; sort "Gecikmiş alacağa göre" ([1](screens/J-SAAS-03-1.jpg)); "Dikkat gerektirenler"; "Detay" on the overdue site; "Düzenle" and back; "Siteler" tab; detail at 375 px ([2](screens/J-SAAS-03-2.jpg)). Two clicks reach the problem site.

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
- J2-1 (sort box cut to "Gecikmiş alacağa", #2093): **fixed**.

## Findings
- None new on the journey's screens.
- Setup note (API, Medium): an accrual in which every flat is skipped for lack of a tariff still stores the period, and a retry answers "daha önce yapılmış".

## Suggestions
- Age of the overdue per site; late fees next to overdue principal.

## Ambiguities
- "Toplam Tahsilat" excludes the unallocated advance. Assumed intended.
