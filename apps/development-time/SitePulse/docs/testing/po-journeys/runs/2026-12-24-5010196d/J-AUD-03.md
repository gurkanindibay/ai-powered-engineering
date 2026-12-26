# J-AUD-03: Try to change data and get a clear, polite refusal

Build `5010196d`, preset `F10_GOVERNANCE`, role AUDITOR, 1280x800 and 375x812.

## Steps
Walked every Finans Masası tab (Giderler, Defter, Tahsilat, Talepler, Düzeltmeler, Karar defteri,
Analiz, KVKK), Tedarikçiler, Fatura onay limiti, Yönetim dönemleri, Mali yıl, Profil, Yetkilerim,
Denetim kayıtları. Typed 8 manager, admin, accountant and resident URLs. Sent 4 write requests with
the auditor's token.

## Result
No write control is offered beyond the auditor's own review actions. Every foreign URL returns to
`#/auditor/home` with "Bu sayfa yalnızca yöneticilere açıktır. Salt okunur denetçi görünümüne
döndünüz." All 4 writes returned 403. Ledger health GREEN.

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | refusal banner sits at the top of the home screen (screens/J-AUD-03-1.jpg) |
| efficiency | 4 | tabs sit below the growing closed-month list on mobile (screens/J-AUD-03-3.jpg) |
| form_and_error_prevention | 5 | forms are not opened at all for the auditor |
| money_readability | 4 | amounts clear; ISO months on the Mali yıl screen |
| feedback_and_states | 5 | banner and read-only hints explain the state |
| copy_and_language | 4 | banner says "yalnızca yöneticilere" also for resident pages; "(#1)" (#1740) |
| accessibility_and_layout | 3 | read-only values exposed as text areas (#1740) |

**Experience 82/100. Quadrant: Ship-ready.**

![refusal](screens/J-AUD-03-1.jpg)
![audit records](screens/J-AUD-03-2.jpg)
![mobile](screens/J-AUD-03-3.jpg)

## Earlier findings
Fixed: #1583, #1584, #1585, #1578, #1582, #1628.

## Findings and suggestions
- #1740 (Medium, fact) audit list shows a raised finding as "Aidat dönemi incelendi"; "(#1)".
- Suggestion: collapse older closed months so the tabs stay reachable; name the banner per target
  ("Bu sayfa denetçiye kapalıdır").

## Ambiguities
- "Yetkilerim" says "Defter kayıtlarını değiştiremezsiniz" while the auditor may approve expense
  invoices and reopen requests; whether these count as changing the books is not stated.
