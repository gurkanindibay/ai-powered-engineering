# J-SAAS-01: onboard a new site end to end

Build 5cb020f8, SaaS admin, Turkish UI, 1280x800 and 375x812, presets F1, F2, F5 (simulated clock 2026-11-19).

**Goal:** register a new site with its manager, ready to hand over.

## Steps
1. Sign in; "Yeni Site Kaydet" on Ana Sayfa (`#/admin/sites/new`).
2. Submit empty, then with a bad e-mail and phone.
3. Save "PO Test Çınar Sitesi" with manager; one-time password screen (hide, copy); "Tamam".
4. Same name again with a used e-mail (warning, then 409 inline), then with blank e-mail, phone and blocks.
5. Form and one-time screen at 375x812; third site with city "Ankara", then search by city.

Clicks on the happy path: 3 (open, save, "Tamam") plus field entry.

**Result:** goal completed unaided. The card shows "İlk giriş bekliyor"; the manager's first sign-in is walked in J-SAAS-02.

## Scores
Execution **100** (goal 40; numbers 30: counters 3 to 6 correct, 21 flats, ₺29.250,00 / ₺18.750,00 / ₺10.500,00 unchanged; ledger 15; no unexpected errors 15: the one 409 was deliberate).
Experience **82**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Primary button on the first screen |
| efficiency | 5 | One form, one save |
| form_and_error_prevention | 4 | Inline errors and duplicate-name warning ([1](screens/J-SAAS-01-1.jpg)) |
| money_readability | 4 | No money in the form |
| feedback_and_states | 5 | One-time screen with expiry, copy confirmation |
| copy_and_language | 4 | "Yine de oluştur" warning is clear; city field has no visible effect |
| accessibility_and_layout | 3 | City is accepted but never shown or searchable ([2](screens/J-SAAS-01-2.jpg)); 375 px form now fits ([3](screens/J-SAAS-01-3.jpg)) |

## Previous findings
- #1706 (Turkish letters in derived login): fixed (`yonetici.potestcinarsitesi@...`).
- #1707 (invented blocks, `, İstanbul` address, duplicate names): fixed (no blocks, empty address, warning).
- #1708 (expiry on one-time screen, duplicate error twice, 375 px clipping): fixed.
- #1567, #1570, #1568, #1686, #1571: still fixed.

## Findings
- T6-01 (bug, Medium, fact): the city typed on the form is lost.

## Suggestions
- Show plan and licence end on the form; both are still set silently.

## Ambiguities
- Manager e-mail hint shows "yonetici.site@..." before a site name is typed. Accepted as a placeholder.
