# G-APPR-04: payment plan

Build 744e6567, preset F9, 1280x800.

**Verdict: defect (no second-person approval exists).** Execution 40/100, experience 21/100 (Rework).

## Steps and results
- Manager 1 opens Yaşlandırma > A Blok D:4 > "Taksit planı" (3 x ₺500,00, total ₺1.500,00, matches the debt).
- The approver is a free-text user ID (#1802). The ID was taken from the database as setup.
- The plan is "Aktif" at once and reads "İkinci kişi onayı tamamlandı (dört göz)" naming manager 2, who did nothing (verified signed in as manager 2). No approve, reject or cancel action exists.
- Requester naming self was not tried on screen: the server refuses it (code review only).

## Scores
Execution: goal 0, numbers 30, ledger 10, console 0 (total 40).
Experience (1-5): findability 3, efficiency 2, form 1, money_readability 4, feedback 2, copy 1, layout 3.

## Findings
#1853 (Critical), #1802 (open, still reproduces).

![Plan shown as four-eyes approved](screens/G-APPR-04-1.jpg)
![Approver typed as a user ID](screens/G-APPR-04-2.jpg)
