# G-APPR-03: delay-fee waiver and principal write-off

Build 744e6567, preset F9, 1280x800.

**Verdict: write-off works; delay-fee waiver works only after the daily late-fee job has written the fee.** Execution 65/100, experience 29/100 (Rework).

## Steps and results
| Path | Result |
|---|---|
| Manager files a waiver on a site with an accountant | Refused with a message about closing periods (#1846) |
| Accountant files a waiver | Blocked: asks for an internal debt reference (#1848) |
| Manager (no accountant) files a waiver for ₺33,75 | Refused, ₺0,00 outstanding (#1849) |
| Manager 1 files two write-offs; own approval | Refused: "Talebi gönderen kişiden farklı bir yönetici onay vermelidir." |
| Manager 2 approves ₺500 and rejects ₺1.500 | Works. Unpaid principal ₺9.750 to ₺9.250; 689 debit ₺500; trial balance balanced |

| After a scheduler run (clock tick): manager 1 files waivers of ₺33,75 and ₺22,50, manager 2 approves the first and rejects the second | Works; A Blok D:6 shows ₺2.250,00 with no late fee |

Setup: the accountant was removed through the professionals screen before the manager path.

## Scores
Execution: goal 20 (waiver needed the scheduler), numbers 30, ledger 15, console 0.
Experience (1-5): findability 2, efficiency 3, form 1, money_readability 2, feedback 2, copy 2, layout 3.

## Findings
#1846, #1848, #1849, #1851.

## Ambiguities
- Who files a waiver when an accountant is assigned: assumed the accountant (the server says so).

![Refusal message for the manager](screens/G-APPR-03-1.jpg)
![Approval cards without flat or person](screens/G-APPR-03-2.jpg)
![Waiver of the shown fee refused](screens/G-APPR-03-3.jpg)
