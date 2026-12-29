# J-SAAS-03: platform health across sites and spotting a problem site

Build `b12422c5`, SaaS admin, 1280x800 and 375x812, sites F1, F2, F5, "PO Test Çınar Sitesi" (8 flats, November ₺625,00 each, due 15.11.2026), one empty site and "PO Test B1 Sitesi" (3 flats without tariff). Simulated clock 2026-12-02.

**Goal:** see how the platform is doing and find the site that needs attention.

## Steps
Setup as the Çınar manager: flats without owner or tariff, accrual, owner import, accrual again, tariff, then accrual (API, because the screen blocks it). B1 manager: owners without tariff, accrual on screen ([2](screens/J-SAAS-03-2.jpg)). As admin: KPI card, sort "Gecikmiş alacağa göre", "Dikkat gerektirenler", "Detay" and "Düzenle" and back, "Siteler" tab, detail at 375 px ([3](screens/J-SAAS-03-3.jpg)).

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: ₺34.250,00 billed, ₺18.750,00 collected, ₺15.500,00 overdue, %54,7, 32 flats, 6 sites equal the site cards (F5 ₺29.250,00 / ₺18.750,00 / ₺10.500,00 + Çınar ₺5.000,00 / ₺0,00 / ₺5.000,00); ledger 15; no unexpected errors 15).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | KPIs and attention filter on the landing screen |
| efficiency | 5 | Two clicks to the problem site |
| form_and_error_prevention | 4 | Read-only; filters reversible |
| money_readability | 4 | Footnote says principal only |
| feedback_and_states | 5 | Reason chips ("Gecikmiş borç", "Dairesi yok") |
| copy_and_language | 4 | Sort box shows its full value |
| accessibility_and_layout | 4 | Both widths fit ([3](screens/J-SAAS-03-3.jpg)) |

## Previous findings
- B1-1 (#2144): **fixed**. A skipped accrual now shows a warning-styled toast, Turkish reasons and flat labels only ([2](screens/J-SAAS-03-2.jpg)); with no owners it names the flats in Turkish.
- F1-2 (#2118): **partly back**, see below. With owners present and no tariff, no period row is stored (B1 site).

## Findings (manager setup)
- New (High, fact, regression of #2118): an accrual on ownerless flats opens Kasım with nothing billed. After owners and tariff are added, "Toplu Aidat Tahakkuku" is disabled for Kasım ("Tahakkuk yapılamadı · 8 daire atlandı") and no other month can be chosen ([1](screens/J-SAAS-03-1.jpg)). The same request by API bills 8 flats, ₺5.000,00.
- Same path: the second attempt (owners, no tariff) answers "daha önce yapılmış. Mükerrer tahakkuk engellendi" although nothing was billed.
- New (Medium, fact): the accrual preview estimates "Tipsiz daire: ₺1.400,00 × 3 daire, ₺4.200,00" for flats without a tariff; the accrual then bills nothing.

## Suggestions
- State a shared skip reason once, followed by the flat list.

## Ambiguities
- Opening a month when every flat is vacant is taken as intended; blocking the later accrual is not.
