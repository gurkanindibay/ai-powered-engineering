# J-RES-06: Join the site from an invitation link and know what happens while waiting

Build 0f52fa11, preset F8_CAPITAL, persona new applicants; owner A-1/A-7 and site manager for invite and approval, 375x812 (manager 1280x800).

## Goal

Join the site from an invitation link and know what happens while waiting for approval.

## Steps

1. Owner: choose D:7 (empty flat), "Malik Sakin Davet"; open the household link as a new person, submit empty, choose "Eşi", submit: "Bu dairede aktif bir hane bulunmuyor. Site yöneticinizle iletişime geçin." (J-RES-06-1).
2. Owner D:1, new invite, same data: account created with a one-time password.
3. Manager: "Davet Linki" opened twice gives the same link.
4. Applicant (Ece Yıldız, tenant, A-7): empty submit, fill, submit: "Başvurunuz Alındı", "Onay Bekliyor".
5. Manager: home shows "1 başvuru onay bekliyor"; reject with a reason; applicant applies again; manager approves after the move-in preview ("Taşınma Tarihi 19.11.2026").

## Result

Completed. Rejection with reason and approval both work; the approval dialog shows a one-time password and says it was not sent by SMS or e-mail.

Execution score: **100/100**. Experience score: **86/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | "Malik Sakin Davet" is below the fold for an owner with a capital debt. |
| efficiency | 4 | The owner must scroll to the tile; the applicant types block, flat, name, e-mail and phone even though the household link knows the flat only for household invites. |
| form_and_error_prevention | 4 | Inline validation appears on submit (J-RES-06-2) but the messages stay after the fields are filled; an invite is still offered for a flat that cannot accept it. |
| money_readability | 5 | No money on these screens. |
| feedback_and_states | 5 | True failure reason (J-RES-06-1); waiting screen says who gives the answer (J-RES-06-3). |
| copy_and_language | 5 | Plain Turkish. |
| accessibility_and_layout | 4 | The single-choice "İkamet Rolü" buttons are exposed as checkboxes. |

## What would make each score a 5

- findability (4): Show "Malik Sakin Davet" above the fold on the owner home (or in the Dairem tab next to the household list).
- efficiency (4): Pre-fill block and flat from the link wherever possible and let the owner reach the invite without scrolling.
- form_and_error_prevention (4): Clear each inline error as soon as the field becomes valid, and do not offer the household invite for a flat with no household.
- accessibility_and_layout (4): Expose "İkamet Rolü" as a radio group.

## Against the previous run

No regression.

## Findings

- Low (fact): on both public registration forms the inline errors ("... gerekli.") stay under fields that have since been filled, until the next submit.
- Low (fact): the single-choice role selector on the public registration form is exposed as two checkboxes (same class as #2227 UX6-2, which was about the fault report).

## Ambiguities

- A household invite creates an account without manager approval; taken as intended.
- A rejected applicant learns the result only from the manager; the screen says so.
- Offering the household invite for an empty flat is accepted, because the refusal states the reason.

## Screenshots

![J-RES-06-1.jpg](screens/J-RES-06-1.jpg)
![J-RES-06-2.jpg](screens/J-RES-06-2.jpg)
![J-RES-06-3.jpg](screens/J-RES-06-3.jpg)
