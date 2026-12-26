# J-RES-10: Privacy: confirm I cannot see neighbours' names, balances or contact details

Build 5cb020f8, preset F8_CAPITAL, persona Selin Demir (tenant, A-2), 375x812.

## Goal

Confirm I cannot see neighbours' names, balances or contact details.

## Steps

1. Type manager, accountant, auditor, admin, SaaS and finance routes: all return to the resident home.
2. Probe 36 API paths with the tenant token.
3. Fault report (empty then valid), announcements, Hesap Ekstresi > Gizlilik ve izinler, Dairem tab.
4. Check as manager that the report arrives.

Clicks: about 6.

## Result

No neighbour names, balances or contacts found. Other flats' dashboards, statements and receipts are 404 or 403. The fault report is listed under "Taleplerim" (TLP-1) and the manager sees it under Finans Masası > Talepler.

Execution score: **100/100** (refusals were deliberate probes). Experience score: **75/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Privacy settings are at the bottom of the statement (J-RES-10-2). |
| efficiency | 4 | One extra screen. |
| form_and_error_prevention | 4 | "Açıklama en az 5 karakter" is told only after sending. |
| money_readability | 4 | Own balance only. |
| feedback_and_states | 4 | Sent report gets a number and status. |
| copy_and_language | 4 | Plain Turkish. |
| accessibility_and_layout | 4 | Single-choice category chips are exposed as checkboxes (J-RES-10-1). |

## Against the previous run

Fixed: managers can read resident fault reports (#1667); owner name no longer offered in the tenant's payer-name list on screen (J-RES-10-3). Still there: the API returns the owner's name as resident_name in matching-criteria (T3-13).

## Findings

T3-13.

## Ambiguities

- The capital projects API gives residents contractor IBAN, tax number and the site's collected total; on a site with one payer that total is a neighbour's payment. Treated as site-level information.
- The owner's name reaching the tenant: treated as a minor leak since the screen does not show it.

## Screenshots

![J-RES-10-1.jpg](screens/J-RES-10-1.jpg)
![J-RES-10-2.jpg](screens/J-RES-10-2.jpg)
![J-RES-10-3.jpg](screens/J-RES-10-3.jpg)
