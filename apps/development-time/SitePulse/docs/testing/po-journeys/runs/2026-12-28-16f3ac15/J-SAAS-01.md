# J-SAAS-01: onboard a new site end to end

Build `16f3ac15`, SaaS admin, Turkish UI, 1280x800 and 375x812, presets F1, F2, F5 (simulated clock 2026-11-19).

**Goal:** register a new site with its manager, ready to hand over.

## Steps
1. Sign in; "Yeni Site Kaydet" on Ana Sayfa.
2. Submit empty, then with a bad e-mail and phone (inline errors).
3. Save "PO Test Çınar Sitesi", city Ankara, address "Çınar Caddesi No: 5"; one-time password screen (hide, copy); "Tamam".
4. Same name again with a used e-mail (duplicate-name dialog, then 409 inline).
5. Second new site with blank e-mail and phone; search "Ankara" at 375x812 ([1](screens/J-SAAS-01-1.jpg)).

**Result:** goal completed unaided. Card shows "Ankara • 0 Daire" and "İlk giriş bekliyor"; search by city finds it. `sites` row keeps address and city separately.

## Scores
Execution **100** (goal 40; numbers 30: ₺29.250,00 / ₺18.750,00 / ₺10.500,00, 21 flats unchanged; ledger 15; no unexpected errors 15: the 409 was deliberate; "Panoya kopyalanamadı" is the headless browser's clipboard).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Primary button on the first screen |
| efficiency | 5 | One form, one save |
| form_and_error_prevention | 4 | Inline errors, duplicate-name dialog; resizing across the phone breakpoint empties the form |
| money_readability | 4 | No money in the form |
| feedback_and_states | 5 | One-time screen with expiry, hide and copy |
| copy_and_language | 4 | Clear Turkish |
| accessibility_and_layout | 4 | Fits at 375 px; city shown and searchable ([1](screens/J-SAAS-01-1.jpg)) |

## Previous findings
- T6-01 (city discarded, #1996): **fixed**.

## Findings
- New (Low, fact): widening the window from 375 to 1280 px with the new-site form open shows a second, blank copy of the form on top of the filled one; "Vazgeç" must be pressed twice and the old values reappear after the first press.
- Note: the sticky "Panoya kopyalanamadı" error toast stays on the following screens until closed (same pattern as T6-06).

## Ambiguities
- Clipboard failure is treated as a test-browser limit, not a defect.
