# Gap run: paths the retest did not cover (2026-12-25)

Build `744e6567`, four Claude Sonnet testers, testing only. These are coverage runs, so they do not change the 64/100 grade of [the retest](../SUMMARY.md).

43 issues filed, 42 distinct (#1845 repeats #1840): 5 critical, 16 high, 18 medium, 3 low; 30 bugs and 12 UX improvements. One more, [#1864](https://github.com/gurkanindibay/ai-powered-engineering/issues/1864), comes from reading the code and is described below.

## Critical

| Issue | What happens |
| --- | --- |
| [#1836](https://github.com/gurkanindibay/ai-powered-engineering/issues/1836) | A comma-separated CSV with quoted values posts ₺1.500,00 as ₺18,11 (read from the date) and issues real receipts |
| [#1835](https://github.com/gurkanindibay/ai-powered-engineering/issues/1835) | An MT940 payment without a bank reference is refused as a duplicate of an earlier one, with no override |
| [#1824](https://github.com/gurkanindibay/ai-powered-engineering/issues/1824) | Manual bank assignment shows success when the server refuses the approval |
| [#1837](https://github.com/gurkanindibay/ai-powered-engineering/issues/1837) | Deleting one flat also hides another flat and its ₺4.797,50 debt from the manager |
| [#1853](https://github.com/gurkanindibay/ai-powered-engineering/issues/1853) | A payment plan is active at once and recorded as approved by a second manager who never saw it |

## Please check first

[#1864](https://github.com/gurkanindibay/ai-powered-engineering/issues/1864): by the code, automatic dues accrual and the collections workers are enabled only when `SITEPULSE_E2E=true`, and their timers only start when it is not. No production-mode run was made.

## Bank imports: [G-BANK-01 to 08](.)

Only the semicolon CSV and the webhook delivery rules behaved. Quoted CSV, MT940 without references, pasted text, unreadable lines, Windows-1254 and a 5.000-line file all failed ([#1836](https://github.com/gurkanindibay/ai-powered-engineering/issues/1836), [#1835](https://github.com/gurkanindibay/ai-powered-engineering/issues/1835), [#1847](https://github.com/gurkanindibay/ai-powered-engineering/issues/1847), [#1838](https://github.com/gurkanindibay/ai-powered-engineering/issues/1838), [#1850](https://github.com/gurkanindibay/ai-powered-engineering/issues/1850)).

## Second-person approvals: [G-APPR-01 to 09](.)

| Path | Result |
| --- | --- |
| Expense invoice, month reopen, credit memo, debt dispute | Work, with defects ([#1830](https://github.com/gurkanindibay/ai-powered-engineering/issues/1830), [#1839](https://github.com/gurkanindibay/ai-powered-engineering/issues/1839), [#1859](https://github.com/gurkanindibay/ai-powered-engineering/issues/1859), [#1862](https://github.com/gurkanindibay/ai-powered-engineering/issues/1862)) |
| Delay-fee waiver, principal write-off | Write-off works; waiver only after the late-fee job; the accountant can file neither ([#1848](https://github.com/gurkanindibay/ai-powered-engineering/issues/1848), [#1849](https://github.com/gurkanindibay/ai-powered-engineering/issues/1849)) |
| Seller pays remaining installments | Approve and reject work; a related transfer at sale cannot be saved ([#1857](https://github.com/gurkanindibay/ai-powered-engineering/issues/1857)) |
| Payment plan | No approval step exists ([#1853](https://github.com/gurkanindibay/ai-powered-engineering/issues/1853)) |
| Virman | The app offers a request that can never be approved ([#1861](https://github.com/gurkanindibay/ai-powered-engineering/issues/1861)) |
| Exit advance refund or transfer | Not testable: the queue is blank ([#1794](https://github.com/gurkanindibay/ai-powered-engineering/issues/1794)) |

Self-approval was refused everywhere it could be tried. No home screen shows an approver that something is waiting ([#1863](https://github.com/gurkanindibay/ai-powered-engineering/issues/1863)).

## Phone screens (375x812): [manager](G-PHONE-MGR.md), [accountant](G-PHONE-ACC.md), [auditor](G-PHONE-AUD.md), [SaaS admin](G-PHONE-SAAS.md)

Money breaks in the middle of a number in the trial balance ([#1840](https://github.com/gurkanindibay/ai-powered-engineering/issues/1840)), the new capital project button is off screen ([#1856](https://github.com/gurkanindibay/ai-powered-engineering/issues/1856)), auditor tabs are pushed off screen ([#1854](https://github.com/gurkanindibay/ai-powered-engineering/issues/1854)) and tabs, chips and card buttons are 29 to 34 px high ([#1844](https://github.com/gurkanindibay/ai-powered-engineering/issues/1844)).

## Suggestions

1. Parse bank files strictly: never take an amount from another field, and list every unread line with its reason.
2. Show success only after the server accepts; keep refusals on screen.
3. One "waiting for your approval" card on each approver's home; every approval card names flat, person, amount and effect.
4. Stack rows as cards on phones, and make touch targets 48 px.
5. Make delete and transfer confirmations name exactly what changes.

## Still not tested

- Real e-mail, SMS, Google sign-in, payment providers and a real bank feed (webhooks were signed by script).
- Real phones, soft keyboards, screen readers and other browsers.
- Exit-advance approval, payment reassignment (no screen), budget and heat-share approvals, a virman with a debt to offset, a cut-off MT940 file.
- Some setup used the API or SQL; each report says where.
