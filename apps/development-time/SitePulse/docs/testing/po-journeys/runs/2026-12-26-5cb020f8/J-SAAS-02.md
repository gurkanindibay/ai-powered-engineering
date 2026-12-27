# J-SAAS-02: give the manager credentials and renew an expired temporary password

Build 5cb020f8, SaaS admin then the new site manager, 1280x800 and 375x812, "PO Test Çınar Sitesi". Simulated clock moved from 2026-11-19 to 2026-11-23.

**Goal:** the manager gets in, also after the first temporary password has expired.

## Steps
1. Card, "Şifre Yenile", confirm, step-up password (blank, wrong, right), one-time screen.
2. Old temporary password refused at sign-in.
3. Clock past expiry: the renewed password is refused with "Geçici şifrenizin süresi doldu..." ([1](screens/J-SAAS-02-1.jpg)).
4. Admin sees "Süresi doldu" on the card at 375 px and renews ([2](screens/J-SAAS-02-2.jpg)).
5. Manager signs in, `#/change-password`, sets a password (short and mismatched refused), lands on `#/manager/home` with the 4-step setup checklist.

Renewal: 4 clicks (card, confirm, field, verify) plus "Tamam".

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: new site 0 flats and ₺0,00; ledger 15; no unexpected errors 15: the 401/403/400 responses were deliberate).
Experience **89**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Status, expiry and "Şifre Yenile" on the card |
| efficiency | 5 | Short flow |
| form_and_error_prevention | 5 | Confirmation, step-up, inline checks |
| money_readability | 4 | Only the card's zero totals |
| feedback_and_states | 5 | Clear expired, wrong and success states |
| copy_and_language | 4 | Two differently numbered setup lists on the manager home (T6-03) |
| accessibility_and_layout | 4 | Fits at 375 px; one-time screen masks and copies ([3](screens/J-SAAS-02-3.jpg)) |

## Previous findings
- #1723 (e-mail cut off on phone card): fixed.
- #1724 (English role name on sign-out): fixed ("Platform yöneticisi"). The account display name is still "SaaS Platform Admin" (bootstrap data).
- #1708 (no expiry on one-time screen): fixed.
- #1590, #1591, #1592, #1568: still fixed.

## Findings
- T6-02 (ux, Low): "Formu Temizle" on the login screen shows "required" errors on the fields it just cleared.
- T6-03 (ux, Low): the new manager's home lists the setup steps twice with different order and content.

## Suggestions
- One "copy login instructions" button (address, e-mail, password, expiry).

## Ambiguities
- Expiry is shown as dd.mm.yyyy 00:00, about three days after issue. Assumed whole days.
