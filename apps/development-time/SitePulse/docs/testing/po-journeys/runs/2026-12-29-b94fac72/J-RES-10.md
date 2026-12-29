# J-RES-10: Privacy: confirm I cannot see neighbours' names, balances or contact details

Build b94fac72, preset F8_CAPITAL, persona Selin Demir (tenant, A-2), 375x812.

## Goal

Confirm I cannot see neighbours' names, balances or contact details.

## Steps

1. Type manager, accountant, auditor, admin, SaaS and finance routes: all return to the resident home.
2. Request every GET route of the API with the tenant token (ids 1, 2, 3, 5 for path parameters).
3. GET capital-projects unit-shares as Selin, Deniz, Ayşe, Can, Ahmet and the manager.
4. Fault report (empty then valid), announcements, Hesap Ekstresi > Gizlilik ve izinler.
5. Check as manager that the report arrives.

## Result

Completed unaided. No screen or probed GET route gave the tenant a neighbour's name, balance or contact detail. unit-shares now answers 403 to every resident persona and 200 with all seven shares to the manager. The fault report is TLP-1; the manager sees it as "A Blok D:2 · Aydınlatma".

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

Fixed: the unit-shares leak (A1-1, #2108). Execution rises from 60 to 100.

## Findings

None.

## Ambiguities

- The capital projects list still gives residents contractor tax number, IBAN and the site's collected total; treated as site-level information, as before.
- The fault report is stamped with the real clock (29.12.2026), not the simulated 19.11.2026; treated as a test-clock artefact.

## Screenshots

![J-RES-10-1.jpg](screens/J-RES-10-1.jpg)
![J-RES-10-2.jpg](screens/J-RES-10-2.jpg)
![J-RES-10-3.jpg](screens/J-RES-10-3.jpg)
