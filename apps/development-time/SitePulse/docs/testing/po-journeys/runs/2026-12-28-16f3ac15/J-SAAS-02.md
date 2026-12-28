# J-SAAS-02: give the manager credentials and renew an expired temporary password

Build `16f3ac15`, SaaS admin then the new site manager, 1280x800 and 375x812, "PO Test Çınar Sitesi". Simulated clock moved from 2026-11-19 to 2026-11-23.

**Goal:** the manager gets in, also after the first temporary password has expired.

## Steps
1. Card, "Şifre Yenile", confirm, step-up password (blank, wrong, right), one-time screen.
2. Old temporary password refused at sign-in.
3. Clock past expiry: the renewed password is refused with "Geçici şifrenizin süresi doldu...".
4. Admin sees "Süresi doldu" on the card at 375 px and renews ([2](screens/J-SAAS-02-2.jpg)).
5. Manager signs in, sets a password (short, repeated and sequential ones refused), lands on the setup checklist ([3](screens/J-SAAS-02-3.jpg)).
6. Login "Formu Temizle" after a failed sign-in ([1](screens/J-SAAS-02-1.jpg)); password change from the profile.

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: new site 0 flats and ₺0,00; ledger 15; no unexpected errors 15: the 401/403/400 responses were deliberate).
Experience **89**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Status, expiry and "Şifre Yenile" on the card |
| efficiency | 5 | Short flow |
| form_and_error_prevention | 4 | Step-up and inline checks; `123456123456` is accepted |
| money_readability | 4 | Only the card's zero totals |
| feedback_and_states | 5 | Clear expired, wrong and success states |
| copy_and_language | 5 | One setup list ([3](screens/J-SAAS-02-3.jpg)) |
| accessibility_and_layout | 4 | One-time screen subtitle is cut off at 375 px |

## Previous findings
- T6-02 (login "Formu Temizle" shows errors, #2005): **fixed** ([1](screens/J-SAAS-02-1.jpg)).
- T6-03 (two setup lists on manager home, #1997): **fixed**.
- #1728 (trivially weak passwords): **fixed** for a repeated letter, repeats of up to 4 characters and simple sequences.

## Findings
- New (Low, judgment): a repeated 6-digit block (`123456123456`) is accepted.
- New (Low, fact): changing the password does not compare it with the account's name ("deniz kaya" accepted for Deniz Kaya).

## Suggestions
- One "copy login instructions" button (address, e-mail, password, expiry).

## Ambiguities
- "Açılış bakiyeleri" sits unnumbered between steps 3 and 4 and is not counted in "0/4". Accepted as an optional step.
