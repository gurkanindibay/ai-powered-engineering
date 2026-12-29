# J-SAAS-01: onboard a new site end to end

Build `a4fca20a`, SaaS admin, Turkish UI, 1280x800 and 375x812, presets F1, F2, F5 (simulated clock 2026-11-19).

**Goal:** register a new site with its manager, ready to hand over.

## Steps
1. Sign in; "Yeni Site Kaydet" on Ana Sayfa.
2. Submit empty, then with a bad e-mail and phone (inline errors); check the filled form at 375x812 ([1](screens/J-SAAS-01-1.jpg)).
3. Resize the open form 1280 to 375 and back, and open it at 375 then widen.
4. Save "PO Test Çınar Sitesi", city Ankara, address "Çınar Caddesi No: 5", block "A Blok"; one-time password screen (hide, copy); "Tamam".
5. Same name again with a used e-mail (duplicate-name dialog, then 409 inline).
6. Second new site with blank e-mail and phone; search "Ankara" at 375x812 ([2](screens/J-SAAS-01-2.jpg)).

**Result:** goal completed unaided. Card shows "Ankara • 0 Daire", "Dairesi yok" and "İlk giriş bekliyor". `sites` keeps address and city separately and block "A Blok" exists.

## Scores
Execution **100** (goal 40; numbers 30: ₺29.250,00 / ₺18.750,00 / ₺10.500,00, 21 flats unchanged after the two empty sites; ledger 15; no unexpected errors 15: the 409 was deliberate, the `dev/users` 404 on the sign-in page is the disabled dev route).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Primary button on the first screen |
| efficiency | 5 | One form, one save |
| form_and_error_prevention | 5 | Inline errors, duplicate-name dialog, values kept on resize and after 409 |
| money_readability | 4 | No money in the form |
| feedback_and_states | 5 | One-time screen with expiry, hide, copy and clear copy-failure message |
| copy_and_language | 4 | City field shows a grey "İstanbul" that reads like a filled value |
| accessibility_and_layout | 3 | Fits at 375 px; on home the search box and filters sit behind the bottom bar until scrolled |

## Previous findings
- Low (blank second form copy on widening, #2090 H1-3 "also seen"): **fixed** in both directions; "Vazgeç" once returns home.
- Note (sticky "Panoya kopyalanamadı" toast): **fixed**, gone after "Tamam".

## Findings
- New (Low, judgment): the "Şehir" field shows "İstanbul" in grey under a floated label, so it looks filled; the site is saved with no city.

## Ambiguities
- Clipboard failure is treated as a test-browser limit, not a defect.
