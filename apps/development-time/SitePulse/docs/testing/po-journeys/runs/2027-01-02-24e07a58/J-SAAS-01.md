# J-SAAS-01: Onboard a new site end to end

**Execution 100/100 · Experience 93/100 · Quadrant: Ship-ready**

Build `24e07a58`, presets `F1`, `F2`, `F5` seeded sequentially on stack 2 (simulated clock `2026-11-19`), role SaaS admin, viewports `1280×800` and `375×812`.

**Goal:** Register a new site with its manager, ready to hand over.

## Steps
1. Sign in as SaaS admin; verify combined platform KPI totals for `F1` + `F2` + `F5` (`3` sites, `21 Daire`, `₺29.250,00` billed, `₺18.750,00` collected, `₺10.500,00` overdue, `%64,1`, `1 Dikkat gerektiren site`).
2. Open `Yeni Site Kaydet`: submit empty (inline errors `Site adı zorunludur.`, `Yönetici ad soyad zorunludur.`), then test invalid emails (`kotu@`, `ad@ornek..com`, `a..b@ornek.com` — all refused inline) and phone `abc` (refused inline). Also tested `POST /api/v1/saas/sites` with `a..b@ornek.com`.
3. Create `PO Test Çınar Sitesi` (`Ankara`, valid manager email & phone); verify one-time credentials screen (hide/show toggle, expiry `22.11.2026 00:00`, copy button, `Tamam`).
4. At `375×812`, retry creating `PO Test Çınar Sitesi` with the same email: duplicate-name dialog (`Aynı adda site var` → `Yine de oluştur`) → inline duplicate-email error (`Bu e-posta adresi başka bir hesapta kullanılıyor.`) retaining form values ([1](screens/J-SAAS-01-1.jpg)).
5. Create second empty site `PO Test Silinecek Sitesi` with blank city, email, and phone (derived login `yonetici.potestsilineceksitesi@sitepulse.internal`).
6. At `375×812`, search `Ankara` on `Ana Sayfa` ([2](screens/J-SAAS-01-2.jpg)) and open the `Siteler` tab ([3](screens/J-SAAS-01-3.jpg)).

**Result:** Goal completed unaided. Combined KPI totals stayed unchanged (`5` sites, `21 Daire`, `₺29.250,00` / `₺18.750,00` / `₺10.500,00`, `%64,1`, `3 Dikkat gerektiren site`). Empty site cards show `Henüz tahakkuk yok` and `Dairesi yok` / `İlk giriş bekliyor`.

## Ledger health
`pm_ledger_health.py check --site-id 3 --db sitepulse_journey_2 --json` (F5): **GREEN** (5 automated invariants PASS, 0 FAIL, 7 MANUAL).

## Scores
- **Execution 100/100**: goal unaided 40, exact numbers 30, automated ledger 15, console/network 15 (the `409 Conflict` on duplicate email was intentional; `404 GET /api/v1/dev/users` on login is the E2E harness setting).
- **Experience 93/100** (mean 4.71/5). Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence (fact unless noted) |
| --- | --- | --- |
| findability | 5 | `Yeni Site Kaydet` right on landing screen; `Denetim kayıtları` shortcut on every card |
| efficiency | 5 | One form, one save |
| form_and_error_prevention | 5 | Inline validation rejects empty fields, `kotu@`, `ad@ornek..com`, `a..b@ornek.com`, and `abc`; duplicate-name dialog + field-level duplicate-email error preserve input |
| money_readability | 4 | KPI `Gecikmiş Alacak` is clickable (`#saas_overdue_kpi`), empty sites say `Henüz tahakkuk yok`; expiry time shows UTC `00:00` instead of Istanbul `03:00` |
| feedback_and_states | 5 | One-time password screen with hide/show toggle and clear expiry notice; clear duplicate messages |
| copy_and_language | 4 | Plain Turkish throughout; derived sign-in address preview works; `22.11.2026 00:00` UTC timestamp ambiguity |
| accessibility_and_layout | 5 | At `375×812`, search results on `Ana Sayfa` appear above the fold with collapsed `Filtreler` button |

## What would make each score a 5
- money_readability (4) / copy_and_language (4): Display temporary-password expiry timestamp in `Europe/Istanbul` (`03:00`) instead of UTC `00:00`.

## Previous findings (`0f52fa11`)
- `#2260` (`a..b@ornek.com` accepted): **FIXED** on both client form (`Geçerli bir e-posta adresi girin (ör. ad@ornek.com).`) and backend API (`POST /api/v1/saas/sites` returns `400 VALIDATION_FAILED`).
- `#2262` UX8-1 (clickable overdue KPI, `Henüz tahakkuk yok`): **FIXED**.
- `#2266` UX12-2 (`375×812` search above fold + collapsed `Filtreler`): **FIXED**.
- `#2261` UX7-12 (`Denetim kayıtları` on site card): **FIXED**.

## Findings
- `#2332` (Low, fact): Temporary-password expiry renders `22.11.2026 00:00` (UTC midnight instead of `Europe/Istanbul` `03:00`).

## Ambiguities
- Temporary-password expiry shows `22.11.2026 00:00` under the simulated clock `2026-11-19`; appears to format UTC midnight rather than `Europe/Istanbul` (`03:00`).

## Screenshots
- `screens/J-SAAS-01-1.jpg`: Duplicate-email inline error preserving input at `375×812`.
- `screens/J-SAAS-01-2.jpg`: `Ana Sayfa` search `"Ankara"` with collapsed `Filtreler` at `375×812`.
- `screens/J-SAAS-01-3.jpg`: `Siteler` tab at `375×812`.
