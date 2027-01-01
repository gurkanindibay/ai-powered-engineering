# J-SAAS-02: give the manager credentials and renew an expired temporary password

Build `0f52fa11`, SaaS admin then the new site manager, 1280x800 and 375x812, "PO Test Çınar Sitesi". Simulated clock moved from 2026-11-19 to 2026-11-23.

**Goal:** the manager gets in, also after the first temporary password has expired.

## Steps
1. "Düzenle": `kotu@` and `ad@ornek..com` refused inline; an e-mail used by another account refused on the field with the form open and edits kept; e-mail then changed to `po.cinar.yeni@sitepulse.test` with a new address, saved.
2. "Şifre Yenile", confirm, step-up (blank, wrong, right), one-time screen at 375 px ([2](screens/J-SAAS-02-2.jpg)); renew again.
3. Old temporary password refused; "Formu Temizle".
4. Clock past expiry: password refused with "Geçici şifrenizin süresi doldu..."; admin sees "Süresi doldu" at 375 px ([1](screens/J-SAAS-02-1.jpg)) and renews.
5. Manager signs in, sets a password (short, common, repeated, current temporary and mismatch refused), lands on the setup checklist ([3](screens/J-SAAS-02-3.jpg)).
6. Profile password change: wrong current and common refused, valid change accepted; sign-in with it works.

**Result:** goal completed unaided.

## Scores
Execution **100** (goal 40; numbers 30: new site 0 flats, ₺0,00; ledger 15; no unexpected errors 15: the 400, 401, 403 and 409 answers were deliberate).
Experience **82**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Status, expiry and "Şifre Yenile" on the card |
| efficiency | 4 | On the admin home the card must be searched and scrolled to before renewing |
| form_and_error_prevention | 4 | Step-up, confirmation and inline checks; a changed manager e-mail (the sign-in identity) is saved with no confirmation |
| money_readability | 4 | Only the card's zero totals |
| feedback_and_states | 5 | Toasts and field errors name the problem; edit form stays open |
| copy_and_language | 4 | Refusal toast ends "kullanılıyor.)."; wrong current password shows "Mevcut şifre yanlış" three times, one prefixed "Bilgi:" |
| accessibility_and_layout | 4 | One-time screen and card readable at 375 px; at 375 px the card sits below KPI card and filters |

## What would make each score a 5
- efficiency (4): Make the "Yönetici şifresi süresi doldu" chip itself start the renewal.
- form_and_error_prevention (4): When the manager e-mail changes, confirm with old and new address before saving.
- money_readability (4): Hide the money line until the site has its first accrual, or label it "Henüz tahakkuk yok".
- copy_and_language (4): Show one refusal message, without the nested full stop and without the "Bilgi:" prefix on errors.
- accessibility_and_layout (4): At 375 px put search results above the KPI card and filters.

## Previous findings
- #2221 G1-5 (duplicate manager e-mail closes the edit screen): **fixed**. The screen stays on `/admin/sites/4/edit`, the field reads "Bu e-posta adresi başka bir hesapta kullanılıyor.", the typed address change stays, database unchanged.
- D1-1 (#2175): still fixed (e-mail change and password change succeed).

## Findings
- New (Low, judgment): an error is shown three times on a wrong current password, one toast prefixed "Bilgi:"; the site-edit refusal toast ends with ".).".

## Ambiguities
- None new.
