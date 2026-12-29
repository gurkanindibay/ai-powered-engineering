# J-AUD-05: Check year-end statements against the assembly decisions book

Build `b94fac72`, preset `F2`: 2026 billed (Eylül to Aralık), A Blok D:1 paid ₺7.335,95 and D:2 ₺6.000,00 on 27.12.2026, year closed and decision 1 recorded by the manager through the API, report signed in J-AUD-02. Role AUDITOR, 1280x800 and 375x812.

## Steps (about 10 clicks)
Mali yıl, Yıllık daire ekstreleri, D:1; year-end pack PDF; Karar defteri, Karar 1.

## Result
Goal reached. D:1: billed ₺6.000,00 + late fee ₺575,00, paid ₺6.575,00, closing ₺0,00, advance ₺760,95 ([1](screens/J-AUD-05-1.jpg), [375 px](screens/J-AUD-05-3.jpg)). Pack: income ₺40.150,00, paid ₺12.575,00, closing ₺27.575,00 = the screen total (₺575 + ₺6.000 x3 + ₺9.000). Decision 1 is "Kabul edildi", 05.01.2027, fiscal year 2026; the year shows "Kilitli" and the statement "Kesinleşti" ([2](screens/J-AUD-05-2.jpg)).

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | "Karar defteri" link on Mali yıl |
| efficiency | 4 | Closing total on the statements screen |
| form_and_error_prevention | 4 | Read-only |
| money_readability | 5 | Advance listed next to the closing balance |
| feedback_and_states | 4 | "Kesinleşti" after the decision |
| copy_and_language | 4 | Dates in GG.AA.YYYY; pack PDF keeps a bracketed "[Onay]" after the board member |
| accessibility_and_layout | 4 | Readable at 375 px |

**Experience 79/100. Quadrant: Ship-ready.**

## Previous findings
- G1-4 (#2119, ISO decision date on the year page): **fixed**, "Karar #1 · 05.01.2027 · Onaylandı".
- H1-1 (#2120, "[Uyarı]" tags in the year-end pack PDF): **fixed**.

## Findings
- New (Low, judgment): the year-end pack PDF section 6 prints the vote as "Kurul üyesi Ayla Denetçi [Onay]" and repeats the auditor-review warning once per month (Eylül, Aralık), while the audit report PDF uses a vote table and one merged warning.

## Ambiguities
- A decision entered in the book through the fiscal-year endpoint locks the year; taken as intended.
