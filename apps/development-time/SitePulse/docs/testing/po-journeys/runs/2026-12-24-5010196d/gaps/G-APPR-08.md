# G-APPR-08: resident asks to move an advance (virman), manager decides

Build 744e6567, preset F5, resident at 375x812, manager at 1280x800.

**Verdict: defect.** Execution 30/100, experience 25/100 (Rework).

## Steps and results
- Resident sends "Virman talebi" for ₺1.250,00, then a second identical one; both are accepted.
- Manager rejects one (works, no reason asked). Approving the other fails: "Mahsup edilecek açık borç bulunamadı".
- Money: nothing moved; advance still ₺1.250,00.
- The requester cannot approve: residents have no decide screen.

## Scores
Execution: goal 0, numbers 30, ledger 0 (no effect to check), console 0.
Experience (1-5): findability 4, efficiency 3, form 1, money_readability 3, feedback 1, copy 2, layout 3.

## Findings
#1861. Approving a virman that has a debt to offset was not exercised: no preset has such a debtor pair.

![Two identical requests](screens/G-APPR-08-1.jpg)
![Resident offered the transfer](screens/G-APPR-08-2.jpg)
