# J-SAAS-03: platform health across sites and spotting a problem site

Build 5cb020f8, SaaS admin, 1280x800 and 375x812, sites F1, F2, F5 and three empty sites, simulated clock 2026-11-19.

**Goal:** see how the platform is doing and find the site that needs attention.

## Steps
Read the KPI card; "Dikkat gerektirenler" ([1](screens/J-SAAS-03-1.jpg)); sort "Gecikmiş alacağa göre"; "Detay" on the overdue site ([2](screens/J-SAAS-03-2.jpg)); "Düzenle" and back; "Siteler" tab; detail at 375 px ([3](screens/J-SAAS-03-3.jpg)). Two clicks reach the problem site.

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: ₺29.250,00 billed, ₺18.750,00 collected, ₺10.500,00 overdue principal, %64,1 and 21 flats equal the database; ledger 15; no unexpected errors 15).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | KPIs and attention filter on the landing screen |
| efficiency | 5 | 2 clicks to the problem site |
| form_and_error_prevention | 4 | Read-only; filters reversible |
| money_readability | 4 | Footnote says principal only; late fee ₺617,50 is not shown on this side |
| feedback_and_states | 5 | Reason chips ("Gecikmiş borç", "Dairesi yok", expired password) |
| copy_and_language | 4 | "Aktif Site 6 / 6" repeats the large counter |
| accessibility_and_layout | 4 | Both widths fit; refresh icon sits above the add button at 375 px |

## Previous findings
- #1729 (expired-password sites not flagged, summary without actions): fixed.
- #1594, #1595, #1571, #1569, #1596: still fixed.

## Findings
- None new (city not searchable is T6-01).

## Suggestions
- Age of the overdue per site; late fees next to overdue principal.

## Ambiguities
- "Gecikmiş" is principal only. Assumed the footnote defines the scope.
