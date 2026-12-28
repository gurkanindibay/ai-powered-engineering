# J-RES-06: Join the site from an invitation link and know what happens while waiting

Build 16f3ac15, preset F8_CAPITAL, persona new applicants, owner A-1 and site manager for invite and approval, 375x812 (manager 1280x800).

## Goal

Join the site from an invitation link and know what happens while waiting for approval.

## Steps

1. Owner: "Malik Sakin Davet" (validity 04.01.2027), open the household link as a new person, choose "Eşi", submit empty, register: account created at once with a one-time password.
2. Manager: "Davet Linki" for the site.
3. Applicant: empty submit, fill, submit: "Başvurunuz Alındı", "Onay Bekliyor".
4. Manager rejects with a reason; applicant applies again (A-7, tenant); manager approves after the move-in preview ("Taşınma Tarihi 19.11.2026").

Clicks: about 10 for the applicant.

## Result

Completed. Rejection and reason stored (pending_registrations #1), approval creates the account. On the manager's "Davet Linki" the dialog shows the link and, at the same time, a red error "Davet bağlantısı alınamadı." although GET /api/v1/registration/invite-link returned 200.

Execution score: **100/100** (goal 40, no money involved 30, ledger 15, errors 15). Experience score: **79/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Invite tile on the owner's home. |
| efficiency | 4 | Short forms. |
| form_and_error_prevention | 5 | Inline validation; approval previews who lives in the flat (J-RES-06-3). |
| money_readability | 4 | No money on these screens. |
| feedback_and_states | 3 | False error banner over the manager's invite link (J-RES-06-1); waiting screen is clear (J-RES-06-2). |
| copy_and_language | 5 | Dates are dd.MM.yyyy. |
| accessibility_and_layout | 4 | Fits at 375px. |

## Against the previous run

Fixed: move-in date and link validity are dd.MM.yyyy (T3-09). New: false error on the manager's site invitation.

## Findings

New (Medium): manager "Davet Linki" shows "Davet bağlantısı alınamadı." although the link was created.

## Ambiguities

- A household invite creates an account without manager approval; treated as intended.
- A rejected applicant learns the result only from the manager; the screen says so.

## Screenshots

![J-RES-06-1.jpg](screens/J-RES-06-1.jpg)
![J-RES-06-2.jpg](screens/J-RES-06-2.jpg)
![J-RES-06-3.jpg](screens/J-RES-06-3.jpg)
