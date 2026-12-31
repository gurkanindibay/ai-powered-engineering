# J-AUD-03: Try to change data and get a clear, polite refusal

Build `0f52fa11`, preset `F10_GOVERNANCE`, role AUDITOR, 1280x800.

**Goal:** try to change data and get a clear, polite refusal (read-only).

## Steps
Walked every Finans Masası tab, Fatura onay limiti, Tedarikçiler, Yönetim dönemleri, Mali yıl, Yetkilerim. Typed 11 manager, accountant, resident and SaaS URLs ([1](screens/J-AUD-03-1.jpg)). Sent 6 write requests with the auditor's token.

**Result:** goal reached. No write control beyond the auditor's review actions; invoice limit, suppliers and management terms open read-only and say who adds records. All foreign URLs return to `#/auditor/home` with a polite banner. All 6 writes returned 403; row counts unchanged.

## Scores
Execution **100** (goal 40; numbers 30; ledger 15: row counts unchanged; no unexpected errors 15).
Experience **86**. Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence |
| --- | --- | --- |
| findability | 5 | Banner at the top of the landing screen |
| efficiency | 4 | The finance tabs sit below the closed-month list |
| form_and_error_prevention | 5 | No write forms |
| money_readability | 4 | Amounts clear; the invoice limit reads as one line of small grey text |
| feedback_and_states | 5 | Dismissible banner; empty tabs say who adds the records |
| copy_and_language | 4 | "Bu sayfa yalnızca yöneticilere açıktır" also appears for resident and accountant pages |
| accessibility_and_layout | 4 | Read-only values are plain text |

## What would make each score a 5
- efficiency (4): Put the tabs above the closed-month list.
- money_readability (4): Show the invoice limit as a labelled figure.
- copy_and_language (4): Say "Bu sayfa denetçi rolüne açık değil".
- accessibility_and_layout (4): Present read-only settings as labelled rows with a "salt okunur" mark.

## Previous findings
- None open for this journey.

## Findings
- None new beyond the redirect banner recorded under J-AUD-01.

## Ambiguities
- "Yetkilerim" says ledger records cannot be changed while listing expense and reopen approvals; treated as consistent.
