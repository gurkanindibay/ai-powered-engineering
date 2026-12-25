# G-APPR-01: expense invoice above and below the manager limit

Build 744e6567, preset F9 (second manager; auditor and accountant invited as setup through the API), 1280x800.

**Verdict: works, with one separation-of-duties defect.** Execution 90/100, experience 57/100 (Works but painful).

## Steps and results
- Limit set to 1000; vendor and invoices F-001 (6000), F-002 (3000), F-003 (500), F-004 (400) recorded by manager 1.
- Requester approving own invoice: refused with a clear message (but the button is offered).
- F-001: manager 2 signs, auditor signs, "Onaylandı". Ledger 320 credit and 770.05 debit of 6000,00, trial balance balanced.
- F-002: auditor rejects with a reason. F-003: the recorder rejects own invoice. No ledger posting for rejected ones.
- F-004 (below limit): the auditor alone approves it and it is booked.

## How the approver finds it
The auditor lands on the finance desk and sees the pending invoice at once. The second manager's home has no count or card for it; he must know to open Finans Masası > Giderler.

## Scores
Execution: goal 40, numbers 30, ledger 15, console 5 (expected 403; 409 on a repeated approval).
Experience (1-5): findability 3, efficiency 4, form_and_error_prevention 2 (ISO dates, b2 repeat approval), money_readability 4, feedback_and_states 2, copy_and_language 4, accessibility_and_layout 4.

## Findings
- #1830 auditor alone approves below the limit
- #1831 card does not show signatures or rejection reason
- #1832 date and required-field handling

## Ambiguities
- May the recorder reject (withdraw) their own pending invoice? Treated as acceptable.
- Whether an auditor should ever sign below the limit: judged no.

![Self-approval refused](screens/G-APPR-01-1.jpg)
![Card unchanged after the second manager signed](screens/G-APPR-01-2.jpg)
