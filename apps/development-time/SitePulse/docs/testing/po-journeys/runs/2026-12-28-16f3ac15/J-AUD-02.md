# J-AUD-02: Review a closed year and sign the report with an opinion

Build `16f3ac15`, preset `F2` with 2026 billed, paid, closed by the manager, role AUDITOR, 1280x800 and 375x812.

## Steps (6 clicks)
Mali yıl, "Yıl sonu denetim raporu", İmzala, choose "Onay", write the summary, İmzayı gönder, confirm; download the PDF.

## Result
Signed. Income ₺39.000,00, expense ₺0,00, receivables ₺27.000,00, 4 debtor flats. Submitting without an opinion shows "Görüşünüzü seçin.". The signed screen and PDF keep the warnings and reasons seen at signing ([1](screens/J-AUD-02-1.jpg), [2](screens/J-AUD-02-2.jpg)).

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Button on the closed year |
| efficiency | 4 | Short flow |
| form_and_error_prevention | 5 | No preselected opinion, confirmation before signing |
| money_readability | 4 | Exact figures, small type |
| feedback_and_states | 4 | "İmzalandı" with name, role, date |
| copy_and_language | 3 | Review warning listed twice, months as "2026-09, 2026-12"; PDF heads them "Açık bulgular" with "[Uyarı]" |
| accessibility_and_layout | 4 | Readable at 375 px |

**Experience 79/100. Quadrant: Ship-ready.**

## Previous findings
- T5-07 (warnings dropped after signing, #1992): **fixed**.
- T5-08 (preselected vote, "Oy" label, repeated warnings, #1993): **mostly fixed**; the review warning still appears twice.
- T4-04 (pre-system quarters, ISO months, #1992): **partly fixed**; pre-system quarters are gone, ISO months remain.

## Findings
- None new beyond the leftovers above.

## Ambiguities
- Signature time shows 05.01.2027 03:00 under the simulated clock.
