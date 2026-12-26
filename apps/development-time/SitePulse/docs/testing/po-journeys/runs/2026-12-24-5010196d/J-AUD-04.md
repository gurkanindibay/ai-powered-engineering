# J-AUD-04: Open the closing pack and see only my assigned site

Build `5010196d`, preset `F10_GOVERNANCE` (sites Begonya and Kardelen) plus an `F7` site with a
closed Eylül in the same database, role AUDITOR, 1280x800 and 375x812.

## Steps (1 click to the PDF)
Download Ekim's pack from the list; open another site's closed month by URL; call the API for the
other sites with the auditor's token.

## Result
PDF downloaded with site, month, totals (₺9.750,00 / ₺0,00 / ₺9.750,00, equal to the snapshot) and
"Begonya Sitesi" only. `?site_id=2`, `?site_id=3`, the other site's pack, summary, snapshots and
fiscal years all return 404; a foreign `X-Site-Id` header is ignored. Ledger health GREEN.

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | PDF button on every closed month |
| efficiency | 5 | one click |
| form_and_error_prevention | 4 | nothing to mistype |
| money_readability | 4 | pack totals clear; late fee gap is #1721 |
| feedback_and_states | 3 | unavailable month link gives no message (screens/J-AUD-04-2.jpg, #1746) |
| copy_and_language | 4 | e-mail instead of name in the pack header (#1721) |
| accessibility_and_layout | 4 | icon-only PDF button, labelled on hover (screens/J-AUD-04-1.jpg) |

**Experience 79/100. Quadrant: Ship-ready.**

![mobile download](screens/J-AUD-04-1.jpg)
![foreign link](screens/J-AUD-04-2.jpg)

## Earlier findings
Fixed: #1577, #1605 (site name shown), #1617, #1674 (no raw codes or row ids in the pack).

## Findings and suggestions
- #1746 (Low, fact) silent redirect and two file names.
- Suggestion: label the list button "Paket (PDF)" instead of an icon alone.

## Ambiguities
- Whether the pack should be re-generated when a finding is raised after the close (it is frozen at
  v1, yet prints findings).
