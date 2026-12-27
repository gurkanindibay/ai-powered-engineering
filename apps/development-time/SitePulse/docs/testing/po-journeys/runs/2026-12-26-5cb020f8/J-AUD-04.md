# J-AUD-04: Open the closing pack and see only my assigned site

Build `5cb020f8`, preset `F10_GOVERNANCE` (sites Begonya, Kardelen) plus an `F7` site with a closed
Eylül in the same database, role AUDITOR, 1280x800.

## Steps (1 click to the PDF)
Download Ekim's pack from the list; open the other site's closed month by URL; call the API for the
other sites with the auditor's token.

## Result
PDF holds "Begonya Sitesi" only, totals ₺9.750,00 / ₺0,00 / ₺9.750,00 equal to the snapshot.
`/auditor/periods/7` returns home with "Bu dönem bulunamadı." Other sites' periods, packs,
snapshots, summary, fiscal years and receipts all return 404; a foreign `X-Site-Id` header is
ignored. Ledger health GREEN.

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | PDF button on every closed month |
| efficiency | 5 | one click |
| form_and_error_prevention | 4 | nothing to mistype |
| money_readability | 4 | pack totals clear and reconciled |
| feedback_and_states | 4 | clear message for the foreign link (screens/J-AUD-04-1.jpg) |
| copy_and_language | 4 | manager shown by name, not e-mail |
| accessibility_and_layout | 3 | icon-only PDF button, labelled only for assistive tech and hover |

**Experience 79/100. Quadrant: Ship-ready.**

## Previous run
Fixed: #1746 (message on the foreign link), e-mail in the pack header (#1721).

## Findings
None new.

## Ambiguities
- The frozen v1 pack prints findings raised after the close although its footer says later activity
  is excluded.
