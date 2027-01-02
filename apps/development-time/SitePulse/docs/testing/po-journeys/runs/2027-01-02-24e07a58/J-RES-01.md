# J-RES-01: understand and pay a balance

Build `24e07a58`, F5, Chromium, mobile 375×812. Ayşe's seeded A-1 was paid (₺0), so Selin's A-2 was used for the payment portion, consistent with the prior run.

Selin saw ₺3.122,50 due: ₺3.000 principal plus ₺122,50 late fee across October and November. In the provider sandbox a declined 3-D Secure attempt reported failure and the balance remained; a separate approved attempt produced receipt TAH-2026-000010, showed ₺0 remaining and persisted after reload. The sandbox success page exposed raw `CAPTURED`; filed [#2321](https://github.com/gurkanindibay/ai-powered-engineering/issues/2321). Five automated ledger checks passed; seven manual checks not run.

Execution 85/100: goal 40, observed amounts 30, automated ledger checks 15, console/network not independently reviewed 0. Experience 71/100: language 3 (sandbox enum), other dimensions 4. Actual payment providers and receipt PDF were not tested.

## Ambiguity
The catalogue names Ayşe but F5 gives her no balance; used Selin to exercise payment. The F5 current-month manifest amount for A-2 is ₺1.522,50; the screen includes an older ₺1.600 debt too.
