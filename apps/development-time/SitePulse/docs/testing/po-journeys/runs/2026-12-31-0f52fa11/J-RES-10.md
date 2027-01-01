# J-RES-10: Privacy: confirm I cannot see neighbours' names, balances or contact details

Build 0f52fa11, preset F8_CAPITAL, persona Selin Demir (tenant, A-2), 375x812.

## Goal

Confirm I cannot see neighbours' names, balances or contact details.

## Steps

1. Type manager, accountant, auditor, admin, SaaS, finance, dues, expenses and residents routes: all return to the resident home.
2. Call every GET route of the API with the tenant token (169 routes, path ids 1, 2, 3, 5; 352 requests) and search the answers for other residents' names and e-mails.
3. GET capital projects (list, detail) and unit-shares as Selin, Deniz, Ayşe, Can, Ahmet and the manager.
4. Fault report (empty, too short, valid) (J-RES-10-1, J-RES-10-2), announcements, Hesap Ekstresi > Gizlilik ve izinler (J-RES-10-3).
5. Check as manager that the report arrives, and that another flat's statement, reports and dashboard are refused.

## Result

Completed unaided. No screen or probed GET route gave the tenant a neighbour's name, balance or contact detail (the only name match is an example in the public OpenAPI document). unit-shares answers 403 to every resident persona and 200 to the manager; no resident persona receives the contractor tax number or IBAN. The report is TLP-1 and the manager sees it for "A Blok D:2"; another flat's statement, reports and dashboard answer 404.

Execution score: **100/100**. Experience score: **89/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Privacy is reached only through Hesap Ekstresi; neither home nor Profile names it. |
| efficiency | 4 | Talep tile needs a scroll; privacy is two screens from home. |
| form_and_error_prevention | 5 | The 5-character minimum is shown under the field before sending; categories are single choice (J-RES-10-1). |
| money_readability | 5 | Only own balance on screen. |
| feedback_and_states | 5 | Sent report gets a number and status (J-RES-10-2). |
| copy_and_language | 5 | Plain Turkish. |
| accessibility_and_layout | 4 | The "Bildir" badge on the Talep tile covers most of its icon. |

## What would make each score a 5

- findability (4): Add "Gizlilik ve izinler" to the Profile sheet.
- efficiency (4): Offer the fault report and privacy from the first screen without scrolling (action row above the balance card or in Profile).
- accessibility_and_layout (4): Move or remove the "Bildir" badge so the tile icon stays visible.

## Against the previous run

Fixed: the minimum length is told before sending (#2227 UX6-1), categories are radio buttons (UX6-2) and "Gizlilik ve izinler" is at the top of the statement (#2225 UX4-9).

## Findings

None.

## Ambiguities

- The fault report is stamped with the real clock (01.01.2027), not the simulated 19.11.2026; treated as a test-clock artefact.

## Screenshots

![J-RES-10-1.jpg](screens/J-RES-10-1.jpg)
![J-RES-10-2.jpg](screens/J-RES-10-2.jpg)
![J-RES-10-3.jpg](screens/J-RES-10-3.jpg)
