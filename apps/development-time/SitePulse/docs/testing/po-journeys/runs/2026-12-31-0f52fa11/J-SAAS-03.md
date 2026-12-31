# J-SAAS-03: platform health across sites and spotting a problem site

Build `0f52fa11`, SaaS admin (site setup as the new site's manager), 1280x800 and 375x812, sites F1, F2, F5, "PO Test Çınar Sitesi" (8 flats at ₺625,00) and one empty site. Simulated clock 2026-12-02 (scheduler ticked).

**Goal:** see how the platform is doing and find the site that needs attention.

## Steps
Setup: house type and 8 flats plus owners by API, "Toplu Aidat Tahakkuku" on screen as the manager (₺5.000,00 preview), scheduler tick. As admin: KPI card, sort "Gecikmiş alacağa göre", "Dikkat gerektirenler" ([1](screens/J-SAAS-03-1.jpg)), "Detay" at 375 px ([2](screens/J-SAAS-03-2.jpg)), "Düzenle" and back. Sign out, repeat sign-ins until rate limited.

**Result:** goal completed unaided. Problem sites sort first: F5 ₺19.000,00, Çınar ₺10.000,00, F2 ₺9.750,00.

## Scores
Execution **100** (goal 40; numbers 30: ₺58.750,00 billed, ₺20.000,00 collected, ₺38.750,00 overdue, %34,0, 29 flats, equal the site cards (F2 ₺9.750,00/₺0,00/₺9.750,00, F5 ₺39.000,00/₺20.000,00/₺19.000,00, Çınar ₺10.000,00/₺0,00/₺10.000,00); ledger 15; no unexpected errors 15: the 429 was deliberate).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | KPIs, sort and attention filter on the landing screen |
| efficiency | 5 | Two clicks to the problem site |
| form_and_error_prevention | 4 | The accrual preview during setup names tariff, flat count and total; the rate-limit message gives no waiting time |
| money_readability | 4 | Footnote says principal only; platform totals cannot be opened |
| feedback_and_states | 5 | Reason chips ("Gecikmiş borç", "Dairesi yok") and a red overdue figure on the detail page |
| copy_and_language | 4 | KPI label "Dikkat Gerektiren Site (Listede)" |
| accessibility_and_layout | 4 | Both widths fit; at 375 px the first card starts below KPI card and filters |

## What would make each score a 5
- form_and_error_prevention (4): Say how long to wait in the rate-limit message ("1 dakika sonra tekrar deneyin").
- money_readability (4): Let "Gecikmiş Alacak" open the per-site amounts that add up to it.
- copy_and_language (4): Rename it to "Dikkat gerektiren site" and drop "(Listede)".
- accessibility_and_layout (4): At 375 px put the sorted or filtered list above the KPI card when a filter is on.

## Previous findings
- #2220 F1-3 (rate-limited sign-in showed a status code): **fixed**. At 375 px the banner reads "Çok fazla deneme yapıldı. Lütfen biraz bekleyip tekrar deneyin.".

## Findings
- None new.

## Suggestions
- "Düzenle" opened from the site detail page returns to the list; return to the detail page instead.

## Ambiguities
- The overdue figure on the SaaS dashboard uses the database clock, so under the simulated clock December dues due on 15.12 already count as overdue. Production has one clock, so no user effect; taken as a test-clock limit, not a defect.
