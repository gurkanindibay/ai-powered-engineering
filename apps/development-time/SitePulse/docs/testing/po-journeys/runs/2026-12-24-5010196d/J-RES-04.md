# J-RES-04: As a tenant, see only what I am responsible for

Build 5010196d, preset F5 (dues, clock 01.12.2026) and F8_CAPITAL (owner capital share), persona Selin Demir (tenant, A-2), viewports 375x812.

## Goal

As a tenant, see only what I am responsible for, not the owner's share.

## Steps

1. Sign in: ₺4.682,50 (3 months, 52 days late).
2. Open Hesap Ekstresi: tenant liabilities only.
3. Open Dairem and Dekontlar.
4. Seed F8_CAPITAL, sign in as the tenant: capital project marked 'Kat Maliki Sorumluluğunda', no amounts.
5. Check home and statement totals: ₺3.122,50 (owner installment ₺5.000,00 excluded).

Clicks (approximate, includes sign-in): 2 from sign-in to the statement

## Result

Completed unaided. 1.630,00 + 1.552,50 + 1.500,00 = 4.682,50; on F8_CAPITAL 1.600,00 + 1.522,50 = 3.122,50. Owner capital debt is not shown. Verified fixed: #1665 (tenant no longer sees the owner's debt), #1463.

Execution score: **100/100** (goal 40, amounts 30, ledger 15, errors 15). Experience score: **79/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Debt on the first screen. |
| efficiency | 5 | No extra steps. |
| form_and_error_prevention | 4 | Nothing destructive; household management is hidden with a reason. |
| money_readability | 4 | Aging boxes add up to principal only (finding 1). |
| feedback_and_states | 4 | Clear states. |
| copy_and_language | 3 | 'AÇIK' on a not-yet-due month; 'Demirbaş' and '%5 KMK' jargon (J-RES-04-1). |
| accessibility_and_layout | 4 | Readable at 375px. |

## Findings

- Low: aging buckets exclude the late fee; tenant sees the owner's name in payer names (#1759).
- Verified fixed: #1665.

## Suggestions

- Say who pays on the capital card, and that no action is needed from the tenant.

## Ambiguities

- Whether a tenant may see and tick the owner's name in payment matching preferences.
- The capital guidance says the tenant may deduct a payment from rent although the tenant has no pay action.

## Screenshots

![J-RES-04-1.jpg](screens/J-RES-04-1.jpg)
![J-RES-04-2.jpg](screens/J-RES-04-2.jpg)
![J-RES-04-3.jpg](screens/J-RES-04-3.jpg)
