# J-ACC-09: heating allocation

Build `24e07a58`, F5, accountant and manager, Chromium desktop and 375×812.

The accountant could view heating allocations but no creation control was visible. The manager created a ₺7,000 allocation with 70% consumption and an equal fixed share, entering meter readings 1–7. Approval correctly required a resident or owner for vacant A-7; after assigning its existing owner, the manager approved it. The accountant reopened the approved allocation after reload and reauthentication. The seven amounts were ₺475, ₺650, ₺825, ₺1,000, ₺1,175, ₺1,350 and ₺1,525, totaling ₺7,000. Five automated ledger checks passed; seven manual checks were not run. The earlier ownerless-unit charging issue #1795 was not reproduced.

Execution 65/100: goal achieved with manager assistance 20, allocation arithmetic 30, automated ledger 15, console/network not independently reviewed 0. Experience 64/100: the missing accountant creation control required a role handoff and the vacant-unit warning led directly to the needed correction. Ambiguity: whether an accountant is intended to create allocations independently. No English error or raw enum observed.
