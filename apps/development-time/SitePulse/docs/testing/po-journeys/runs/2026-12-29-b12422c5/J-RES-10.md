# J-RES-10: Privacy: confirm I cannot see neighbours' names, balances or contact details

Build b12422c5, preset F8_CAPITAL, persona Selin Demir (tenant, A-2), 375x812.

## Goal

Confirm I cannot see neighbours' names, balances or contact details.

## Steps

1. Type manager, accountant, auditor, admin, SaaS, finance, dues, expenses and residents routes: all return to the resident home.
2. Request every GET route of the API with the tenant token (ids 1, 2, 3, 5 for path parameters).
3. GET capital projects (list and detail) and unit-shares as Selin, Deniz, Ayşe, Can, Ahmet and the manager.
4. Fault report (empty then valid), announcements, Hesap Ekstresi > Gizlilik ve izinler.
5. Check as manager that the report arrives, and that another flat's reports are refused.

## Result

Completed unaided. No screen or probed GET route gave the tenant a neighbour's name, balance or contact detail (the only name match was an example in the public OpenAPI document). unit-shares answers 403 to every resident persona and 200 with seven shares to the manager. Contractor tax number and IBAN are absent from the capital project list and detail for all five residents and present for the manager (#2152); the collected total stays, as the requirement now decides. The fault report is TLP-1; the manager sees it as "A Blok D:2 · Aydınlatma"; another flat's reports answer 404.

Execution score: **100/100**. Experience score: **75/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Privacy settings are at the bottom of the statement. |
| efficiency | 4 | One extra screen. |
| form_and_error_prevention | 4 | "Açıklama en az 5 karakter olmalıdır" is told only after sending (J-RES-10-1). |
| money_readability | 4 | Own balance only on screen. |
| feedback_and_states | 4 | Sent report gets a number and status (J-RES-10-2). |
| copy_and_language | 4 | Plain Turkish. |
| accessibility_and_layout | 4 | Single-choice category chips are exposed as checkboxes. |

## Against the previous run

Fixed: residents no longer receive the contractor's tax number and IBAN (#2152). The unit-shares restriction still holds.

## Findings

None.

## Ambiguities

- The fault report is stamped with the real clock (29.12.2026), not the simulated 19.11.2026; treated as a test-clock artefact.

## Screenshots

![J-RES-10-1.jpg](screens/J-RES-10-1.jpg)
![J-RES-10-2.jpg](screens/J-RES-10-2.jpg)
