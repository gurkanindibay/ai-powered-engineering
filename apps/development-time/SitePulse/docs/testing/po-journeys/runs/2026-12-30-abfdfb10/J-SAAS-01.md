# J-SAAS-01: onboard a new site end to end

Build `abfdfb10`, SaaS admin, Turkish UI, 1280x800 and 375x812, presets F1, F2, F5 (simulated clock 2026-11-19).

**Goal:** register a new site with its manager, ready to hand over.

## Steps
1. Sign in; "Yeni Site Kaydet"; submit empty (inline errors), then a bad phone and e-mail `kotu@`, `abc`, `a@b`, `x@@ornek.com` (all refused inline).
2. Submit with `ad@ornek..com`: accepted, one-time password screen, "Tamam".
3. Same name and e-mail again: duplicate-name dialog, "Yine de oluştur", e-mail error inline, values kept at 375x812 ([1](screens/J-SAAS-01-1.jpg)).
4. Second new site "PO Test Silinecek Sitesi" with city, e-mail and phone blank; search "Ankara" at 375x812 ([2](screens/J-SAAS-01-2.jpg)).

**Result:** goal completed unaided. Card shows "Ankara • 0 Daire", "Dairesi yok", "İlk giriş bekliyor".

## Scores
Execution **100** (goal 40; numbers 30: ₺29.250,00 / ₺18.750,00 / ₺10.500,00 and 21 flats; ledger 15; no unexpected errors 15: the 409 was deliberate).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Primary button on the first screen |
| efficiency | 5 | One form, one save |
| form_and_error_prevention | 4 | Inline errors and duplicate-name dialog; a doubled dot in the domain still passes |
| money_readability | 4 | No money in the form |
| feedback_and_states | 5 | One-time screen with expiry, hide and copy |
| copy_and_language | 5 | Plain Turkish |
| accessibility_and_layout | 3 | At 375 px the search results sit below the KPI card and filters |

## Previous findings
- D1-2 (#2175, `kotu@` accepted): **fixed** on screen.

## Findings
- New (Low, fact): `ad@ornek..com` (empty domain label) is accepted and becomes the manager's login.

## Ambiguities
- None new.
