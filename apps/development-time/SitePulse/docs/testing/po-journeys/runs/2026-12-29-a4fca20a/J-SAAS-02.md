# J-SAAS-02: give the manager credentials and renew an expired temporary password

Build `a4fca20a`, SaaS admin then the new site manager, 1280x800 and 375x812, "PO Test Çınar Sitesi". Simulated clock moved from 2026-11-19 to 2026-11-23.

**Goal:** the manager gets in, also after the first temporary password has expired.

## Steps
1. Card, "Şifre Yenile", confirm, step-up password (blank, wrong, right), one-time screen, also at 375 px ([1](screens/J-SAAS-02-1.jpg)).
2. Old temporary password refused at sign-in.
3. Clock past expiry: the renewed password is refused with "Geçici şifrenizin süresi doldu...".
4. Admin sees "Süresi doldu" on the card at 375 px and renews ([2](screens/J-SAAS-02-2.jpg)).
5. Manager signs in, sets a password (short, repeated, common, repeated 6-digit block and own name refused), lands on the setup checklist ([3](screens/J-SAAS-02-3.jpg)).
6. "Formu Temizle" after a failed sign-in; password change from the profile (same refusals).

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: new site 0 flats and ₺0,00; ledger 15; no unexpected errors 15: the 401/403/400 responses were deliberate).
Experience **93**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Status, expiry and "Şifre Yenile" on the card |
| efficiency | 5 | Short flow |
| form_and_error_prevention | 5 | Step-up, inline checks, weak passwords refused |
| money_readability | 4 | Only the card's zero totals |
| feedback_and_states | 5 | Clear expired, wrong and success states |
| copy_and_language | 5 | One setup list ([3](screens/J-SAAS-02-3.jpg)) |
| accessibility_and_layout | 4 | One-time screen fully readable at 375 px ([1](screens/J-SAAS-02-1.jpg)) |

## Previous findings
- G1-2 (`123456123456` accepted, #2089): **fixed**.
- G1-3 (name as password accepted, #2089): **fixed** for the exact name.
- J2-2 (one-time screen text cut at 375 px, #2093): **fixed**.

## Findings
- None new.

## Suggestions
- One "copy login instructions" button (address, e-mail, password, expiry).
- Also refuse the name without its space plus a digit ("denizkaya1" is accepted).

## Ambiguities
- "Account name" in G1-3 is read as the exact full name; near variants are a suggestion only.
