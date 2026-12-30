# J-RES-06: Join the site from an invitation link and know what happens while waiting

Build abfdfb10, preset F8_CAPITAL, persona new applicants; owner A-1/A-7 and site manager for invite and approval, 375x812 (manager 1280x800).

## Goal

Join the site from an invitation link and know what happens while waiting for approval.

## Steps

1. Owner: "Malik Sakin Davet" while the home shows D:7 (empty flat); open the household link as a new person, submit empty, choose "Eşi", submit: "Bu dairede aktif bir hane bulunmuyor. Site yöneticinizle iletişime geçin." (J-RES-06-1).
2. Owner switches to D:1, new invite, same data: account created with a one-time password.
3. Manager: "Davet Linki" for the site, opened twice.
4. Applicant (Ece Yıldız, tenant, A-7): empty submit, fill, submit: "Başvurunuz Alındı", "Onay Bekliyor".
5. Manager rejects with a reason; applicant applies again; manager approves after the move-in preview ("Taşınma Tarihi 19.11.2026").
6. Extra, by tester slip: one application sent with the role "Kat Maliki" for an owned flat was shown to the manager as not approvable ("Malik değişikliği Mülk Devri ile yapılır"), with only "Reddet"; a repeat while it was pending said "Bu daire için başvurunuz zaten onay bekliyor".

## Result

Completed. Rejection and reason are stored, approval creates the account. The empty-flat household link now gives the true reason.

Execution score: **100/100**. Experience score: **82/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Invite tile is below the fold for an owner with a capital debt. |
| efficiency | 4 | Short forms. |
| form_and_error_prevention | 4 | Inline validation (J-RES-06-2); an invite is still offered for a flat that cannot accept it. |
| money_readability | 4 | No money on these screens. |
| feedback_and_states | 5 | True failure reason (J-RES-06-1); waiting screen says who gives the answer (J-RES-06-3). |
| copy_and_language | 4 | Dates are dd.MM.yyyy. |
| accessibility_and_layout | 4 | Fits at 375px. |

## Against the previous run

Fixed: the household link on an empty flat no longer claims the e-mail already has an account (#2177 F1-1).

## Findings

None.

## Ambiguities

- A household invite creates an account without manager approval; taken as intended.
- A rejected applicant learns the result only from the manager; the screen says so.
- Offering the household invite for an empty flat is accepted, because the refusal now states the reason (the issue allowed either).

## Screenshots

![J-RES-06-1.jpg](screens/J-RES-06-1.jpg)
![J-RES-06-2.jpg](screens/J-RES-06-2.jpg)
![J-RES-06-3.jpg](screens/J-RES-06-3.jpg)
