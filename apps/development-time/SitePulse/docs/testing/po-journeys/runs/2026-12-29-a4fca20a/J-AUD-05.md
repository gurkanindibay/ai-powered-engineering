# J-AUD-05: Check year-end statements against the assembly decisions book

Build `a4fca20a`, preset `F2`: 2026 billed (Eylül to Aralık), A Blok D:1 paid ₺7.335,95 and D:2 ₺6.000,00 on 28.12.2026, year closed and decision 1 recorded by the manager through the API, report signed in J-AUD-02. Role AUDITOR, 1280x800 and 375x812.

## Steps (about 10 clicks)
Mali yıl, Yıllık daire ekstreleri, D:1; year-end pack PDF; Karar defteri, Karar 1.

## Result
Goal reached. D:1: billed ₺6.000,00, paid ₺6.000,00, closing ₺0,00, advance ₺1.335,95 ([1](screens/J-AUD-05-1.jpg), [375 px](screens/J-AUD-05-3.jpg)). Pack: income ₺39.000,00, paid ₺12.000,00, closing ₺27.000,00 = the screen total (₺6.000 x3 + ₺9.000). Decision 1 is "Kabul edildi", 05.01.2027, fiscal year 2026; the year shows "Kilitli" and the statement "Kesinleşti" ([2](screens/J-AUD-05-2.jpg)).

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Karar defteri" link on Mali yıl |
| efficiency | 4 | Closing total on the statements screen |
| form_and_error_prevention | 4 | Read-only |
| money_readability | 5 | Advance listed next to the closing balance |
| feedback_and_states | 4 | "Taslak" becomes "Kesinleşti" after the decision |
| copy_and_language | 3 | Year page "Karar #1 · 2027-01-05" (ISO); pack PDF keeps "[Uyarı]" and "[Onay]" tags |
| accessibility_and_layout | 4 | Readable at 375 px |

**Experience 75/100. Quadrant: Ship-ready.**

## Previous findings
- A6-1 (advance missing from the staff flat statement, #2082): **fixed**.
- H1-3 (resize drops the open sub-screen, #2090): **fixed** for the statements list, the flat statement and Finans Masası > Düzeltmeler.

## Findings
- Year page shows the decision date as `2027-01-05` (Low, fact).
- Year-end pack PDF section 6 still prints "[Uyarı]" after each warning (Low, fact; the audit report PDF no longer does).

## Ambiguities
- A decision entered in the book through the fiscal-year endpoint locks the year; taken as intended.
