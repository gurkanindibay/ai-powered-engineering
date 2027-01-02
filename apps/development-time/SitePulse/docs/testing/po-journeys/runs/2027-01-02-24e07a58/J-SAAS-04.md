# J-SAAS-04: Delete an inactive site with guardrails

**Execution 100/100 · Experience 100/100 · Quadrant: Ship-ready**

Build `24e07a58`, SaaS admin, viewports `1280×800` and `375×812`, deleting empty `PO Test Silinecek Sitesi` (`site_id=5`, manager `Ali Veli`).

**Goal:** Delete an inactive site, with the guardrails a destructive action needs.

## Steps
1. Search `Silinecek` at `375×812`; click `Sil` (`#btn_delete_site_5`).
2. Verify dialog shows `Bu sitede tahakkuk veya tahsilat kaydı yok.`, `Yönetici: Ali Veli · Oluşturma: 02.01.2027 · yonetici.potestsilineceksitesi@sitepulse.internal`, and impact bullet list.
3. Click `Vazgeç` (site stays); reopen `Sil`.
4. Confirm with empty name → `Onaylamak için site adını yazın.`. Confirm with partial name `PO Test` → `Yazdığınız ad site adıyla eşleşmiyor.` ([1](screens/J-SAAS-04-1.jpg)).
5. Confirm with exact name `PO Test Silinecek Sitesi` → site removed; waiting-list expired item cleared; KPI card updates `5 → 4` active sites (`4 / 4`) and `3 Dikkat gerektiren site` while totals stay `29 Daire`, `₺58.750,00`, `₺20.000,00`, `₺38.750,00`, `%34,0` ([2](screens/J-SAAS-04-2.jpg)).
6. Active sites (`F1`, etc.) display `İşlemli` instead of `Sil` (checked on `Siteler` tab in `J-SAAS-01` and list in `J-SAAS-03`).

**Result:** Goal completed unaided. PostgreSQL confirms `sites.status = 'DELETED'` with `deleted_at` populated (`2027-01-02 14:25:16+00`).

## Ledger health
`pm_ledger_health.py check --site-id 3 --db sitepulse_journey_2 --json` (F5): **GREEN** (5 automated invariants PASS, 0 FAIL, 7 MANUAL).

## Scores
- **Execution 100/100**: goal unaided 40, exact numbers 30, automated ledger 15, console/network 15 (zero unexpected errors).
- **Experience 100/100** (mean 5.00/5). Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence (fact unless noted) |
| --- | --- | --- |
| findability | 5 | `Sil` right on card for empty sites; `İşlemli` shown for sites with records |
| efficiency | 5 | Single screen with cancel, validation, and confirmation |
| form_and_error_prevention | 5 | Impact list, typed name confirmation, distinct empty and mismatch messages |
| money_readability | 5 | Explicitly reads `Bu sitede tahakkuk veya tahsilat kaydı yok.` |
| feedback_and_states | 5 | Site count drops `5 → 4`, expired-password waiting item clears, totals stay intact |
| copy_and_language | 5 | Plain, consistent Turkish |
| accessibility_and_layout | 5 | Fits cleanly at `375×812` and displays manager name, creation date, and email |

## Previous findings (`0f52fa11`)
- `#2262` UX8-1 (zero-records notice in delete dialog): **FIXED**.
- `#2266` UX12-2 (city/date/email details in delete dialog): **FIXED** (manager name, creation date, and email shown; city was blank for this site).

## Findings
- None new.

## Ambiguities
- Dialog says "Bu işlem geri alınamaz" while PostgreSQL stores a soft-delete (`status = 'DELETED'`, `deleted_at`). Same design decision as `0f52fa11`; assumed intended.

## Screenshots
- `screens/J-SAAS-04-1.jpg`: Delete confirmation dialog rejecting partial site name (`375×812`).
- `screens/J-SAAS-04-2.jpg`: Platform KPI card after deletion showing `4` sites and unchanged totals (`1280×800`).
