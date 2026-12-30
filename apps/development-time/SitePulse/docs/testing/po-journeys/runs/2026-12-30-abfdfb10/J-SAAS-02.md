# J-SAAS-02: give the manager credentials and renew an expired temporary password

Build `abfdfb10`, SaaS admin then the new site manager, 1280x800 and 375x812, "PO Test Çınar Sitesi". Simulated clock moved from 2026-11-19 to 2026-11-23.

**Goal:** the manager gets in, also after the first temporary password has expired.

## Steps
1. "Düzenle": `kotu@` refused inline; e-mail corrected to `po.cinar@sitepulse.test` and saved.
2. "Şifre Yenile", confirm, step-up (blank, wrong, right), one-time screen at 375 px ([2](screens/J-SAAS-02-2.jpg)); renew again.
3. Old temporary password refused; "Formu Temizle".
4. Clock past expiry: password refused with "Geçici şifrenizin süresi doldu..."; admin sees "Süresi doldu" at 375 px ([1](screens/J-SAAS-02-1.jpg)) and renews.
5. Manager signs in, sets a password (short, common, repeated and current temporary refused), lands on the setup checklist ([3](screens/J-SAAS-02-3.jpg)).
6. Profile password change: wrong current and common refused, valid change accepted; sign-in with it works.
7. Admin: e-mail of the seeded F1 manager changed and saved; an e-mail already used by another account refused with a clear message, nothing changed in the database.

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: new site 0 flats, ₺0,00; ledger 15; no unexpected errors 15: the 400s were deliberate).
Experience **82**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Status, expiry and "Şifre Yenile" on the card |
| efficiency | 4 | Renewal is short |
| form_and_error_prevention | 4 | Step-up and inline checks; a refused duplicate e-mail closes the edit form |
| money_readability | 4 | Only the card's zero totals |
| feedback_and_states | 5 | Toasts name the problem |
| copy_and_language | 4 | Plain Turkish |
| accessibility_and_layout | 4 | One-time screen and card readable at 375 px |

## Previous findings
- D1-1 (#2175, e-mail change 503, password change 403): **fixed** on a new and a seeded site.

## Findings
- New (Low, fact): when the edited manager e-mail belongs to another account, the edit screen closes and only a toast remains; every edit on the form is lost.

## Ambiguities
- None new.
