# J-RES-06: Join the site from an invitation link and know what happens while waiting

Build a4fca20a, preset F8_CAPITAL, persona new applicants; owner A-1 and site manager for invite and approval, 375x812 (manager 1280x800).

## Goal

Join the site from an invitation link and know what happens while waiting for approval.

## Steps

1. Owner: "Malik Sakin Davet" (validity 05.01.2027); open the household link as a new person, submit empty, choose "Eşi", register: account created at once with a one-time password.
2. Manager: "Davet Linki" for the site, opened twice.
3. Applicant: empty submit, fill (tenant, A-7), submit: "Başvurunuz Alındı", "Onay Bekliyor".
4. Manager rejects with a reason; applicant applies again; manager approves after the move-in preview ("Taşınma Tarihi 19.11.2026").

## Result

Completed. Rejection and reason stored (request 1 REJECTED), approval creates the account. The manager's invite dialog opens with the link only, no error toast, on both openings.

Execution score: **100/100**. Experience score: **82/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Invite tile on the owner's home, below the fold for an owner with a capital debt. |
| efficiency | 4 | Short forms. |
| form_and_error_prevention | 5 | Inline validation; approval previews who lives in the flat (J-RES-06-3 shows the validation). |
| money_readability | 4 | No money on these screens. |
| feedback_and_states | 4 | Waiting screen says who gives the answer (J-RES-06-2); invite dialog is clean (J-RES-06-1). |
| copy_and_language | 5 | Dates are dd.MM.yyyy. |
| accessibility_and_layout | 4 | Fits at 375px. |

## Against the previous run

Fixed: the false "Davet bağlantısı alınamadı." toast is gone (D1-1, #2085).

## Findings

None.

## Ambiguities

- A household invite creates an account without manager approval; taken as intended.
- A rejected applicant learns the result only from the manager; the screen says so.

## Screenshots

![J-RES-06-1.jpg](screens/J-RES-06-1.jpg)
![J-RES-06-2.jpg](screens/J-RES-06-2.jpg)
![J-RES-06-3.jpg](screens/J-RES-06-3.jpg)
