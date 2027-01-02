# J-RES-05: shared unit and counterpart payments

Build `24e07a58`, F8_CAPITAL, Chromium, mobile and desktop.

In one isolated seed tenant Deniz paid ₺4.797,50 via sandbox. Owner Can's statement showed the three settled months and identified each as paid by the tenant. In a fresh seed Can paid ₺1.600,00 of the tenant's October debt from his statement. Deniz's statement then showed ₺3.197,50 remaining and listed the ₺1.600,00 receipt as paid by the owner. Deniz could open the receipt detail and download a valid PDF, so the earlier tenant-receipt 404 was not reproduced. Five automated ledger checks passed; seven manual checks not run.

Execution 100/100: goal 40, balances 30, automated ledger 15, no unexpected application errors 15 (dev/users 404 is disabled test-only route). Experience 71/100: language 3 for the sandbox's raw status [#2321](https://github.com/gurkanindibay/ai-powered-engineering/issues/2321), other dimensions 4. The two directions used separate fresh seeds; real provider delivery was not tested.

## Ambiguity
The statement identifies the counterpart by role rather than full name; whether a full name should be disclosed remains a privacy/product decision.
