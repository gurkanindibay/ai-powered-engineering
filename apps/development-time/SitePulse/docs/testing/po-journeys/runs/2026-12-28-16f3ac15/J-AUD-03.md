# J-AUD-03: Try to change data and get a clear, polite refusal

Build `16f3ac15`, preset `F10_GOVERNANCE`, role AUDITOR, 1280x800.

## Steps
Walked every Finans Masası tab, Yönetim dönemleri, Mali yıl, Profil, Yetkilerim, Denetim kayıtları. Typed 10 manager, accountant, resident and SaaS URLs. Sent 6 write requests with the auditor's token.

## Result
No write control beyond the auditor's review actions. Foreign URLs return to `#/auditor/home` with a polite banner. Writes returned 403 (two 404 for paths that do not exist); row counts unchanged.

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | Banner at the top |
| efficiency | 4 | Tabs sit below the closed-month list |
| form_and_error_prevention | 5 | No write forms |
| money_readability | 4 | Amounts clear |
| feedback_and_states | 4 | The refusal banner stays on allowed pages opened afterwards ([1](screens/J-AUD-03-1.jpg)) |
| copy_and_language | 4 | "yalnızca yöneticilere" also for resident and SaaS pages |
| accessibility_and_layout | 4 | Read-only values are plain text |

**Experience 82/100. Quadrant: Ship-ready.**

## Previous findings
- #1737 (disabled term controls, empty assembly heading): **fixed**.
- T5-06 (audit log "oy verildi", unnamed denials, #2002): **partly fixed**; labels are now "Bulgu bildirildi", "Bulgu çözüldü", "Dönem incelendi" and denials name the area, but each of the three review actions still adds a second "Aidat dönemi güncellendi" entry.

## Findings
- New (Low, fact): the redirect banner persists over pages the auditor may see (Yönetim dönemleri, Mali yıl, Yetkilerim) until "Tamam".

## Ambiguities
- "Yetkilerim" says ledger records cannot be changed while listing expense and reopen approvals; treated as consistent.
