# J-SAAS-01: onboard a new site end to end

Build `b12422c5`, SaaS admin, Turkish UI, 1280x800 and 375x812, presets F1, F2, F5 (simulated clock 2026-11-19).

**Goal:** register a new site with its manager, ready to hand over.

## Steps
1. Sign in; "Yeni Site Kaydet" on Ana Sayfa.
2. Submit empty, then a bad phone (inline errors); check the filled form at 375x812 ([1](screens/J-SAAS-01-1.jpg)); widen again, values stay.
3. Submit with manager e-mail `kotu@`: accepted, one-time password screen (hide, copy), "Tamam".
4. Same name again with the used e-mail (duplicate-name dialog, "Yine de oluştur", then e-mail error inline, values kept); `abc` is refused inline.
5. Second new site "PO Test Silinecek Sitesi" with city, e-mail and phone blank; search "Ankara" at 375x812 ([2](screens/J-SAAS-01-2.jpg)); open the form at 375, widen, "Vazgeç".

**Result:** goal completed unaided. Card shows "Ankara • 0 Daire", "Dairesi yok", "İlk giriş bekliyor". `sites` keeps city and address separately; the second site has an empty city.

## Scores
Execution **100** (goal 40; numbers 30: ₺29.250,00 / ₺18.750,00 / ₺10.500,00 and 21 flats; ledger 15; no unexpected errors 15).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Primary button on the first screen |
| efficiency | 5 | One form, one save |
| form_and_error_prevention | 4 | Inline errors and duplicate-name dialog, but `kotu@` is accepted as the login e-mail |
| money_readability | 4 | No money in the form |
| feedback_and_states | 5 | One-time screen with expiry, hide, copy and copy-failure message |
| copy_and_language | 5 | Plain Turkish |
| accessibility_and_layout | 3 | Fits at 375 px; on home the search results sit below the KPI card and filters |

## Previous findings
- I1-3 (#2121, city placeholder): still fixed.

## Findings
- New (Medium, fact): the manager e-mail only has to contain "@". `kotu@` created the site and the manager account with that login address.

## Ambiguities
- Clipboard failure is treated as a test-browser limit, not a defect.
