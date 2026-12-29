# J-AUD-05: Review the fiscal year: unit statements and year-end pack

Build `b12422c5`, preset `F2` in the state after J-AUD-02, decision recorded by the manager on screen, role AUDITOR, 1280x800 and 375x812.

## Steps (about 8 clicks)
Mali yıl, "Yıllık daire ekstreleri", A Blok D:1; back, "Yıl sonu dosyasını indir"; "Karar defteri", Karar 1.

## Result
Goal reached. D:1: billed ₺6.000,00, late fee ₺575,00, paid ₺6.575,00, closing ₺0,00, advance ₺760,95 ([1](screens/J-AUD-05-1.jpg), [3](screens/J-AUD-05-3.jpg)). Pack: income ₺40.150,00, paid ₺12.575,00, closing ₺27.575,00, 5 debtors; matches the audit report. Section 6 shows a vote column, no bracket tags and one merged review warning. Decision date 05.01.2027.

**Execution 100/100** (goal 40, numbers 30, invariants 15, errors 15).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Both on the year page |
| efficiency | 4 | Few clicks |
| form_and_error_prevention | 4 | Read-only |
| money_readability | 3 | One income amount in the pack is printed over its label ([2](screens/J-AUD-05-2.jpg)) |
| feedback_and_states | 4 | "Kesinleşti", "Kilitli" |
| copy_and_language | 4 | Plain Turkish |
| accessibility_and_layout | 4 | Statement readable at 375 px |

**Experience 71/100. Quadrant: Ship-ready.**

## Previous findings
- G1-1 (#2149): fixed. G1-4 (#2119) ISO date and H1-1 (#2120) "[Uyarı]" tags: still fixed.

## Findings
- New (Medium, fact): year-end pack PDF section 1, the long label "Gelir · 642 Gecikme tazminatı gelirleri (KMK 20)" overlaps the amount ₺1.150,00, so neither is readable ([2](screens/J-AUD-05-2.jpg)).

## Ambiguities
- None new.
