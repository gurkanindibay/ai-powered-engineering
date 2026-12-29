# J-RES-09: Sign in for the first time, change the temporary password, sign in with Google

Build b94fac72, preset F8_CAPITAL, persona newly approved tenant (Ece Yıldız, from J-RES-06), 375x812.

## Goal

Sign in for the first time, change the temporary password, sign in with Google.

## Steps

1. Sign in with the temporary password: "Şifre Belirleme".
2. Empty, short, mismatched and wrong temporary password; a repeated six-digit block.
3. Try the account name as password: "Ece Yıldız", "Ece Yildiz", "ece yildiz", "ECE YILDIZ", "ECE YİLDİZ", and the e-mail local part; all refused. Set a proper password and reach home.
4. Profile, "Şifre Değiştir" with a wrong current password and with "Ece Yildiz"; sign out (confirmation).
5. Old temporary password refused; new one works.
6. As Selin, try her own name and a repeated six-digit block.
7. "Google ile Giriş Yap" with the test stub: unknown account; password account with the same e-mail; then after linking in the database (setup).

## Result

Completed. Forced change works, the temporary password stops working, Google sign-in works for a linked account. Predictable passwords, including ASCII spellings of a Turkish name, are refused.

Execution score: **100/100**. Experience score: **86/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Forced screen appears by itself. |
| efficiency | 5 | Short path. |
| form_and_error_prevention | 5 | Predictable passwords are refused with a reason in every spelling tried (J-RES-09-1, -3). |
| money_readability | 4 | No money involved. |
| feedback_and_states | 4 | Google conflict says to sign in with the password (J-RES-09-2). |
| copy_and_language | 4 | "Mevcut şifre yanlış." and "Geçici Şifre yanlış." name the same field. |
| accessibility_and_layout | 4 | Fits at 375px. |

## Against the previous run

Fixed: a name with Turkish letters typed as ASCII is now refused (A2-1, #2109). The G1-1, G1-2, G1-3 fixes of the earlier run still hold.

## Findings

None.

## Ambiguities

- Linking Google from the profile is still not offered; the message says so, taken as acceptable.
- The account used was approved through the API so that the temporary password could be typed by the tester without being displayed.

## Screenshots

![J-RES-09-1.jpg](screens/J-RES-09-1.jpg)
![J-RES-09-2.jpg](screens/J-RES-09-2.jpg)
![J-RES-09-3.jpg](screens/J-RES-09-3.jpg)
