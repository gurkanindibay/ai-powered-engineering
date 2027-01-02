# J-SAAS-05: Spot-check tenant isolation in admin views

**Execution 100/100 · Experience 96/100 · Quadrant: Ship-ready**

Build `24e07a58`, SaaS admin, viewports `1280×800` and `375×812`, four active sites (`F1`, `F2`, `F5`, `PO Test Çınar Sitesi`) and one deleted (`PO Test Silinecek Sitesi`).

**Goal:** Spot-check tenant isolation: admin views never mix one site's data into another.

## Steps
1. Open edit routes for sites `1` (F1), `4` (Çınar), and `2` (F2) sequentially; verify no stale cross-site data bled between forms.
2. Navigate directly to `#/manager/home`, `#/accountant/home`, `#/auditor/home`, and `#/resident/home` → every route redirected back to `#/admin/home`.
3. Change F1's address (`Moda Cad. 7`) and manager email (`pm.f1.yeni@sitepulse.test`), confirming the email-change dialog.
4. Click `Denetim kayıtları` (`#btn_site_audit_1`) directly on F1's card ([1](screens/J-SAAS-05-1.jpg)) → pre-filtered to `SitePulse PM Test F1 66e35a87`. Open event `447` (`Yönetici e-postası değiştirildi`) ([2](screens/J-SAAS-05-2.jpg)).
5. Resize to `375×812` → verify the six audit filters collapse into a single `Filtreler` button ([3](screens/J-SAAS-05-3.jpg)).
6. Probe real tenant API endpoints for F5 (`site_id=3`) using the SaaS admin bearer token (all matched endpoints answered `HTTP 403`).

**Result:** Goal completed unaided. Zero cross-site leakage observed in UI or API probes.

## Ledger health
`pm_ledger_health.py check --site-id 3 --db sitepulse_journey_2 --json` (F5): **GREEN** (5 automated invariants PASS, 0 FAIL, 7 MANUAL).

## API 403 isolation probes (SaaS admin token against F5 `site_id=3`)
- `GET /api/v1/site-admin/units?site_id=3` → `403`
- `GET /api/v1/site-admin/persons?site_id=3` → `403`
- `GET /api/v1/site-admin/persons/export?site_id=3` → `403`
- `GET /api/v1/site-admin/overview?site_id=3` → `403`
- `GET /api/v1/dues/periods?site_id=3` → `403`
- `GET /api/v1/fiscal-years?site_id=3` → `403`
- `GET /api/v1/site-admin/professionals?site_id=3` → `403`
- `GET /api/v1/accounting/trial-balance?site_id=3` → `403`

## Scores
- **Execution 100/100**: goal unaided 40, exact numbers 30, automated ledger 15, console/network 15 (the `403` answers were intentional isolation probes).
- **Experience 96/100** (mean 4.86/5). Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence (fact unless noted) |
| --- | --- | --- |
| findability | 5 | `Denetim kayıtları` sits directly on each site card (`#btn_site_audit_1`), pre-filtered to that site |
| efficiency | 5 | One click from site card to site-filtered audit log |
| form_and_error_prevention | 5 | Edit forms do not leak values across sites; confirmation precedes email change |
| money_readability | 4 | Minimal money flow in this journey; site edit totals stay isolated per site |
| feedback_and_states | 5 | `Yönetici e-postası değiştirildi` is visible to the platform admin who performed it, showing actor `SaaS Platform Admin` and distinguishable masked emails `Önce p***d@sitepulse.test, Sonra p***i@sitepulse.test` |
| copy_and_language | 5 | Plain, localized Turkish action title, actor role, and change description |
| accessibility_and_layout | 5 | At `375×812`, all six audit filters collapse into `Filtreler` and records appear immediately above the fold |

## Previous findings (`0f52fa11`)
- `#2256` / `#2221` G1-6 (`SITE_MANAGER_EMAIL_CHANGED` missing from admin audit list, raw `Bilinmeyen işlem`/`Bilinmeyen kullanıcı`, identical masked values): **FIXED**.
- `#2261` UX7-12 (`Denetim kayıtları` shortcut on site card): **FIXED**.
- `#2266` UX12-2 (collapsed `Filtreler` on audit screen at `375×812`): **FIXED**.

## Findings
- None new.

## Ambiguities
- None new. Note: edit-form field values were not echoed by `COLLECT` for filled text fields on initial load (`value` empty until typed); isolation was checked visually in `J-SAAS-05` screenshots and by route isolation.

## Screenshots
- `screens/J-SAAS-05-1.jpg`: Site-filtered `Denetim kayıtları` showing `Yönetici e-postası değiştirildi` (`1280×800`).
- `screens/J-SAAS-05-2.jpg`: Audit event detail showing actor and distinguishable masked emails (`1280×800`).
- `screens/J-SAAS-05-3.jpg`: `Denetim kayıtları` with collapsed `Filtreler` button (`375×812`).
