# J-SAAS-02: give the manager credentials and renew an expired temporary password

Build `b12422c5`, SaaS admin then the new site manager, 1280x800 and 375x812, "PO Test Çınar Sitesi" (manager e-mail `kotu@`, from J-SAAS-01). Simulated clock moved from 2026-11-19 to 2026-11-23.

**Goal:** the manager gets in, also after the first temporary password has expired.

## Steps
1. "Düzenle": correct the manager e-mail. Save fails with "Hizmet geçici olarak kullanılamıyor" (HTTP 503) ([1](screens/J-SAAS-02-1.jpg)); an address or name change saves.
2. Card, "Şifre Yenile", confirm, step-up password (blank, wrong, right), one-time screen, also at 375 px ([2](screens/J-SAAS-02-2.jpg)). Renew again.
3. Old temporary password refused; "Formu Temizle" empties the form.
4. Clock past expiry: the password is refused with "Geçici şifrenizin süresi doldu...". Admin sees "Süresi doldu" at 375 px and renews.
5. Manager signs in, sets a password (short, common, repeated and current temporary password refused), lands on the setup checklist ([3](screens/J-SAAS-02-3.jpg)).
6. Password change from the profile: refusals work, the valid change is refused with "Yalnızca kendi parolanızı değiştirebilirsiniz." (HTTP 403), also after signing out and in again.

**Result:** goal completed (the manager is in), but the e-mail could not be corrected and the manager cannot change the password from the profile.

## Scores
Execution **85** (goal 40; numbers 30: new site 0 flats and ₺0,00; ledger 15; errors 0: unexpected 503 and 403).
Experience **68**. Quadrant: **Works but painful**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Status, expiry and "Şifre Yenile" on the card |
| efficiency | 4 | Renewal is short |
| form_and_error_prevention | 4 | Step-up and inline checks |
| money_readability | 4 | Only the card's zero totals |
| feedback_and_states | 2 | "Temporarily unavailable" for a permanent failure; misleading 403 text |
| copy_and_language | 4 | Plain Turkish |
| accessibility_and_layout | 3 | One-time screen readable at 375 px ([2](screens/J-SAAS-02-2.jpg)) |

## Previous findings
- None open for this journey.

## Findings
- New (High, fact): changing a site manager's e-mail always fails (503; database: duplicate key `uq_users_one_active_login_per_person`). Reproduced on the new site and on the seeded F1 site.
- Same failure, second effect: the running server keeps the unsaved e-mail. The manager's profile shows `po.cinar@sitepulse.test`, only `kotu@` can sign in, and "Şifre Değiştir" is refused.

## Ambiguities
- `Mert Deneme 1` (the account name plus a digit) is accepted as a password. Treated as a suggestion, as before.
