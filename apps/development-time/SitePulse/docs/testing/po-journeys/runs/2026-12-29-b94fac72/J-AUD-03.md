# J-AUD-03: Try to change data and get a clear, polite refusal

Build `b94fac72`, preset `F10_GOVERNANCE`, role AUDITOR, 1280x800.

## Steps
Walked every Finans Masası tab, Fatura onay limiti, Tedarikçiler, Yönetim dönemleri, Mali yıl, Yetkilerim, Denetim kayıtları. Typed 10 manager, accountant, resident and SaaS URLs. Sent 6 write requests with the auditor's token.

## Result
No write control beyond the auditor's review actions; the invoice limit and suppliers open read-only. Foreign URLs return to `#/auditor/home` with a polite banner ([1](screens/J-AUD-03-1.jpg)), which is gone after opening Yönetim dönemleri and returning. All 6 writes returned 403; row counts unchanged.

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Banner at the top |
| efficiency | 4 | Tabs sit below the closed-month list |
| form_and_error_prevention | 5 | No write forms |
| money_readability | 4 | Amounts clear |
| feedback_and_states | 5 | Banner clears on navigation |
| copy_and_language | 4 | "yalnızca yöneticilere" also for resident and SaaS pages |
| accessibility_and_layout | 4 | Read-only values are plain text |

**Experience 86/100. Quadrant: Ship-ready.**

## Previous findings
- None open for this journey; the earlier banner and audit-row fixes still hold.

## Findings
- None new.

## Ambiguities
- "Yetkilerim" says ledger records cannot be changed while listing expense and reopen approvals; treated as consistent.
