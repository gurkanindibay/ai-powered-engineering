# J-RES-09: Sign in for the first time, change the temporary password, sign in with Google

Build 16f3ac15, preset F8_CAPITAL, persona newly approved tenant (from J-RES-06), 375x812.

## Goal

Sign in for the first time, change the temporary password, sign in with Google.

## Steps

1. Sign in with the temporary password: "Şifre Belirleme".
2. Empty, wrong temporary password, short and mismatched input.
3. Set the new password, reach home.
4. Profile, "Şifre Değiştir" with a wrong current password; sign out (confirmation).
5. Old temporary password refused.
6. "Google ile Giriş Yap" with the test stub: unlinked account first; then a password account with the same e-mail; then after linking in the database (setup).

Clicks: 3 from sign-in to home on the plain path.

## Result

Completed. Forced change works, temporary password stops working, Google sign-in works for a linked account with no 403. A Google sign-in whose e-mail belongs to a password account answers 409 with "Bu işlem mevcut kayıtla veya durumla çakışıyor.", which does not say what to do, and the profile has no way to link Google.

Execution score: **100/100** (400/401/409 were deliberate). Experience score: **79/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Forced screen appears by itself. |
| efficiency | 5 | Short path. |
| form_and_error_prevention | 4 | Field errors under the inputs (J-RES-09-1). |
| money_readability | 4 | No money involved. |
| feedback_and_states | 3 | Vague conflict text for a Google sign-in on a password account. |
| copy_and_language | 4 | "Mevcut şifre yanlış." and "Geçici Şifre yanlış." name the same field. |
| accessibility_and_layout | 4 | Fits at 375px. |

## Against the previous run

Fixed: change-password banner and field give the reason (T3-10, J-RES-09-2); unknown Google account is told to ask for an invitation (T3-11, J-RES-09-3); no owner-only household request after Google sign-in (T3-12).

## Findings

New (Low): conflict message for Google sign-in on a password account.

## Ambiguities

- Whether a password user should be able to link Google from the profile: not offered; reported as part of the message finding.

## Screenshots

![J-RES-09-1.jpg](screens/J-RES-09-1.jpg)
![J-RES-09-2.jpg](screens/J-RES-09-2.jpg)
![J-RES-09-3.jpg](screens/J-RES-09-3.jpg)
