# J-AUD-03: Try to change data and get a clear, polite refusal

Build `5cb020f8`, preset `F10_GOVERNANCE`, role AUDITOR, 1280x800 and 375x812.

## Steps
Walked every Finans Masası tab, Tedarikçiler, Fatura onay limiti, Mali yıl, Yönetim dönemleri,
Profil, Yetkilerim, Denetim kayıtları. Typed 12 manager, admin, accountant, resident and SaaS URLs.
Sent 5 write requests with the auditor's token.

## Result
No write control beyond the auditor's review actions. Foreign URLs return to `#/auditor/home` with a
polite banner. All 5 writes returned 403; row counts unchanged. Ledger health GREEN.

**Execution 100/100.**

## Experience
| Dimension | Score | Evidence |
| --- | --- | --- |
| findability | 5 | banner at the top (screens/J-AUD-03-1.jpg) |
| efficiency | 4 | tabs sit below the closed-month list on phones (screens/J-AUD-03-3.jpg) |
| form_and_error_prevention | 5 | no write forms opened |
| money_readability | 4 | amounts clear |
| feedback_and_states | 5 | banner and read-only hints |
| copy_and_language | 4 | banner says "yalnızca yöneticilere" for resident and SaaS pages too; audit wording (screens/J-AUD-03-2.jpg) |
| accessibility_and_layout | 4 | wraps cleanly at 375 px; read-only values are now plain text |

**Experience 86/100. Quadrant: Ship-ready.**

## Previous run
Fixed: #1740 (finding listed as "Bulgu bildirildi", no "(#1)", read-only values).

## Findings
T5-06 (Low).

## Ambiguities
- "Yetkilerim" says ledger records cannot be changed while listing expense and reopen approvals;
  treated as consistent.
