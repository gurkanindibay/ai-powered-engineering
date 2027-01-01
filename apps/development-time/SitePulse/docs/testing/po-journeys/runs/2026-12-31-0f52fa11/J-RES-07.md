# J-RES-07: Find my account history and download a receipt

Build 0f52fa11, preset F8_CAPITAL, persona Ayşe Kaya (owner, A-1 and A-7), 375x812.

## Goal

Find my account history and download a receipt.

## Steps

1. Home: "Hesap Ekstresi" card is the second thing on the first screen (J-RES-07-1).
2. "Ekstreyi indir (PDF)", then "Makbuzlar" and "PDF indir" on TAH-2026-000003.
3. Open the verification address from the PDF (J-RES-07-2).
4. Home, "Dekontlar" and "Tümü", open a payment document and "PDF İndir" (J-RES-07-3).

## Result

Completed unaided. Three receipts of ₺1.500,00, statement PDF (open ₺5.000,00) and receipt PDF with the Kasım allocation download; the verification page is a styled card saying "Makbuz geçerli" with ₺1.500,00.

Execution score: **100/100**. Experience score: **86/100**. Quadrant: **Ship-ready**.

## Experience

| Criterion | Score (1-5) | Evidence |
| --- | --- | --- |
| findability | 5 | Statement entry is on the first screen. |
| efficiency | 4 | The receipt PDF icons are at the bottom of the statement, below the period history. |
| form_and_error_prevention | 5 | Read-only. |
| money_readability | 5 | Statement, PDF, list, detail and verification page agree. |
| feedback_and_states | 4 | Downloads start with no in-app message. |
| copy_and_language | 4 | The home tile says "Dekontlar", it opens "Makbuzlar", and a row opens "Ödeme Dekontu Detayı" for a "Tahsilat makbuzu". |
| accessibility_and_layout | 4 | Header and list subtitles are truncated at 375px ("Kasım 2026 borcun…") (J-RES-07-3). |

## What would make each score a 5

- efficiency (4): Put "Makbuzlar" near the top of the statement, or add a jump chip to it.
- feedback_and_states (4): Show a short "Makbuz indirildi" message after each download.
- copy_and_language (4): Use "Makbuz" everywhere: tile "Makbuzlar" and detail title "Makbuz detayı".
- accessibility_and_layout (4): Let the list subtitle and header wrap to two lines instead of cutting the month and flat.

## Against the previous run

Fixed: the statement entry is on the first screen (#2225 UX4-8) and the verification page is styled (#2227 UX6-8). Partly fixed: the naming (#2227 UX6-7).

## Findings

- Low (judgment), regression of #2227 (UX6-7 partly fixed): the sheet is now titled "Makbuzlar" but the home tile that opens it is still "Dekontlar" and the detail is "Ödeme Dekontu Detayı".

## Ambiguities

- Seeded receipts have the issuer name "Site Yönetimi": seed artefact.

## Screenshots

![J-RES-07-1.jpg](screens/J-RES-07-1.jpg)
![J-RES-07-2.jpg](screens/J-RES-07-2.jpg)
![J-RES-07-3.jpg](screens/J-RES-07-3.jpg)
