# J-SAAS-01: onboard a new site end to end

Build `0f52fa11`, SaaS admin, Turkish UI, 1280x800 and 375x812, presets F1, F2, F5 (simulated clock 2026-11-19).

**Goal:** register a new site with its manager, ready to hand over.

## Steps
1. Sign in; "Yeni Site Kaydet" (now a full page); submit empty (inline errors), then e-mail `kotu@`, `abc`, `a@b`, `x@@ornek.com`, `a@ornek.com.`, `a@.ornek.com`, `ad@ornek..com` and phone `abc` (all refused inline).
2. Save valid data: one-time password screen with expiry, hide and copy, "Tamam".
3. Same name and e-mail again: duplicate-name dialog, "Yine de oluştur", e-mail error inline on the field, values kept at 375x812 ([1](screens/J-SAAS-01-1.jpg)).
4. Second new site "PO Test Silinecek Sitesi" with city, e-mail and phone blank; search "Ankara" at 375x812 ([2](screens/J-SAAS-01-2.jpg)); "Siteler" tab.

**Result:** goal completed unaided. Card shows "Ankara • 0 Daire", "Dairesi yok", "İlk giriş bekliyor".

## Scores
Execution **100** (goal 40; numbers 30: ₺29.250,00 / ₺18.750,00 / ₺10.500,00, %64,1 and 21 flats, unchanged by the empty sites; ledger 15; no unexpected errors 15: the 409 was deliberate).
Experience **89**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Primary button on the first screen |
| efficiency | 5 | One form, one save |
| form_and_error_prevention | 4 | Inline errors and duplicate-name dialog; `a..b@ornek.com` still passes client and server |
| money_readability | 4 | No money in the form; card money line is ₺0,00 |
| feedback_and_states | 5 | One-time screen with expiry; field-level duplicate e-mail error |
| copy_and_language | 5 | Plain Turkish; the helper shows the derived sign-in address as the name is typed |
| accessibility_and_layout | 4 | At 375 px search results on "Ana Sayfa" sit below the KPI card and filters (the "Siteler" tab shows them on the first screen) |

## What would make each score a 5
- form_and_error_prevention (4): Refuse consecutive dots before the @ too, with the same inline message.
- money_readability (4): Let "Gecikmiş Alacak" on the home KPI card open the sites that make up ₺10.500,00.
- accessibility_and_layout (4): At 375 px on Ana Sayfa, move the search box and results above the KPI card, or collapse the three filters into one "Filtreler" button.

## Previous findings
- #2221 G1-4 (`ad@ornek..com` accepted): **fixed** on screen ("Geçerli bir e-posta adresi girin") and the create request answers 400 VALIDATION_FAILED.

## Findings
- New (Low, fact): `a..b@ornek.com` (consecutive dots in the local part) is accepted by the form and by the create request (201).

## Ambiguities
- None new.
