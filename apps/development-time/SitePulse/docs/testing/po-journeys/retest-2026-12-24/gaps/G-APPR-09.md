# G-APPR-09: debt dispute filed by the resident, decided by the manager

Build 744e6567, preset F5, 1280x800.

**Verdict: works.** Execution 85/100, experience 50/100 (Works but painful).

## Steps and results
- Two residents disputed an Eylül debt; the manager accepted one and rejected one, each with a required note.
- Accepting changes no amount (debt #134 stays ₺1.500,00 + ₺175,00).
- Residents have no decide action.
- Test note: in this E2E build the semantics tree merges "İtiraz et" into the row checkbox, so tapping it only toggles the checkbox. The disputes were filed with the semantics overlay hidden, where the button works. A screen reader user may hit the same merge; not verified on a production build, so not filed.

## Scores
Execution: goal 40, numbers 30, ledger 15, console 0 to 5.
Experience (1-5): findability 2, efficiency 3, form 4, money_readability 1, feedback 3, copy 3, layout 4.

## Findings
#1862.

![Decided disputes](screens/G-APPR-09-1.jpg)
