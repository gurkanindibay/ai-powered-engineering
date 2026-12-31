# J-AUD-01: Review a closed month and decide whether it is in order

Build `0f52fa11`, preset `F10_GOVERNANCE`, role AUDITOR, 1280x800 and 375x812, simulated clock 2026-11-19, then 2026-12-02.

**Goal:** review a closed month and decide whether it is in order.

## Steps
Setup: as the manager on screen, a bank account and three pasted lines (₺1.500,00 and ₺500,00 for A Blok D:1, ₺777,77 unmatched), the two matched ones approved. By API: auditor and accountant invited (activation token digests swapped in the test database), the accountant closed Haziran, Eylül and Ekim were accrued and closed.
As auditor: mark Ekim reviewed; raise a finding on Eylül (confirm), resolve it with a note (confirm); open Eylül and its correction paths; download the Eylül, Ekim and Haziran packs; move to 2026-12-02, run the scheduler and read the closed months again ([1](screens/J-AUD-01-1.jpg), [375 px](screens/J-AUD-01-2.jpg)).

**Result:** goal reached. Screens and PDFs agree at close; after late fees the month screen explains today's open amount.

## Scores
Execution **100** (goal 40; numbers 30: Haziran ₺1.850,00 (₺1.500,00 dues + ₺350,00 late fee), then +₺87,50 = ₺1.937,50; Eylül ₺9.750,00, collected ₺487,48, open ₺9.262,52, then +₺200,69 = ₺9.463,21; Ekim ₺9.750,00, +₺211,25 = ₺9.961,25; ledger 15; no unexpected errors 15).
Experience **82**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | "Kapalı dönemler" first on the auditor home |
| efficiency | 4 | Older months sit behind "Tüm kapalı dönemler" |
| form_and_error_prevention | 4 | Finding and resolution ask for a note and a confirmation |
| money_readability | 4 | Flat cards label an amount including late fees "Tahakkuk" (₺1.532,50) under a header "Tahakkuk: ₺9.750,00" that excludes them |
| feedback_and_states | 4 | The month screen prints the resolution and its note first and the finding itself below the review buttons |
| copy_and_language | 4 | Both columns have a "Tahsil:" line and it reads first as ₺0,00 next to "Tahakkuk" |
| accessibility_and_layout | 5 | PDF buttons carry "Kapanış paketi (PDF)"; fits 375 px |

## What would make each score a 5
- efficiency (4): List every month still waiting for review without the toggle.
- form_and_error_prevention (4): Show the month's totals on the confirmation of a finding, so the reader confirms against figures.
- money_readability (4): Show the late fee on its own line in each flat card.
- feedback_and_states (4): Print the finding, then its resolution, above the buttons.
- copy_and_language (4): Head the second column's lines with "Kapanış sonrası tahsil".

## Previous findings
- #2216 B1-3 (after-close column omitted late fees): **fixed**. Eylül on 02.12 reads "Tahakkuk eden gecikme bedeli (net): ₺200,69" and ₺9.262,52 + ₺200,69 = ₺9.463,21.
- #2176 E1-2 (list mixing live and frozen figures): still fixed, the list keeps the at-close figures.

## Findings
- New (Low, fact): after an expired session on a manager page, signing in as the auditor shows "Bu sayfa yalnızca yöneticilere açıktır" although the auditor asked for no page.

## Suggestions
- Order the pack's "Yevmiye kayıtları" by flat.

## Ambiguities
- May the auditor who raised a finding resolve it? Accepted as designed.
