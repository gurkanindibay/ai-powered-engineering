# J-AUD-02: Sign the audit report and see that it is recorded

Build `b94fac72`, preset `F2` with 2026 billed, A Blok D:1 (₺7.335,95) and D:2 (₺6.000,00) paid on 27.12.2026 and the year closed by the manager (API setup; the `fiscal_years` row was inserted and set to CLOSING because the start job does not run in e2e mode), role AUDITOR, 1280x800 and 375x812.

## Steps (about 8 clicks)
Mali yıl, "Yıl sonu denetim raporu", İmzala, send without opinion, choose "Onay", summary, İmzayı gönder, confirm, download the PDF.

## Result
Goal reached. Refused without an opinion ("Görüşünüzü seçin."), confirmation before signing, then "İmzalandı" with name, role, opinion and time ([1](screens/J-AUD-02-1.jpg)). Income ₺40.150,00 (₺39.000,00 dues + ₺1.150,00 late fees), expense ₺0,00, receivables ₺27.575,00, 5 debtor flats, same on screen and PDF. Readable at 375 px ([2](screens/J-AUD-02-2.jpg)).

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Button on the closed year |
| efficiency | 4 | Short flow |
| form_and_error_prevention | 5 | No preselected opinion, confirmation |
| money_readability | 4 | Exact figures, small type at desktop |
| feedback_and_states | 4 | Signed state with signer |
| copy_and_language | 4 | Month names; year-close warnings sit under "Açık bulgular" in the PDF |
| accessibility_and_layout | 4 | Readable at 375 px |

**Experience 82/100. Quadrant: Ship-ready.**

## Previous findings
- None open for this journey; ISO months and "[Uyarı]" tags stay away from the report and its PDF.

## Findings
- None new.

## Ambiguities
- Signature time shows 05.01.2027 03:00 under the simulated clock.
- The totals differ from the previous run (₺39.000,00 / ₺27.000,00) because this setup paid D:1 and D:2 through manual cash collection, which charged ₺575,00 late fee on each.
