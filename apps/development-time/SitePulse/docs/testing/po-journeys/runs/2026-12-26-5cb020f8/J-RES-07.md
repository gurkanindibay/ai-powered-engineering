# J-RES-07: Find my account history and download a receipt

Build 5cb020f8, preset F8_CAPITAL, persona Ayşe Kaya (owner, A-1 and A-7), 375x812.

## Goal

Find my account history and download a receipt.

## Steps

1. Home: total across flats ₺10.000,00, scroll to "Hesap Ekstresi".
2. "Ekstreyi indir (PDF)", then "Makbuzlar" and "PDF indir" on TAH-2026-000002.
3. Open the verification address on the PDF.
4. Home, "Tümü", open a payment document.

Clicks: 5.

## Result

Completed unaided. Three receipts of ₺1.500,00 match the ledger, statement PDF and receipt PDF download, verification page says "Makbuz geçerli".

Execution score: **100/100**. Experience score: **79/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 4 | Statement entry is below the fold for an owner with a capital debt (J-RES-07-1). |
| efficiency | 4 | Scroll, tap, tap. |
| form_and_error_prevention | 5 | Read-only. |
| money_readability | 4 | Amounts clear. |
| feedback_and_states | 4 | Downloads start; no message beyond the browser download. |
| copy_and_language | 4 | "Ödeme Makbuzları & Dekontlar" and "Makbuzlar" name the same list. |
| accessibility_and_layout | 4 | PDF icons are labelled "PDF indir". |

## Against the previous run

Fixed: statement export exists and app-made receipt rows name the paid month (#1772).

## Findings

None new.

## Ambiguities

- Seeded receipts read "Avans" and their PDF has no allocation line and no site address: seed artefact (the seeder inserts receipts by SQL).

## Screenshots

![J-RES-07-1.jpg](screens/J-RES-07-1.jpg)
![J-RES-07-2.jpg](screens/J-RES-07-2.jpg)
![J-RES-07-3.jpg](screens/J-RES-07-3.jpg)
