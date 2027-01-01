# J-AUD-04: Open the closing pack and see only my assigned site

Build `0f52fa11`, preset `F10_GOVERNANCE` (sites Begonya, Kardelen) plus an `F7` site with a closed Eylül in the same database, role AUDITOR, 1280x800.

**Goal:** open the closing pack and see only my assigned site.

## Steps
Download Ekim's pack from the list ([1](screens/J-AUD-04-1.jpg)); open the F7 site's closed month by URL ([2](screens/J-AUD-04-2.jpg)); call the API for that month and set a foreign `X-Site-Id` with the auditor's token.

**Result:** goal reached in one click. The PDF holds "Begonya Sitesi" only, totals ₺9.750,00 / ₺0,00 / ₺9.750,00, mutabakat farkı ₺0,00 with no explanatory note, flats D:1 to D:7 in order. `/auditor/periods/8` returns home with "Bu dönem bulunamadı.". The foreign period's summary, collection, pack and snapshots return 404; a foreign `X-Site-Id` is ignored.

## Scores
Execution **100** (goal 40; numbers 30; ledger 15; no unexpected errors 15: the 404s were deliberate).
Experience **93**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Labelled PDF button on every closed month |
| efficiency | 5 | One click |
| form_and_error_prevention | 4 | Nothing to mistype; a wrong link is refused |
| money_readability | 5 | Pack totals clear and reconciled with flats and mizan |
| feedback_and_states | 5 | Toast names the downloaded file; clear message for the foreign link |
| copy_and_language | 4 | The list writes "Tahsil:" and the pack "Tahsilat" for the same figure |
| accessibility_and_layout | 5 | Buttons are labelled "Kapanış paketi (PDF)" |

## What would make each score a 5
- form_and_error_prevention (4): Say on the refusal that the link belongs to a site you are not assigned to.
- copy_and_language (4): Use one word on list and pack.

## Previous findings
- #2226 UX5-6 (zero mutabakat farkı followed by the note): **fixed**. Ekim's pack shows "Mutabakat farkı ₺0,00" with no note; Eylül's (-₺487,48) still explains.
- #2227 UX6-4 (icon-only PDF button): **fixed**. The button reads "Kapanış paketi (PDF)".

## Findings
- None new.

## Ambiguities
- The frozen v1 pack prints findings raised after the close although its footer says later activity is excluded.
