# J-SAAS-03: platform health across sites and spotting a problem site

Build 5010196d, SaaS admin, 1280x800 and 375x812, sites F5, F2, F1 and two empty sites, simulated clock 2026-11-19. Role issue #1444.

**Goal:** see how the platform is doing and find the site that needs attention.

## Steps
Read the KPI card; "Dikkat gerektirenler"; sort "Gecikmiş alacağa göre"; "Detay" on the overdue site; "Siteler" tab. Two clicks reach the problem site's detail.

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: ₺29.250,00 billed, ₺18.750,00 collected, ₺10.500,00 overdue principal, %64,1 and 21 flats all equal the database; ledger GREEN 15; no unexpected errors 15).
Experience **82**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | KPIs and attention filter on the landing screen ([1](screens/J-SAAS-03-1.jpg)) |
| efficiency | 5 | 2 clicks to the problem site |
| form_and_error_prevention | 4 | Read-only flow; filters are reversible |
| money_readability | 4 | Footnote explains principal-only; late fee ₺617,50 is not shown anywhere on this side |
| feedback_and_states | 4 | Health badges are clear; expired-password site is not flagged as attention |
| copy_and_language | 4 | "Aktif Site" tile repeats the large counter |
| accessibility_and_layout | 4 | Fits both widths; detail page is read only ([2](screens/J-SAAS-03-2.jpg), [3](screens/J-SAAS-03-3.jpg)) |

## Verified fixes
#1594 search, filter, sort, badges and detail: fixed. #1595 collected and overdue KPIs with scope note: fixed. #1571 "Siteler" differs from "Ana Sayfa" and has its own URL: fixed. #1569 plan shows "Standart": fixed. #1596/#1572 Turkish labels: fixed.

## Findings
- #1729 (enhancement, Medium, judgment): attention filter omits expired-password sites; summary has no actions.

## Suggestions
- Trend or aging per site (how old is the overdue).
- Show late fees next to overdue principal.

## Ambiguities
- "Gecikmiş" is principal only while the seed's overdue figure counts the current period with late fee. Assumed the footnote defines the intended scope.
