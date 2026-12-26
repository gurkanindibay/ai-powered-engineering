# G-APPR-07: accrual correction (credit memo)

Build 744e6567, preset F9, 1280x800.

**Verdict: works.** Execution 95/100, experience 68/100 (Works but painful).

## Steps and results
- Manager 1 files credit memos ₺200 (A Blok D:4) and ₺300 (A Blok D:3).
- Own approval refused after a confirmation dialog.
- Manager 2 approves ₺200 (confirmation) and rejects ₺300 (reason required).
- Money: D:4 debt ₺1.500,00 to ₺1.300,00; D:3 unchanged ₺1.500,00 (checked in the database; cards show "Onaylandı"/"Reddedildi" with the decider).

- Payment reassignment (CR-5) has an API but no screen: not testable (#1860).

## Scores
Execution: goal 40, numbers 30, ledger 15, console 10 (expected 403).
Experience (1-5): findability 3, efficiency 4, form 4, money_readability 4, feedback 4, copy 3, layout 4.

## Findings
#1859 (internal flat id, own-request buttons); #1722 (open) on the tags. Nothing on the home screen says a correction is waiting.

![Request card with internal flat id](screens/G-APPR-07-1.jpg)
