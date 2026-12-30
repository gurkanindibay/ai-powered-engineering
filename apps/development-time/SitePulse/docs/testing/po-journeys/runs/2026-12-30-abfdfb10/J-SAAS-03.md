# J-SAAS-03: platform health across sites and spotting a problem site

Build `abfdfb10`, SaaS admin (site setup as the new site's manager), 1280x800 and 375x812, sites F1, F2, F5, "PO Test Çınar Sitesi" (8 flats, ₺625,00 each, due 15.11.2026) and one empty site. Simulated clock 2026-12-02.

**Goal:** see how the platform is doing and find the site that needs attention.

## Steps
Setup as the Çınar manager: block of 8 flats without owner or tariff, dues list, accrual, CSV owner import, accrual again, house type and tariff (flats assigned by API), accrual on screen ([1](screens/J-SAAS-03-1.jpg), [2](screens/J-SAAS-03-3.jpg)). As admin: KPI card, sort "Gecikmiş alacağa göre", "Dikkat gerektirenler", "Detay" at 375 px ([3](screens/J-SAAS-03-4.jpg)), "Düzenle" and back, "Siteler" tab.

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: ₺34.250,00 billed, ₺18.750,00 collected, ₺15.500,00 overdue, %54,7, 29 flats, equal the site cards (F5 ₺29.250,00 / ₺18.750,00 / ₺10.500,00 + Çınar ₺5.000,00 / ₺0,00 / ₺5.000,00); ledger 15; no unexpected errors 15).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | KPIs and attention filter on the landing screen |
| efficiency | 5 | Two clicks to the problem site |
| form_and_error_prevention | 4 | Preview names the flats that will be skipped |
| money_readability | 4 | Footnote says principal only |
| feedback_and_states | 5 | Reason chips ("Gecikmiş borç", "Dairesi yok") |
| copy_and_language | 4 | The skipped-accrual toast repeats one reason for each of 8 flats |
| accessibility_and_layout | 4 | Both widths fit |

## Previous findings
- C1-1 (#2174): **fixed**. With no owners, then with no tariff, no period is stored and Kasım stays available; after the tariff it billed 8 flats, ₺5.000,00.
- C1-2 (#2174): **fixed**. Flats without tariff: "8 dairede tarife tanımlı değil; tahakkukta atlanacak", no estimate.
- C1-3 (#2174): **fixed**. "Borcu Kalmayan (8)" with 8 "BORÇ YOK" rows before the first accrual.

## Findings
- New (Low, fact): a rate-limited sign-in shows "Giriş yapılamadı (Sunucu yanıt kodu: 429)." although a plain message for this case exists in the app. Seen after many sign-ins in a few minutes by the tester's setup calls.

## Suggestions
- State a shared skip reason once, followed by the flat list.

## Ambiguities
- None new.
