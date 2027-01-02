# J-SAAS-03: See platform health across sites and spot a problem site

**Execution 100/100 · Experience 96/100 · Quadrant: Ship-ready**

Build `24e07a58`, sites `F1`, `F2`, `F5`, `PO Test Çınar Sitesi` (`8` flats at `₺625,00`), and `PO Test Silinecek Sitesi` (empty). Simulated clock advanced from `2026-11-27` to `2026-12-02` + `clock tick`. Viewports `1280×800` and `375×812`.

**Goal:** See platform health across sites on the SaaS dashboard and spot a problem site.

## Steps
1. On `PO Test Çınar Sitesi`, accrue November dues via UI (`₺5.000,00`). Advance clock to `2026-12-02` and run `pm_workbench.py clock tick` (auto-accrued `20` December liabilities across F2, F5, and Çınar).
2. Sign in as SaaS admin: verify KPI card matches exact database totals (`5` sites, `29 Daire`, `₺58.750,00` billed, `₺20.000,00` collected, `₺38.750,00` overdue, `%34,0`, `4 Dikkat gerektiren site`).
3. Click `#saas_overdue_kpi` (`Gecikmiş Alacak`) to verify per-site breakdown ([1](screens/J-SAAS-03-1.jpg)).
4. Sort by `Gecikmiş alacağa göre` → F5 (`site_id=3`) appears before Çınar (`site_id=4`).
5. At `375×812`, search `F5`, open `Detay` ([2](screens/J-SAAS-03-2.jpg)), click `Düzenle` and back (returns to `Siteler` list rather than back to `Detay`).
6. Sign out and repeat invalid logins for `ratelimit.test@sitepulse.test` until HTTP `429` (`attempt 11`) ([3](screens/J-SAAS-03-3.jpg)).

**Result:** Goal completed unaided. Exact totals and overdue breakdown match PostgreSQL to the kuruş, and the `429` rate-limit message states the wait time.

## Numbers verified
| Site | Flats | Billed | Collected | Overdue |
| --- | ---: | ---: | ---: | ---: |
| F1 (`site_id=1`) | 7 | `₺0,00` | `₺0,00` | `₺0,00` |
| F2 (`site_id=2`) | 7 | `₺9.750,00` | `₺0,00` | `₺9.750,00` |
| F5 (`site_id=3`) | 7 | `₺39.000,00` | `₺20.000,00` | `₺19.000,00` |
| PO Test Çınar Sitesi (`site_id=4`) | 8 | `₺10.000,00` | `₺0,00` | `₺10.000,00` |
| PO Test Silinecek Sitesi (`site_id=5`) | 0 | `₺0,00` | `₺0,00` | `₺0,00` |
| **Platform KPI total** | **29** | **`₺58.750,00`** | **`₺20.000,00`** | **`₺38.750,00`** (`%34,0`) |

## Ledger health
`pm_ledger_health.py check --site-id 3 --db sitepulse_journey_2 --json` (F5): **GREEN** (5 automated invariants PASS, 0 FAIL, 7 MANUAL).

## Scores
- **Execution 100/100**: goal unaided 40, exact numbers 30, automated ledger 15, console/network 15 (the `401` and `429` responses were deliberate negative/rate-limit checks).
- **Experience 96/100** (mean 4.86/5). Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence (fact unless noted) |
| --- | --- | --- |
| findability | 5 | KPIs, waiting list, sort, and filters all accessible on landing screen |
| efficiency | 4 | `Düzenle` opened from site detail returns to `Siteler` list instead of the detail page |
| form_and_error_prevention | 5 | Rate-limit banner reads `Çok fazla deneme yapıldı. Lütfen 1 dakika sonra tekrar deneyin.` |
| money_readability | 5 | `Gecikmiş Alacak` opens a 3-site breakdown totaling `₺38.750,00` |
| feedback_and_states | 5 | Reason chips, overdue figure, and clear `429` retry delay |
| copy_and_language | 5 | `Dikkat gerektiren site` drops `(Listede)`; plain Turkish throughout |
| accessibility_and_layout | 5 | Clean layout at `375×812` on both list and detail screens |

## What would make each score a 5
- efficiency (4): Return to the site detail page when closing `Düzenle` opened from it.

## Previous findings (`0f52fa11`)
- `#2262` UX8-1 (`Gecikmiş Alacak` breakdown): **FIXED**.
- `#2264` UX10-9 / `#2310` (rate-limit retry wait duration): **FIXED** (`Lütfen 1 dakika sonra tekrar deneyin.`).
- `#2265` UX11-9 (`Dikkat gerektiren site` without `(Listede)`): **FIXED**.

## Findings
- `#2334` (Low, fact, UX polish): Closing `Düzenle` opened from site detail returns to the `Siteler` list instead of the site detail screen.

## Test-environment steps
- Inserted 1 house type (`Flat`, `₺625,00`), block `A Blok`, 8 units, and 8 owners into `PO Test Çınar Sitesi` (`site_id=4`) via SQL + `POST /api/e2e/reload-state`; ran November bulk accrual on screen as manager.

## Ambiguities
- None new.

## Screenshots
- `screens/J-SAAS-03-1.jpg`: `Gecikmiş Alacak` per-site breakdown (`1280×800`).
- `screens/J-SAAS-03-2.jpg`: F5 site detail screen (`375×812`).
- `screens/J-SAAS-03-3.jpg`: `429` rate-limit message showing 1-minute retry delay (`1280×800`).
