# J-RES-06: Join the site from an invitation link and know what happens while waiting

Build 5cb020f8, preset F8_CAPITAL, persona new applicants, owner A-1 and site manager for invite and approval, 375x812 (manager 1280x800).

## Goal

Join the site from an invitation link and know what happens while waiting for approval.

## Steps

1. Owner: "Malik Sakin Davet", open the household link as a new person, choose "Eşi", submit empty, register: account created at once with a one-time password.
2. Manager: "Davet Linki" for the site.
3. Applicant: empty submit, fill, submit: "Başvurunuz Alındı", "Onay Bekliyor".
4. Manager rejects with a reason; applicant applies again (A-7, tenant); manager approves after the move-in preview.

Clicks: about 10 for the applicant.

## Result

Completed. Rejection and reason are stored (pending_registrations #1), approval creates the account.

Execution score: **100/100** (goal 40, no money involved 30, ledger 15, errors 15). Experience score: **82/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Invite tile on the owner's home. |
| efficiency | 4 | Short forms. |
| form_and_error_prevention | 5 | Inline validation (J-RES-06-1); approval previews who lives in the flat afterwards. |
| money_readability | 4 | No money on these screens. |
| feedback_and_states | 5 | Waiting screen says who sends the result and how to ask (J-RES-06-2). |
| copy_and_language | 4 | Move-in date shown as 2026-11-19 and link validity as 2.1.2027 (T3-09). |
| accessibility_and_layout | 4 | Fits at 375px. |

## Against the previous run

Fixed: no "UNIT_ONLY (15)" code (#1792); waiting screen gives the next step and the queue warning names the registered owner (#1793).

## Findings

T3-09.

## Ambiguities

- A household invite creates an account without manager approval; treated as intended.
- A rejected applicant learns the result only from the manager (no e-mail/SMS here); the screen says so.

## Screenshots

![J-RES-06-1.jpg](screens/J-RES-06-1.jpg)
![J-RES-06-2.jpg](screens/J-RES-06-2.jpg)
