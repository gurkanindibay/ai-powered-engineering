# J-ACC-01: start the day on the accountant board

Build 0f52fa11, preset F5, role ACCOUNTANT, clock 2026-11-19, 1280x800 and 375x812. Stories 07-16, 07-18.

## Goal
"Which sites and months need me?"

## Steps
Sign in, read the board, try the "Engelli" chip and return to "Tümü"; repeat the view at 375x812.

## Result
Goal completed unaided on the first screen. Total open debt ₺11.117,50, 4 flats in debt, September open ₺3.350,00, September collection ₺6.750,00 of ₺10.100,00 (6.750,00 + 3.350,00 = 10.100,00), advance ₺1.250,00, waiting months Eylül and Ekim, September 40 days late. Only the expected dev-users 404. Execution **100/100**.

## Experience 82/100 (Ship-ready)
| Metric | Score | Evidence |
| --- | --- | --- |
| findability | 5 | The board is the home screen |
| efficiency | 5 | Waiting months and overdue days named on the card, "Ayı kapat" on it |
| form_and_error_prevention | 4 | Read-only screen; filter chips with zero results are still offered |
| money_readability | 4 | ₺11.117,50 sits next to "Eylül 2026 açığı ₺3.350,00"; the other ₺7.767,50 is not named |
| feedback_and_states | 4 | "Bu filtrede site yok." |
| copy_and_language | 4 | "Eylül 2026 · kapatılabilir" then "Bekleyen aylar: Eylül 2026, Ekim 2026"; "Bulgu" filter is jargon |
| accessibility_and_layout | 4 | 375 px wraps cleanly; the single-choice chips are exposed to assistive technology as checkboxes |

![board](screens/J-ACC-01-1.jpg)
![board on phone](screens/J-ACC-01-2.jpg)

## What would make each score a 5
- form_and_error_prevention (4): Disable or grey the chips that count 0 so an empty result cannot be chosen by mistake.
- money_readability (4): Add one line under the total: the open amount per month (Eylül, Ekim, Kasım) that sums to ₺11.117,50.
- feedback_and_states (4): Offer "Tümünü göster" in the empty-filter state.
- copy_and_language (4): Rename the "Bulgu" chip to say what it finds (for example "Denetim bulgusu").
- accessibility_and_layout (4): Expose the board filter chips as a radio group.

## Earlier findings
No closed item of this round touches this screen.

## Findings
None new.

## Ambiguities
"4 daire borçlu" and "Toplam açık borç" include months not yet overdue; taken as intended.
