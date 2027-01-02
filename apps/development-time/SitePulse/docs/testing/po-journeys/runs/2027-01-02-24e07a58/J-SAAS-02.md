# J-SAAS-02: Give the new manager credentials and renew an expired temporary password

**Execution 100/100 · Experience 93/100 · Quadrant: Ship-ready**

Build `24e07a58`, site `PO Test Çınar Sitesi` (`site_id=4`) created on screen in `J-SAAS-01`, simulated clock advanced forward `2026-11-19` → `2026-11-23` → `2026-11-27`, viewports `1280×800` and `375×812`.

**Goal:** Give the new manager credentials, and renew an expired temporary password.

## Steps
1. Edit `PO Test Çınar Sitesi`: verify `#edit_site_totals` (`Daire: 0 · Tahakkuk: ₺0,00 · Tahsilat: ₺0,00 · Gecikmiş: ₺0,00`). Test invalid emails (`kotu@`, `ad@ornek..com`) → inline errors. Edit address (`Moda Cad. 10`) and enter F1's manager email → confirmation dialog `Yönetici e-postası değiştirilsin mi?` with old/new email → confirm → inline field error `Bu e-posta adresi başka bir hesapta kullanılıyor.` keeps form open and input preserved.
2. Change email to `po.cinar.yeni@sitepulse.test` → confirm dialog ([1](screens/J-SAAS-02-1.jpg)) → save.
3. At `375×812`, run `Şifre Yenile`: confirmation → step-up blank (`Şifrenizi girin.`), wrong (`Şifre yanlış. Kontrol edip tekrar deneyin.`), right → one-time password screen (`Geçici şifre son geçerlilik: 22.11.2026 00:00`) → close.
4. Advance clock to `2026-11-23` (past expiry): reload as SaaS admin at `375×812` → waiting-list button `PO Test Çınar Sitesi Yönetici şifresinin süresi doldu` appears above search ([2](screens/J-SAAS-02-2.jpg)). Clicking it opens `Geçici Şifre Yenile` directly.
5. Reset temp password via API (to keep credential out of logs/screenshots), advance clock to `2026-11-27`, attempt login → refused with `Geçici şifrenizin süresi doldu. Platform yöneticisinden yeni bir geçici şifre isteyin.`.
6. Renew again via API, sign in → forced password change screen (`#/change-password`). Test short (`abc123`) and mismatched passwords → inline errors; set valid password → lands on manager home ([3](screens/J-SAAS-02-3.jpg)).
7. Profile → `Şifre Değiştir`: wrong current password → single inline error `Mevcut Şifre yanlış.` (no triple toast or `Bilgi:` prefix); valid change → `Başarılı: Şifreniz başarıyla güncellendi.`.

**Result:** Goal completed unaided.

## Ledger health
`pm_ledger_health.py check --site-id 3 --db sitepulse_journey_2 --json` (F5): **GREEN** (5 automated invariants PASS, 0 FAIL, 7 MANUAL).

## Scores
- **Execution 100/100**: goal unaided 40, exact numbers 30 (`Daire: 0`, `₺0,00`), automated ledger 15, console/network 15 (all `409`/`403`/`401`/`400` responses were intentional negative checks; `404 /api/v1/dev/users` is E2E harness setting).
- **Experience 93/100** (mean 4.71/5). Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence (fact unless noted) |
| --- | --- | --- |
| findability | 5 | Expired-password waiting-list button sits at top of admin home at `375×812` and opens `Geçici Şifre Yenile` directly |
| efficiency | 5 | One tap from waiting list to renewal confirmation |
| form_and_error_prevention | 5 | Confirmation dialog shows old and new email before changing login identity; step-up and password checks run inline |
| money_readability | 4 | Site edit header shows `#edit_site_totals` (`Daire: 0 · Tahakkuk: ₺0,00`); little money flow in this journey |
| feedback_and_states | 5 | Single clear error per invalid action (`Mevcut Şifre yanlış.`, `Bu e-posta adresi başka bir hesapta kullanılıyor.`), clear expiry message on login |
| copy_and_language | 4 | Plain Turkish throughout, nested `.).` and `Bilgi:` issues gone; expiry timestamp shows UTC `00:00` instead of Istanbul `03:00` |
| accessibility_and_layout | 5 | Fits cleanly at `375×812` with waiting-list action above search and filters |

## What would make each score a 5
- money_readability (4): Hide zero totals before first accrual or label "Henüz tahakkuk yok" inside the edit header too.
- copy_and_language (4): Render temporary-password expiry in `Europe/Istanbul` (`03:00`).

## Previous findings (`0f52fa11`)
- `#2259` (triple error / `Bilgi:` prefix on wrong current password, `.).` typo on duplicate email toast): **FIXED**.
- `#2261` UX7-1 (expired password waiting-list action): **FIXED**.
- `#2262` UX8-1 (site edit totals header): **FIXED**.
- `#2263` UX9-6 (confirm dialog showing old and new manager email): **FIXED**.

## Findings
- `#2332` (Low, fact): Temporary-password expiry renders `22.11.2026 00:00` (UTC midnight instead of `Europe/Istanbul` `03:00`).
- `#2334` (Low, judgment, UX polish): Site edit totals header shows `₺0,00` before first accrual instead of `Henüz tahakkuk yok`.

## Test-environment steps
- Used `POST /api/v1/auth/step-up` + `POST /api/v1/saas/sites/4/reset-admin-password` to capture throwaway temporary passwords into `/tmp/` without printing them or taking screenshots of the password screen (deleted afterwards). The UI renewal dialog, step-up checks, and one-time credentials screen were all exercised in Chromium first.

## Ambiguities
- Temporary-password expiry displays `22.11.2026 00:00` (UTC midnight rather than `Europe/Istanbul` `03:00`).

## Screenshots
- `screens/J-SAAS-02-1.jpg`: Email-change confirmation dialog showing old and new address (`1280×800`).
- `screens/J-SAAS-02-2.jpg`: Expired-password waiting-list button at `375×812`.
- `screens/J-SAAS-02-3.jpg`: Manager home after forced password change (`1280×800`).
