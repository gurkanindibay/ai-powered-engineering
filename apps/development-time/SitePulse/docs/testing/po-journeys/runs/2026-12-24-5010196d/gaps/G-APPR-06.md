# G-APPR-06: seller pays the remaining capital installments at title transfer

Build 744e6567, preset F8_CAPITAL (second manager added with SQL as setup), 1280x800.

**Verdict: the four-eyes queue works; a related transfer fails and the card is unreadable.** Execution 80/100, experience 46/100 (Rework).

## Steps and results
| Path | Result |
|---|---|
| Sale with "satıcı öder", password step | Sale saved, request pending |
| Same sale: capital responsibility transfer for the billed installment | Not saved, VARCHAR(20) overflow (#1857) |
| Requester approves own request | Refused: "Talebi gönderen kişiden farklı bir yönetici onay vermelidir." |
| Second manager approves (A Blok 4) | Installment 2/3 of ₺5.000,00 billed to the seller |
| Second manager rejects (A Blok 1) | Installment 2/3 billed to the buyer |

The clock was moved forward to accrue installment 2; accrual was done on the capital screen.

## Scores
Execution: goal 40, numbers 30, ledger 0 to 10 (the responsibility transfer is missing), console 0 to 5.
Experience (1-5): findability 2, efficiency 4, form 4, money_readability 1, feedback 2, copy 3, layout 4.

## Findings
#1857 (regression of #1663), #1858.

## Ambiguities
- The sale statement says existing debt, including installment 1/3 (due after the sale date), stays with the seller, but the system then tries to move installments due after the sale to the buyer. Which is intended?

![Approval card with internal flat id](screens/G-APPR-06-1.jpg)
![Installment billing after the decision](screens/G-APPR-06-2.jpg)
