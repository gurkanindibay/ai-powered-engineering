# J-AUD-05: Review the fiscal year: unit statements and year-end pack

Build `abfdfb10`, preset `F2` in the state after J-AUD-02. Decision 1 recorded by API after a meeting created on screen; the year-end resolution (decision 2, ibra, 06.01.2027) recorded by the manager on screen. Role AUDITOR, 1280x800 and 375x812.

## Steps (about 8 clicks)
Mali yıl, "Yıllık daire ekstreleri", A Blok D:1; back, "Yıl sonu dosyasını indir"; "Karar defteri".

## Result
Goal reached. D:1: billed ₺6.000,00, late fee ₺575,00, paid ₺6.575,00, closing ₺0,00, advance ₺760,95; "Taslak" before the resolution ([3](screens/J-AUD-05-3.jpg)), "Kesinleşti" after ([1](screens/J-AUD-05-1.jpg)). Pack: income ₺40.150,00, paid ₺12.575,00, closing ₺27.575,00, 5 debtors; matches the audit report, heading "Kesinleşmiş". Both decisions listed, the second marked as the 2026 approval.

**Execution 100/100** (goal 40, numbers 30, invariants 15, errors 15).

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 4 | Both on the year page |
| efficiency | 4 | Few clicks |
| form_and_error_prevention | 4 | Read-only |
| money_readability | 4 | Labels and amounts separate in the pack ([2](screens/J-AUD-05-2.jpg)) |
| feedback_and_states | 4 | "Taslak", "Kesinleşti", "Kilitli" |
| copy_and_language | 4 | Plain Turkish |
| accessibility_and_layout | 4 | Statement readable at 375 px |

**Experience 75/100. Quadrant: Ship-ready.**

## Previous findings
- E1-4 (#2176, year-end pack label over the amount): **fixed**. "Gelir · 642 Gecikme tazminatı gelirleri (KMK 20)" and ₺1.150,00 are printed apart.

## Findings
- None new.

## Suggestions
- The long pack heading runs past the right edge of the section rules.

## Ambiguities
- The closed-month card's "Tahakkuk" (₺9.810,00) includes late fees, while the accrual itself was ₺9.750,00; taken as intended.
