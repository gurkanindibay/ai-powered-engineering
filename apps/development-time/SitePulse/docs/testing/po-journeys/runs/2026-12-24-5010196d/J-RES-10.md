# J-RES-10: Privacy: confirm I cannot see neighbours' names, balances or contact details

Build 5010196d, preset F8_CAPITAL, persona Selin Demir (tenant, A-2), viewports 375x812.

## Goal

Privacy: confirm I cannot see neighbours' names, balances or contact details.

## Steps

1. Type manager, accountant, auditor, admin and SaaS routes in the address bar: all return to the resident home.
2. probe 30 API paths with the tenant's token.
3. Open announcements, the fault report form (send one), Hesap Ekstresi > Gizlilik ve izinler.
4. Open Dairem (household list and payment matching).

Clicks (approximate, includes sign-in): about 6

## Result

No neighbour names, balances or contacts found. Other flats' dashboards and statements are 404, household and debtor export 403. Fixed and verified: #1673. The fault report is now listed to the resident under 'Taleplerim'; no manager screen reads it (#1667 still open).

Execution score: **100/100** (goal 40, amounts 30, ledger 15, errors 15; refusals were deliberate probes). Experience score: **71/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Privacy settings are at the bottom of the statement screen. |
| efficiency | 4 | One extra screen to reach privacy settings. |
| form_and_error_prevention | 4 | Toggles are clear. |
| money_readability | 4 | Own balance only. |
| feedback_and_states | 3 | Blocked routes redirect silently with no message. |
| copy_and_language | 4 | Plain Turkish. |
| accessibility_and_layout | 4 | Category chips are exposed as checkboxes though single choice. |

## Findings

- The owner's name is visible to the tenant in payment matching and in /residents/16/matching-criteria (recorded in #1759).
- #1667 (open): managers still cannot read resident fault reports; no screen calls the list endpoint.
- Verified fixed: #1673.

## Suggestions

- Link 'Gizlilik ve izinler' from the profile menu.

## Ambiguities

- Whether a tenant may see the owner's name.

## Screenshots

![J-RES-10-1.jpg](screens/J-RES-10-1.jpg)
![J-RES-10-2.jpg](screens/J-RES-10-2.jpg)
![J-RES-10-3.jpg](screens/J-RES-10-3.jpg)
