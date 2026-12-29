# Journey run 2026-12-29-b12422c5

All 45 journeys on master `b12422c5`, local stack with test data, six parallel testers. **Overall UX grade 80/100** (previous 81), mean execution 98/100 (previous 99). The scorecard is in the per-journey reports and `run.json`.

**Not ready to ship** while the High findings (groups A to D) are open, whatever the averages say.

## Findings by category
Tracker: #2180.

## A. Books and year end
- #2172 (A1, High): an exit refund is not posted to the books, and cancelling a paid charge rewrites a closed year

## B. Moved-out tenant
- #2173 (B1, High): a moved-out tenant sees no debt at home, cannot pay it, and still sees "Blok D:0"

## C. Dues accrual
- #2174 (C1, High): a month with nothing billed cannot be accrued later, and the preview promises amounts that are not billed

## D. Site manager account
- #2175 (D1, High): changing a manager e-mail fails with 503, malformed e-mails are accepted, and the audit entry hides the change

## E. Previews, figures and reports
- #2176 (E1, Medium): approval preview, auditor totals, correction preview and the year-end PDF show wrong or unreadable figures

## F. Invites and joining
- #2177 (F1, Medium): invite and join forms wrongly say an account already exists

## G. Bank reconciliation screen
- #2178 (G1, Medium): a filter chip is clipped, IBAN text is dropped from pasted lines and re-uploads list rows twice

## H. Turkish text and form messages
- #2179 (H1, Low): raw OWNER code in messages, stale required errors and a vague duplicate-flat message

## Closed issues from the last run
The 10 issues behind #2150 (20 items) were rechecked: 17 items fixed, 3 partly. #2146 item D1-1 continues in #2173, #2148 item F1-1 in #2176 and #2165 in #2172. Some #2166 messages could not be reached on screen.

## How to read this
- A finding was checked against code only where its issue says so; the rest are tester observations on screen.
- Some testers set up state through the API or directly in their own test databases (activation tokens, year status, clock tick); each journey report says where.
- Ambiguities are in [AMBIGUITIES.md](AMBIGUITIES.md).

## Not tested

### By journey
- J-MGR-01: Microsoft-Excel-saved file, activation e-mail, second-site registration, opening balances
- J-MGR-02: WhatsApp hand-off, clipboard content
- J-MGR-03: e-mail delivery
- J-MGR-05: CSV bank format, MT940, bank feed/webhook
- J-MGR-06: PDF downloads, e-mail/WhatsApp, approving the A-5 split
- J-MGR-07: 'Avansı kiracı hesabına aktar' option on an owner-occupied flat was not submitted
- J-MGR-08: D:3 allocation preview at a back-dated 01.11.2026
- J-ACC-05 year-end start without scripted setup (2026 year row inserted as CLOSING in the test DB, auditor password set in DB)

### Across journeys
- Real Google sign-in (test stub only)
- Card 3-D Secure page itself (approved by HTTP)
- ledger_application.rs Turkish note on screen
- Resident virman request submission
- Desktop layout of resident screens
- #2166 virman success message and partial advance offset reconciliation note on screen
- Contacts of a second existing site (stack has one site)
- #2166 F2 messages on screen (not reachable)
- Production scheduler loop
- Bank file upload
- Auditor finding
- KVKK
- Virman success / server refusal and auto-offset note messages
- Cancellation after year end without a state reload
