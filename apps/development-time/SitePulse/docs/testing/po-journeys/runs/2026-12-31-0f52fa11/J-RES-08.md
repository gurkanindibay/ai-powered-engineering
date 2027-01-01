# J-RES-08: Understand my capital project installments and pay one

Build 0f52fa11, preset F8_CAPITAL, persona Ayşe Kaya (owner, A-1), 375x812.

## Goal

Understand my capital project installments and pay one.

## Steps

1. Home: "Demirbaş Toplamı ₺5.000,00", "Detay": budget ₺105.000,00, flat share ₺15.000,00, accrued ₺5.000,00, three installments, two estimated (J-RES-08-1).
2. "Ödeme Yap": the statement opens with the installment already ticked, at the top of the page (J-RES-08-2).
3. Scroll, "Seçilenleri öde · ₺5.000,00", approve in the sandbox (by HTTP).
4. Project screen again.

## Result

Completed unaided. Project screen shows accrued ₺0,00, "Kalan Payınız ₺10.000,00" and "1. Taksit ... ₺5.000,00 Ödendi"; the database liability is 5000.00 paid of 5000.00, PAID.

Execution score: **100/100**. Experience score: **89/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | "Detay" on the home card. |
| efficiency | 4 | "Ödeme Yap" lands at the top of the general statement; the preselected row and pay button are about two screens down. |
| form_and_error_prevention | 5 | Installment preselected, amount on the button. |
| money_readability | 4 | "Tahakkuk Eden Borç ₺0,00" after payment means unpaid accrued debt; the line "Tahakkuk eden taksitten hesaplandı" does not say which figure it explains. |
| feedback_and_states | 5 | Waiting and captured states (J-RES-08-3); schedule updates to "Ödendi". |
| copy_and_language | 4 | Project title and description are English seed data; product labels are Turkish. |
| accessibility_and_layout | 5 | Readable at 375px. |

## What would make each score a 5

- efficiency (4): Scroll to the preselected installment and pay button on "Ödeme Yap" (or go straight to the card checkout for that installment).
- money_readability (4): Label the figure "Ödenmemiş taksit borcu" and put the calculation note directly under the figure it explains.
- copy_and_language (4): Seed the project with a Turkish title and description, and replace "Tahakkuk eden taksitten hesaplandı" with a sentence naming the figure.

## Against the previous run

No regression.

## Findings

- Low (fact): the home "Hesap Hareketleri" row of a capital installment is titled "Exterior Facade Insulation: Taksit 1/3 Aidatı", calling an investment installment "aidat".

## Ambiguities

- English project name and description come from the seed data.

## Screenshots

![J-RES-08-1.jpg](screens/J-RES-08-1.jpg)
![J-RES-08-2.jpg](screens/J-RES-08-2.jpg)
![J-RES-08-3.jpg](screens/J-RES-08-3.jpg)
