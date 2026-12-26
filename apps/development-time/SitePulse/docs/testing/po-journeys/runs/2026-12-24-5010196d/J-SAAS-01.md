# J-SAAS-01: onboard a new site end to end

Build 5010196d, SaaS admin, Turkish UI, 1280x800 and 375x812, presets F5/F2/F1 (simulated clock 2026-09-01). Role issue #1444.

**Goal:** register a new site with its manager, ready to hand over.

## Steps
1. Sign in; "Yeni Site Kaydet" on Ana Sayfa (route `#/admin/sites/new`).
2. Submit empty, then with a bad e-mail and phone, to check validation.
3. Save "PO Test Çınar Sitesi" with manager; read the one-time password screen; "Tamam".
4. Search the card; try a duplicate e-mail; try a duplicate name with blank e-mail, phone and blocks.
5. Open the form at 375x812.

Clicks for the happy path: 3 (open form, save, "Tamam") plus field entry.

**Result:** goal completed unaided. The card shows "İlk giriş bekliyor" and the temporary password expiry date. First sign-in of the new manager is walked in J-SAAS-02.

## Scores
Execution **100** (goal 40, numbers 30: site counters 3 to 5 correct, ledger health GREEN 15, no unexpected errors 15: the one 409 was a deliberate duplicate).
Experience **75**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Primary button on the first screen |
| efficiency | 5 | One form, one save |
| form_and_error_prevention | 3 | Inline errors are good, but blocks are invented and duplicate names accepted (#1707) |
| money_readability | 4 | No money in the form; dashboard totals are labelled |
| feedback_and_states | 4 | Clear one-time screen; duplicate error shown twice ([2](screens/J-SAAS-01-2.jpg)) |
| copy_and_language | 3 | "sitesi sitesi", `potestnarsitesi` (#1706) |
| accessibility_and_layout | 4 | Clipped helper and cramped button at 375 px ([3](screens/J-SAAS-01-3.jpg)) |

## Verified fixes
- #1567 phone validation and #1570 inline errors and `*` markers: fixed ([1](screens/J-SAAS-01-1.jpg)).
- #1568 copy button, show/hide, one-time warning, sign-in instructions: fixed. Copy failed in headless Chromium with a clear fallback message (clipboard permission, not judged a defect).
- #1686 invented phone: fixed (phone stored empty). The derived e-mail is now announced in a hint.
- #1571 form has its own URL: fixed.

## Findings
- #1706 (bug, Medium, fact): derived login drops Turkish letters.
- #1707 (bug, Medium, fact): default blocks created even when cleared, address `, İstanbul`, duplicate names accepted.
- #1708 (enhancement, Low, fact): doubled "sitesi", no expiry on the one-time screen, duplicate error, mobile clipping.

## Suggestions
- Show the plan and licence end on the form; both are set silently (STANDARD, one year).
- Offer "copy login instructions" (address, e-mail, password, expiry) as one block.

## Ambiguities
- Should a site name be unique? Assumed: allowed but warned.
- Should blocks be mandatory? Assumed: optional, never invented.
