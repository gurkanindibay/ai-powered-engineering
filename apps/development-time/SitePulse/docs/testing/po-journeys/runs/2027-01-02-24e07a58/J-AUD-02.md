# J-AUD-02: Sign the audit report and see that it is recorded

**Execution 100/100 · Experience 93/100 · Quadrant: Ship-ready**

Build `24e07a58`, preset `F2` (Burak Şahin assigned as `Denetçi` through Manager UI; Sep–Dec 2026 accrued via UI moving the simulated clock strictly forward `2026-09-01` → `10-01` → `11-01` → `12-01` → `2027-01-05` + `clock tick`; A-1 and A-2 paid `₺6.665,00` each via UI on `05.01.2027` after `clock tick`; all four 2026 months closed on screen; `fiscal_years` 2026 set to `CLOSING` via SQL + backend state reload because the E2E stack does not transition `fiscal_years` on `clock tick` — see `#2322`; year 2026 closed on screen by Manager), role `AUDITOR`, viewports `1280×800` and `375×812`.

**Goal:** Sign the audit report and see that it is recorded.

## Steps
1. Switch Burak Şahin from resident view to `Denetçi` via Profile → `Görevlerim`.
2. Open `Mali yıl` → `2026` → `Yıl sonu denetim raporu` at `1280×800` ([1](screens/J-AUD-02-1.jpg)) and `375×812` ([2](screens/J-AUD-02-2.jpg)).
3. Click `İmzala` (opens `İmza onayı`: "Denetim raporu onayınızla imzalanacak."), cancel to inspect `Farklı görüş veya not ekle` ("Denetim raporunu imzala" with `Görüşünüz` dropdown and optional summary), return, click `İmzala` → confirm (`#fiscal_year_audit_confirm`) ([3](screens/J-AUD-02-3.jpg)).
4. Click `Denetim raporunu indir` and extract text with `pdftotext`.

**Result:** Goal reached unaided in the auditor role. Status chip switched from `İmza bekliyor` to `İmzalandı` with toast `Başarılı: Rapor imzalandı.`, signer details `Burak Şahin Denetçi · Onay · 05.01.2027 00:00`, and database `fiscal_years.status = 'AUDITED'` (`snapshot_version = 1`). All figures match across the close wizard, Mali yıl screen, report screen, and downloaded PDF (`denetim-raporu-2026.pdf`).

## Numbers verified
- **2026 principal dues**: 5 flats × ₺1.500,00 × 4 months + 1 large flat × ₺2.250,00 × 4 months = `₺39.000,00`.
- **2026 late fees accrued through `2026-12-31`** (`late_fee_accruals` sum): `₺3.997,50`.
- **Total accrued income (`Toplam gelir (tahakkuk)`)**: `₺42.997,50` (screen, close summary, PDF, and DB match exactly).
- **Expenses / Reserve**: `₺0,00` / `₺0,00`; **Net difference**: `₺42.997,50`.
- **Unit debts as of `2026-12-31`**: 6 debtor flats totaling `₺42.997,50` (A-1..A-5 `₺6.615,00`, A-6 `₺9.922,50`; A-1 and A-2 paid on `05.01.2027` after year end so they show `0 gün` overdue and still appear in the 2026 year-end snapshot).

## Ledger health
`pm_ledger_health.py check --site-id 1 --db sitepulse_journey_1 --json`: **GREEN** (5 automated invariants PASS: I1, I4, I6, I10, I11; 0 FAIL; 7 MANUAL).

## Scores
- **Execution 100/100**: goal completed unaided as auditor 40 (note: year-start `CLOSING` transition required the E2E SQL setup documented below and tracked in `#2322`), exact numbers 30, automated ledger invariants 15, console/network 15 (zero errors during auditor walk; `404 GET /api/v1/dev/users` on the login screen is the E2E harness setting).
- **Experience 93/100** (mean 4.71/5). Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence (fact unless noted) |
| --- | --- | --- |
| findability | 5 | `Yıl sonu denetim raporu` sits at the top of the `Mali yıl` screen beside `Karar defteri` |
| efficiency | 5 | Direct `İmzala` button opens a single confirmation; `Farklı görüş veya not ekle` is right beside it |
| form_and_error_prevention | 5 | Explicit `İmza onayı` confirmation before signing; dissent/note flow separates opinion selection |
| money_readability | 4 | On screen it says `Toplam gelir (tahakkuk)`, but the PDF still labels it `Toplam gelir` without `(tahakkuk)` |
| feedback_and_states | 5 | Chip switches to `İmzalandı` with signer, role, opinion, and timestamp; toast reads `Başarılı: Rapor imzalandı.` |
| copy_and_language | 4 | `(Y3)` removed and warnings titled `Kabul edilen uyarılar`; timestamp shows `05.01.2027 00:00` (UTC midnight instead of Istanbul `03:00` seen earlier) and PDF heading says `Denetim kurulu imzaları ve şerh notları` for a single auditor |
| accessibility_and_layout | 5 | Figures and warnings are grouped into labelled `Rakamlar` and `Kabul edilen uyarılar` cards; wraps cleanly at `375×812` |

## What would make each score a 5
- money_readability (4): Label `Toplam gelir` as `Toplam gelir (tahakkuk)` in the PDF to match the screen.
- copy_and_language (4): Render signature timestamps in Europe/Istanbul time (`03:00`) and singularize the heading for a sole auditor.

## Previous findings (`0f52fa11`)
- `#2259` F1-3 (raw `(Y3)` in audit report PDF title): **FIXED** (`2026 DENETİM RAPORU`).
- `#2261` UX7-17 (sign from report screen with one confirmation): **FIXED** (`İmzala` → `İmza onayı`).
- `#2262` UX8-2 (`Toplam gelir (tahakkuk)`): **FIXED** on screen; still plain `Toplam gelir` in PDF.
- `#2263` UX9-1 (success toast after signing): **FIXED** (`Başarılı: Rapor imzalandı.`).
- `#2265` UX11-2 (`Kabul edilen uyarılar`): **FIXED** on screen and PDF.
- `#2266` UX12-3 (grouped cards at 375 px): **FIXED**.

## Findings
- `#2322` (confirmed context): Even with `Burak Şahin` assigned as `Denetçi` and all 4 months of 2026 closed, running `pm_workbench.py clock tick` at `2027-01-05` left `fiscal_years` empty (`0 rows`) and no `Yıl sonu kapanışını başlat` button appeared until the row was inserted as `CLOSING` and state reloaded. This resolves the ambiguity in `#2322`: the missing auditor was not the cause.
- `#2332` (Low, fact): Auditor signature timestamp rendered `05.01.2027 00:00` (UTC midnight instead of `Europe/Istanbul` `03:00`).
- `#2333` (Low, fact, regression of `#2262`): Audit report PDF still labels `Toplam gelir` without `(tahakkuk)` and uses plural `Denetim kurulu imzaları ve şerh notları` for a sole auditor.

## Test-environment steps
- `fiscal_years` row for site 1 year 2026 was inserted directly with `status = 'CLOSING'` and backend state reloaded via `POST /api/e2e/reload-state` because the E2E stack disables the background year-start job.
- Did not submit an empty dissent form (tested cancelling out of `Farklı görüş veya not ekle`).

## Ambiguities
- Signature timestamp rendered as `05.01.2027 00:00` under the simulated clock (`Europe/Istanbul` is UTC+3, so this appears to display UTC midnight from the E2E clock date).
- `#2322` ambiguity resolved factually: assigning an auditor does not make the year-end start action appear on an `OPEN` year in E2E mode.

## Screenshots
- `screens/J-AUD-02-1.jpg`: Audit report screen at `1280×800` before signing.
- `screens/J-AUD-02-2.jpg`: Audit report screen at `375×812`.
- `screens/J-AUD-02-3.jpg`: Signed audit report screen (`İmzalandı` + success toast).
