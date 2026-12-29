# J-RES-09: Sign in for the first time, change the temporary password, sign in with Google

Build a4fca20a, preset F8_CAPITAL, persona newly approved tenant (from J-RES-06), 375x812.

## Goal

Sign in for the first time, change the temporary password, sign in with Google.

## Steps

1. Sign in with the temporary password: "Şifre Belirleme".
2. Empty, short, mismatched and wrong temporary password; a repeated six-digit block.
3. Set the account name in ASCII spelling (account Ece Yıldız) and reach home.
4. Profile, "Şifre Değiştir" with a wrong current password and with "Ece Yıldız"; sign out (confirmation).
5. Old temporary password refused; new one works.
6. As Selin, try her own name and a repeated six-digit block.
7. "Google ile Giriş Yap" with the test stub: unknown account; password account with the same e-mail; then after linking in the database (setup).

## Result

Completed. Forced change works, the temporary password stops working, Google sign-in works for a linked account. A repeated six-digit block and Selin's own name are refused. The name typed without the Turkish ı is accepted.

Execution score: **100/100**. Experience score: **82/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Forced screen appears by itself. |
| efficiency | 5 | Short path. |
| form_and_error_prevention | 4 | Predictable passwords are refused with a reason (J-RES-09-1); the name check misses Turkish letters typed as ASCII. |
| money_readability | 4 | No money involved. |
| feedback_and_states | 4 | Google conflict now says to sign in with the password (J-RES-09-2). |
| copy_and_language | 4 | "Mevcut şifre yanlış." and "Geçici Şifre yanlış." name the same field. |
| accessibility_and_layout | 4 | Fits at 375px. |

## Against the previous run

Fixed: clear message for Google sign-in on a password account (G1-1, #2089); a repeated six-digit block is refused (G1-2); a password equal to the account name is refused (G1-3), except as noted below.

## Findings

New (Low): a name with Turkish letters is accepted as password when typed in ASCII (Ece Yıldız typed with a plain i).

## Ambiguities

- Linking Google from the profile is still not offered; the message says so, taken as acceptable.
- Whether ASCII spellings of a Turkish name count as the name: treated as yes (Low).

## Screenshots

![J-RES-09-1.jpg](screens/J-RES-09-1.jpg)
![J-RES-09-2.jpg](screens/J-RES-09-2.jpg)
![J-RES-09-3.jpg](screens/J-RES-09-3.jpg)
