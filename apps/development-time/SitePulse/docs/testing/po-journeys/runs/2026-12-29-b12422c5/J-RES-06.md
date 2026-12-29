# J-RES-06: Join the site from an invitation link and know what happens while waiting

Build b12422c5, preset F8_CAPITAL, persona new applicants; owner A-1/A-7 and site manager for invite and approval, 375x812 (manager 1280x800).

## Goal

Join the site from an invitation link and know what happens while waiting for approval.

## Steps

1. Owner: "Malik Sakin Davet" while the home shows D:7 (empty flat); open the household link as a new person, submit empty, choose "Eşi", submit: "Başvuru Tamamlanamadı, bu e-posta ile zaten kayıtlı bir hesap bulunuyor" (wrong, J-RES-06-1).
2. Owner switches to D:1, new invite, same data: account created with a one-time password.
3. Manager: "Davet Linki" for the site, opened twice.
4. Applicant (Ece Yıldız, tenant, A-7): empty submit, fill, submit: "Başvurunuz Alındı", "Onay Bekliyor".
5. Manager rejects with a reason; applicant applies again; manager approves after the move-in preview ("Taşınma Tarihi 19.11.2026").

## Result

Completed. Rejection and reason stored (request 1 REJECTED), approval creates the account. The household member is stored as SPOUSE. The household link for an empty flat fails with a wrong reason: the API answers 409 "The unit has no active household; contact your site manager", the screen says the e-mail already has an account, and no such account exists.

Execution score: **85/100**. Experience score: **71/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Invite tile on the owner's home, below the fold for an owner with a capital debt. |
| efficiency | 4 | Short forms. |
| form_and_error_prevention | 4 | Inline validation (J-RES-06-2); an invite is offered for a flat that cannot accept it. |
| money_readability | 4 | No money on these screens. |
| feedback_and_states | 3 | Wrong failure reason on the household form (J-RES-06-1); waiting screen says who gives the answer (J-RES-06-3). |
| copy_and_language | 4 | Dates are dd.MM.yyyy. |
| accessibility_and_layout | 4 | Fits at 375px. |

## Against the previous run

The site link path is unchanged. The household link was not tried on an empty flat before.

## Findings

- Medium (fact): household invite on a flat with no active household shows "e-mail already registered". The controller maps every conflict on a unit invite to that message.

## Ambiguities

- A household invite creates an account without manager approval; taken as intended.
- A rejected applicant learns the result only from the manager; the screen says so.

## Screenshots

![J-RES-06-1.jpg](screens/J-RES-06-1.jpg)
![J-RES-06-2.jpg](screens/J-RES-06-2.jpg)
![J-RES-06-3.jpg](screens/J-RES-06-3.jpg)
