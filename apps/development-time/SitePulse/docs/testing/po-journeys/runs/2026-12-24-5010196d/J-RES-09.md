# J-RES-09: Sign in for the first time, change the temporary password, sign in with Google

Build 5010196d, preset F8_CAPITAL, persona Newly approved tenant, viewports 375x812.

## Goal

Sign in for the first time, change the temporary password, sign in with Google.

## Steps

1. Sign in with the temporary password: forced 'Şifre Belirleme' screen.
2. Try empty, short and mismatched passwords.
3. Set a new password and reach the home screen.
4. Sign out; 'Google ile Giriş Yap'.
5. Old temporary password is refused; new password works; open 'Şifre Değiştir'.

Clicks (approximate, includes sign-in): 4 from sign-in to home on the first attempt

## Result

First sign-in and forced change work and the temporary password stops working. Google sign-in could not be tested (the test build leads to a missing stub page).

Execution score: **80/100** (goal 20 because of the lost-focus recovery and the untestable Google step, money 30, ledger 15, errors 15). Experience score: **71/100**. Quadrant: **Looks fine, broken**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Forced screen appears by itself. |
| efficiency | 4 | Short path. |
| form_and_error_prevention | 3 | After an error banner, typing keeps one character (J-RES-09-1); 12 identical characters are accepted. |
| money_readability | 4 | No money involved. |
| feedback_and_states | 3 | Clear errors; reload silently signs out. |
| copy_and_language | 4 | Plain Turkish. |
| accessibility_and_layout | 4 | Fits at 375px. |

## Findings

- #1797 Medium: password field loses focus after the error banner.
- Low: reload signs out (#1798).

## Suggestions

- Show the password rule inline and reject trivial passwords.
- Keep the session across reload.

## Ambiguities

- Password policy is only 10 characters; 'aaaaaaaaaaaa' is accepted. Treated as product policy.
- Google sign-in and account linking are untestable locally.

## Screenshots

![J-RES-09-1.jpg](screens/J-RES-09-1.jpg)
![J-RES-09-2.jpg](screens/J-RES-09-2.jpg)
![J-RES-09-3.jpg](screens/J-RES-09-3.jpg)
