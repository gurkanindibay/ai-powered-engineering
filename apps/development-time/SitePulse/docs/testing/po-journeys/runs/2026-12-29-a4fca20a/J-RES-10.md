# J-RES-10: Privacy: confirm I cannot see neighbours' names, balances or contact details

Build a4fca20a, preset F8_CAPITAL, persona Selin Demir (tenant, A-2), 375x812.

## Goal

Confirm I cannot see neighbours' names, balances or contact details.

## Steps

1. Type manager, accountant, auditor, admin, SaaS and finance routes: all return to the resident home.
2. Request every GET route of the API with the tenant token (ids 1, 3, 5 for path parameters).
3. Fault report (empty then valid), announcements, Hesap Ekstresi > Gizlilik ve izinler.
4. Check as manager that the report arrives.

## Result

Screens show no neighbour data and other flats' statements, receipts and criteria are refused. But `GET /api/v1/capital-projects/1/unit-shares` answers 200 to the tenant with every flat's owner name, share, accrued, paid and remaining debt (for example "Burak Şahin", D:3, remaining 15000.00). The goal is not met. The fault report is TLP-1; the manager sees it as "A Blok D:2".

Execution score: **60/100**. Experience score: **75/100**. Quadrant: **Looks fine but broken**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Privacy settings are at the bottom of the statement. |
| efficiency | 4 | One extra screen. |
| form_and_error_prevention | 4 | "Açıklama en az 5 karakter" is told only after sending (J-RES-10-1). |
| money_readability | 4 | Own balance only on screen. |
| feedback_and_states | 4 | Sent report gets a number and status (J-RES-10-2). |
| copy_and_language | 4 | Plain Turkish. |
| accessibility_and_layout | 4 | Single-choice category chips are exposed as checkboxes. |

## Against the previous run

New: the unit-shares API leak was not reported by the previous run (its 34-path probe said no neighbour data).

## Findings

**High (fact):** any resident can read all owners' names and capital debts from `/api/v1/capital-projects/{id}/unit-shares` (route requires only UnitRead).

## Ambiguities

- Execution: the goal is scored 0 because the privacy promise fails at the API, although no screen shows the data.
- The capital projects list also gives residents contractor tax number, IBAN and the site's collected total; treated as site-level information.
- The fault report is stamped with the real clock (29.12.2026), not the simulated 19.11.2026; treated as a test-clock artefact.

## Screenshots

![J-RES-10-1.jpg](screens/J-RES-10-1.jpg)
![J-RES-10-2.jpg](screens/J-RES-10-2.jpg)
![J-RES-10-3.jpg](screens/J-RES-10-3.jpg)
