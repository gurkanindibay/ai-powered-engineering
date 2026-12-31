# J-AUD-02: Review the year-end report and sign it

Build `0f52fa11`, preset `F2` with September to December billed, two flats paid, months closed, year 2026 closed by the manager on screen (fiscal year row set to closing by SQL because the start job does not run in e2e mode), role AUDITOR, 1280x800 and 375x812.

**Goal:** review the year-end report and sign it.

## Steps
Mali yıl, "Yıl sonu denetim raporu", "İmzala", send without an opinion, choose "Onay", "İmzayı gönder", confirm, download the PDF ([1](screens/J-AUD-02-1.jpg), [2](screens/J-AUD-02-2.jpg)).

**Result:** goal reached unaided. Sending without an opinion is refused with "Görüşünüzü seçin."; after the confirmation the status reads "İmzalandı" with name, role, opinion and time. Screen and PDF agree: income ₺42.782,50, expense ₺0,00, flat debts ₺29.652,50, 6 debtor flats (includes ₺10,00 each for D:1 and D:2 left by my own clock rewind during set-up; not counted against the product).

## Scores
Execution **100** (goal 40; numbers 30: screen equals PDF and the debtor list sum; ledger 15; no unexpected errors 15).
Experience **79**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | "Yıl sonu denetim raporu" button on the year screen |
| efficiency | 4 | Sign, opinion, send, confirm: a separate screen and a dialog |
| form_and_error_prevention | 5 | Opinion is required and a confirm dialog precedes the signature |
| money_readability | 4 | Income line does not say it is accrued, including late fees, not collected |
| feedback_and_states | 4 | Status chip changes to "İmzalandı"; no success message |
| copy_and_language | 3 | PDF title reads "2026 DENETİM RAPORU (Y3)"; accepted warnings sit under "Açık bulgular" |
| accessibility_and_layout | 4 | Report rows are loose plain text; long warning rows wrap raggedly at 375 px |

## What would make each score a 5
- efficiency (4): Sign from the report screen with the confirmation as the only extra step.
- money_readability (4): Label it "Toplam gelir (tahakkuk)" as the year summary does.
- feedback_and_states (4): Show a short "Rapor imzalandı" message.
- copy_and_language (3): Remove the internal code "(Y3)" and title the warnings "Kabul edilen uyarılar".
- accessibility_and_layout (4): Group figures and warnings in two cards.

## Previous findings
- None open for this journey.

## Findings
- Low: the signed audit report PDF title carries the internal state code "(Y3)".

## Ambiguities
- Signature time shows 05.01.2027 03:00 under the simulated clock.
- ₺10,00 residual debt on two fully paid flats traced to my moving the test clock back one day; discarded as an artifact (a rebuild without the rewind showed ₺0,00 for both flats, see J-AUD-05).
