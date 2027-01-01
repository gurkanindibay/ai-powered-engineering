# J-RES-09: Sign in for the first time, change the temporary password, sign in with Google

Build 0f52fa11, preset F8_CAPITAL, persona newly approved tenant (Ece Yıldız, from J-RES-06), 375x812.

## Goal

Sign in for the first time, change the temporary password, sign in with Google.

## Steps

1. Sign in with the temporary password: "Şifre Belirleme".
2. Empty, short, mismatched and wrong temporary password; a repeated six-digit block.
3. Account name as password in five spellings and the e-mail local part: all refused (J-RES-09-1). Set a proper password and reach home.
4. Profile, "Şifre Değiştir" with a wrong current password and with the name; sign out (confirmation).
5. Old temporary password refused; new one works.
6. "Google ile Giriş Yap" with the test stub: unknown account; password account with the same e-mail (J-RES-09-2); then after linking in the database (setup).

## Result

Completed. The forced change works, the temporary password stops working, Google sign-in works for a linked account. Predictable passwords, including ASCII spellings of the Turkish name, are refused with a reason. Only the expected 400/401/409 answers appeared (plus the E2E-only dev users 404 on the login page).

Execution score: **100/100**. Experience score: **89/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | The forced screen appears by itself. |
| efficiency | 5 | Short path. |
| form_and_error_prevention | 4 | Short and mismatched passwords are flagged under the field; empty and name-based ones only in a banner at the top (J-RES-09-1). |
| money_readability | 5 | No money involved. |
| feedback_and_states | 4 | The Google conflict says to use the password but that linking is not possible in the app (J-RES-09-2). |
| copy_and_language | 4 | A wrong current password shows both "Mevcut şifre yanlış." and "Mevcut Şifre yanlış." ("Geçici Şifre yanlış." on the forced screen). |
| accessibility_and_layout | 5 | Labelled and fits 375px. |

## What would make each score a 5

- form_and_error_prevention (4): Show the name/e-mail rule and the required-field errors under the field concerned, and state the rule before submit.
- feedback_and_states (4): Offer Google account linking from Profile, or remove the sentence about it and point only to password sign-in.
- copy_and_language (4): Show one message for a wrong current password, using the field's own label.

## Against the previous run

No regression.

## Findings

None.

## Ambiguities

- Linking Google from the profile is still not offered; the message says so, taken as acceptable.
- To set up the Google cases the new account's e-mail and Google link were changed in the test database.

## Screenshots

![J-RES-09-1.jpg](screens/J-RES-09-1.jpg)
![J-RES-09-2.jpg](screens/J-RES-09-2.jpg)
