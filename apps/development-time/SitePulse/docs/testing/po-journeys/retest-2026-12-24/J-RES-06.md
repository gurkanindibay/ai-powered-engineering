# J-RES-06: Join the site from an invitation link and know what happens while waiting

Build 5010196d, preset F8_CAPITAL, persona New applicant (charter: Elif Aydın, who is already seeded, so new names were used), owner A-1 and site manager for the invite and approval, viewports 375x812 (manager at 1280x800).

## Goal

Join the site from an invitation link and know what happens while waiting for approval.

## Steps

1. Owner: 'Sakin Davet', open the household link as a new person, choose 'Eşi', see validation, register: account created at once.
2. Manager: 'Davet Linki' for the site.
3. Applicant: empty submit, fill the form, submit: 'Onay Bekliyor'.
4. Manager rejects with a reason.
5. Applicant applies again as tenant; manager approves.
6. Applicant signs in with the temporary password and reaches the forced password change.

Clicks (approximate, includes sign-in): about 8 for the applicant

## Result

Completed. Both link types work, validation is inline, approval creates the account and forces a new password. Fixed and verified: #1488, #1489, #1491, #1492.

Execution score: **100/100** (goal 40, no money involved 30, ledger 15, errors 15). Experience score: **68/100**. Quadrant: **Works but painful**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | The owner's invite tile is on home. |
| efficiency | 4 | Short forms. |
| form_and_error_prevention | 4 | Inline validation with examples (J-RES-06-1). |
| money_readability | 4 | No money on these screens; scored as clear. |
| feedback_and_states | 3 | Waiting screen gives a status and number but no next step (J-RES-06-2). |
| copy_and_language | 3 | 'UNIT_ONLY (15)' code shown (J-RES-06-3). |
| accessibility_and_layout | 4 | Fits at 375px. |

## Findings

- Low: internal code UNIT_ONLY on the success screen (#1792).
- Low: waiting screen and queue warning wording (#1793).

## Suggestions

- Say who will send the credentials and when.
- Offer a status check on the same link.

## Ambiguities

- The household invite creates an account without manager approval; the charter expects a waiting step. Treated as intended for household members.
- Whether a rejected applicant must be told in the app; no channel exists and e-mail/SMS is off in this environment.

## Screenshots

![J-RES-06-1.jpg](screens/J-RES-06-1.jpg)
![J-RES-06-2.jpg](screens/J-RES-06-2.jpg)
![J-RES-06-3.jpg](screens/J-RES-06-3.jpg)
