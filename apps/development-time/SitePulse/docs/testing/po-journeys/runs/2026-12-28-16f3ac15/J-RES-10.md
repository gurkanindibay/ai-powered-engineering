# J-RES-10: Privacy: confirm I cannot see neighbours' names, balances or contact details

Build 16f3ac15, preset F8_CAPITAL, persona Selin Demir (tenant, A-2), 375x812.

## Goal

Confirm I cannot see neighbours' names, balances or contact details.

## Steps

1. Type manager, accountant, auditor, admin, SaaS and finance routes: all return to the resident home.
2. Probe 34 API paths with the tenant token.
3. Fault report (empty then valid), announcements, Hesap Ekstresi > Gizlilik ve izinler, Dairem tab.
4. Check as manager that the report arrives.

Clicks: about 6.

## Result

No neighbour names, balances or contacts found. Other flats' matching criteria, household, statements and receipts are 404 or 403. matching-criteria returns only "Selin Demir". The fault report is TLP-1; the manager sees it with the flat number under Finans Masası > Talepler.

Execution score: **100/100** (refusals were deliberate probes). Experience score: **75/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Privacy settings are at the bottom of the statement. |
| efficiency | 4 | One extra screen. |
| form_and_error_prevention | 4 | "Açıklama en az 5 karakter" is told only after sending. |
| money_readability | 4 | Own balance only. |
| feedback_and_states | 4 | Sent report gets a number and status (J-RES-10-3). |
| copy_and_language | 4 | Plain Turkish. |
| accessibility_and_layout | 4 | Single-choice category chips are exposed as checkboxes. |

## Against the previous run

Fixed: the tenant's matching-criteria response no longer carries the owner's name (T3-13).

## Findings

None new.

## Ambiguities

- The capital projects API gives residents contractor details and the site's collected total; treated as site-level information.

## Screenshots

![J-RES-10-1.jpg](screens/J-RES-10-1.jpg)
![J-RES-10-2.jpg](screens/J-RES-10-2.jpg)
![J-RES-10-3.jpg](screens/J-RES-10-3.jpg)
