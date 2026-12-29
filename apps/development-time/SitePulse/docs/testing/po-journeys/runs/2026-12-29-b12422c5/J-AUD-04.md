# J-AUD-04: Open the closing pack and see only my assigned site

Build `b12422c5`, preset `F10_GOVERNANCE` (sites Begonya, Kardelen) plus an `F7` site with a closed Eylül in the same database, role AUDITOR, 1280x800.

## Steps (1 click to the PDF)
Download Ekim's pack from the list; open the F7 site's closed month by URL; call the API for that month and set a foreign `X-Site-Id` with the auditor's token.

## Result
The PDF holds "Begonya Sitesi" only, totals ₺9.750,00 / ₺0,00 / ₺9.750,00 and mutabakat farkı ₺0,00, equal to the screen, flats D:1 to D:7 in order. `/auditor/periods/7` returns home with "Bu dönem bulunamadı." ([1](screens/J-AUD-04-1.jpg)). The foreign period's summary, collection, pack and snapshots return 404; a foreign `X-Site-Id` is ignored (own site's periods returned).

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | PDF button on every closed month |
| efficiency | 5 | One click |
| form_and_error_prevention | 4 | Nothing to mistype |
| money_readability | 4 | Pack totals clear and reconciled |
| feedback_and_states | 4 | Clear message for the foreign link |
| copy_and_language | 4 | A zero mutabakat farkı is still followed by the note explaining differences |
| accessibility_and_layout | 3 | Icon-only PDF button |

**Experience 79/100. Quadrant: Ship-ready.**

## Previous findings
- None open for this journey.

## Findings
- None new.

## Ambiguities
- The frozen v1 pack prints findings raised after the close although its footer says later activity is excluded.
