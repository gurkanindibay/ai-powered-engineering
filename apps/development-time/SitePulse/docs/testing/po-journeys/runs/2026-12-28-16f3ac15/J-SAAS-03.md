# J-SAAS-03: platform health across sites and spotting a problem site

Build `16f3ac15`, SaaS admin, 1280x800 and 375x812, sites F1, F2, F5 plus "PO Test Çınar Sitesi" (8 flats, one accrual, one cash payment) and one empty site, simulated clock 2026-11-23.

**Goal:** see how the platform is doing and find the site that needs attention.

## Steps
Read the KPI card; sort "Gecikmiş alacağa göre"; "Dikkat gerektirenler" ([1](screens/J-SAAS-03-1.jpg)); "Detay" on the overdue site; "Düzenle" and back; "Siteler" tab; detail at 375 px ([2](screens/J-SAAS-03-2.jpg)). Two clicks reach the problem site.

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: ₺34.250,00 billed, ₺19.750,00 collected, ₺14.500,00 overdue principal, %57,7 and 29 flats equal the sites' totals (F5 ₺29.250,00 / ₺18.750,00 / ₺10.500,00 + Çınar ₺5.000,00 / ₺1.000,00 / ₺4.000,00); ledger 15; no unexpected errors 15).
Experience **82**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | KPIs and attention filter on the landing screen |
| efficiency | 5 | 2 clicks to the problem site |
| form_and_error_prevention | 4 | Read-only; filters reversible |
| money_readability | 4 | Footnote says principal only |
| feedback_and_states | 5 | Reason chips ("Gecikmiş borç", "Dairesi yok", expired password) |
| copy_and_language | 3 | Sort box cuts its value to "Gecikmiş alacağa" ([1](screens/J-SAAS-03-1.jpg)) |
| accessibility_and_layout | 4 | Both widths fit ([2](screens/J-SAAS-03-2.jpg)) |

## Previous findings
- No open findings from the previous run for this journey.

## Findings
- New (Low, fact): the sort box drops the word "göre" without an ellipsis at 1280 px.

## Suggestions
- Age of the overdue per site; late fees next to overdue principal.

## Ambiguities
- "Gecikmiş" is principal only. Assumed the footnote defines the scope.
