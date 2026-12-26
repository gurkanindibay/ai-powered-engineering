# J-RES-09: Sign in for the first time, change the temporary password, sign in with Google

Build 5cb020f8, preset F8_CAPITAL, persona newly approved tenant (from J-RES-06), 375x812.

## Goal

Sign in for the first time, change the temporary password, sign in with Google.

## Steps

1. Sign in with the temporary password: (redacted) "Şifre Belirleme".
2. Empty, wrong temporary password, short and mismatched input; type again after the error banner.
3. Set the new password, reach home.
4. Profile, "Şifre Değiştir" with a wrong current password; sign out (confirmation).
5. Old temporary password refused.
6. "Google ile Giriş Yap" with the test stub: unlinked account first, then after linking the account in the database (setup).

Clicks: 3 from sign-in to home on the plain path.

## Result

Completed. Forced change works, temporary password stops working, Google sign-in works for a linked account.

Execution score: **100/100** (goal 40, no money 30, ledger 15, errors 15; 400/401 were deliberate, see T3-12 for one unexpected 403). Experience score: **79/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Forced screen appears by itself. |
| efficiency | 5 | Short path. |
| form_and_error_prevention | 4 | Field errors under the inputs; banner for missing fields (J-RES-09-1). |
| money_readability | 4 | No money involved. |
| feedback_and_states | 3 | Unlinked Google account gets "Girilen bilgiler geçersiz veya eksik" (T3-11); the change-password banner says only "Şifre güncellenemedi" and the reason is in a toast (J-RES-09-2, T3-10). |
| copy_and_language | 4 | "Mevcut şifre" and "Geçici Şifre" name the same field on the forced screen. |
| accessibility_and_layout | 4 | Fits at 375px. |

## Against the previous run

Fixed: typing works after the error banner (#1797), a wrong current password no longer signs out (#1873), Google sign-in is testable. "Oturumunuz sonlandı" after reload is the E2E build behaviour (see #1798 note in the previous summary), not re-filed.

## Findings

T3-10, T3-11, T3-12.

## Ambiguities

- Whether an unknown Google account should be told to use an invitation; taken as yes (the server's reason is "An invitation token is required").

## Screenshots

![J-RES-09-1.jpg](screens/J-RES-09-1.jpg)
![J-RES-09-2.jpg](screens/J-RES-09-2.jpg)
![J-RES-09-3.jpg](screens/J-RES-09-3.jpg)
