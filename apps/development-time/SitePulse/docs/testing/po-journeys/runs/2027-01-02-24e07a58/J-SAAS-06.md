# J-SAAS-06: Management company console across several sites

**Execution 100/100 · Experience 96/100 · Quadrant: Ship-ready**

Build `24e07a58`, SaaS admin, viewports `1280×800` and `375×812`, company `PO Test Yönetim A.Ş.` (id `1`, VKN `1234567890`) with sites `F5` (`id=3`) and `F2` (`id=2`), plus deleted uninvoiced company `PO Test Silinecek Şirket` (id `2`, VKN `9876543217`). Simulated clock `2026-12-02` (wall clock `2027-01-02T17:32+03:00`, `Europe/Istanbul`).

**Goal:** Register a management company, bind its sites, add a member, and bill the service fee.

## Steps
1. Open `Yönetim şirketleri` → `Şirket ekle`. Verify inline rejections for empty fields, short VKN (`12345`), bad check digit (`1234567891`), and duplicate VKN (`1234567890` → `409 Conflict`).
2. Create `PO Test Yönetim A.Ş.` (`1234567890`, `Kadıköy`, `Kadıköy, İstanbul`) via `Kaydet`.
3. Bind `SitePulse PM Test F5 63425917` (`₺5.000,00` + `%20` KDV) and `SitePulse PM Test F2 595ad95c` (`₺3.500,00` + `%20` KDV) via `Bağla`.
4. Add member `Journey Manager` (`pm.f1.yeni@sitepulse.test`) via `Ekle` → toast `Başarılı: Üye eklendi.`.
5. Run `Hizmet faturası düzenle` → select `Kasım 2026` → `Önizle` ([1](screens/J-SAAS-06-1.jpg)) → confirm `Faturaları kes` → toast `Başarılı: 2 fatura kesildi.`.
6. Open issued invoice 1 (`e-Arşiv · Kesildi`, ETTN `14c94c62-c45a-46f1-b849-6cd7b4a20c5f`, `Düzenleme tarihi: 02.01.2027`, `Matrah: ₺5.000,00`, `KDV: ₺1.000,00`, `Toplam: ₺6.000,00`).
7. Repeat `Hizmet faturası düzenle` for `Kasım 2026` → toast `Bilgi: Kasım 2026 için faturalanacak site yok (dönem zaten faturalanmış olabilir).`.
8. Update F2's monthly fee (`₺3.500,00 → ₺4.000,50`) via `Kaydet`; verify monthly total rises to `₺9.000,50` while issued invoices remain `₺10.200,00`.
9. Capture `375×812` mobile layout with both sites bound ([2](screens/J-SAAS-06-2.jpg)), then detach F2 (`Bağlantıyı kaldır`), verify totals drop to `₺5.000,00` / `₺19.845,00` (`Site sayısı 1`, `Bağımsız bölüm 7`), and capture `375×812` member/invoice/delete section ([3](screens/J-SAAS-06-3.jpg)).
10. Create uninvoiced `PO Test Silinecek Şirket` (VKN `9876543217`), delete it via `Şirketi sil` confirmation, and verify only `PO Test Yönetim A.Ş.` remains.

**Result:** Goal completed unaided.

## Numbers checked
| Check | Expected | Shown |
| --- | --- | --- |
| Total open receivables (F5 + F2) | `₺19.845,00 + ₺9.750,00 = ₺29.595,00` | `₺29.595,00` |
| Monthly service fees (initial) | `₺5.000,00 + ₺3.500,00 = ₺8.500,00` | `₺8.500,00` |
| Sites / units (initial) | `2` / `14` | `2` / `14` |
| Overdue flat counts (DB checked on `2026-12-02`) | F5: `4` flats (`7` overdue debts); F2: `0` flats (`6` debts due `2026-12-15`) | F5: `4 gecikmiş daire`; F2: `0 gecikmiş daire` |
| Kasım 2026 invoice F5 | `₺5.000,00 + ₺1.000,00 = ₺6.000,00` | `₺6.000,00` |
| Kasım 2026 invoice F2 | `₺3.500,00 + ₺700,00 = ₺4.200,00` | `₺4.200,00` |
| Monthly fees after F2 update (`4000,50`) | `₺9.000,50` (invoices unchanged `₺10.200,00`) | `₺9.000,50` (invoices `₺6.000,00` + `₺4.200,00`) |
| Totals after detaching F2 | Fees `₺5.000,00`, open `₺19.845,00`, `1` site, `7` units (invoices unchanged) | Same |

## Ledger health
`pm_ledger_health.py check --site-id 3 --db sitepulse_journey_2 --json` (F5): **GREEN** (5 automated invariants PASS, 0 FAIL, 7 MANUAL).

## Scores
- **Execution 100/100**: goal unaided 40, exact numbers 30, automated ledger 15, console/network 15 (`409` on duplicate VKN was intentional; one `401 GET /api/v1/saas/companies` occurred during pre-login navigation/reload).
- **Experience 96/100** (mean 4.86/5). Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence (fact unless noted) |
| --- | --- | --- |
| findability | 5 | `Yönetim şirketleri` sits directly on the landing screen |
| efficiency | 5 | Short flows with pickers and direct invoice preview |
| form_and_error_prevention | 5 | Inline VKN errors (empty, short, bad check digit, duplicate), invoice preview confirmation, and explicit action labels (`Kaydet`, `Bağla`, `Ekle`, `Önizle`) |
| money_readability | 5 | KPIs reconcile exactly, row amounts are labeled `Açık alacak: ₺19.845,00`, and `4 gecikmiş daire` counts distinct flats instead of debts |
| feedback_and_states | 4 | Member add, invoice issue, repeat-invoice check, and disabled delete reason all communicate clearly; binding a site and updating a fee show no confirmation toast |
| copy_and_language | 5 | Clear Turkish labels throughout; `Devam et` replaced; invoice date `02.01.2027` matches current `Europe/Istanbul` date (note: midnight-UTC window untested) |
| accessibility_and_layout | 5 | At `375×812`, site row figures stack cleanly on separate lines and `pm.f1.yeni@sitepulse.test` renders on one unbroken line |

## What would make each score a 5
- feedback_and_states (4): Show a success confirmation toast after binding a site and after updating a monthly service fee.

## Previous findings (`0f52fa11`)
- `#2264` UX10-10 (`Devam et` used to save/bind/add/preview): **FIXED** (`Kaydet`, `Bağla`, `Ekle`, `Önizle`).
- `#2262` UX8-1 (unlabeled row amount & `7 gecikmiş borç` counting debts): **FIXED** (`Açık alacak: ₺19.845,00`, `4 gecikmiş daire`).
- `#2263` UX9-1 (missing confirmation after adding member/issuing invoice): **PARTIALLY FIXED** (`Başarılı: Üye eklendi.` and `Başarılı: 2 fatura kesildi.` appear; site bind and fee update still give no toast).
- `#2266` UX12-2 (`375×812` separator run and mid-word email wrap): **FIXED** (stacked lines and unbroken email).
- `#2258` E1-3 (service-fee invoice UTC date shift between `00:00` and `03:00` Turkish time, closed): **UNTESTED TIME WINDOW** — wall clock during this check was `2027-01-02T17:32+03:00`, where UTC and `Europe/Istanbul` share the same calendar date (`02.01.2027`).

## Findings
- `#2333` (Low, fact, regression of `#2263`): Binding a site (`Site bağla` → `Bağla`) and updating a monthly service fee (`Ücreti güncelle` → `Kaydet`) still save silently with no confirmation toast.

## Suggestions
- Add invoice detail view with seller, buyer, and downloadable PDF.

## Ambiguities
- Invoice `Düzenleme tarihi` (`02.01.2027`) uses the wall clock rather than the simulated site clock (`2026-12-02`), consistent with the prior run.

## Screenshots
- `screens/J-SAAS-06-1.jpg`: Invoice preview confirmation for `Kasım 2026` (`1280×800`).
- `screens/J-SAAS-06-2.jpg`: Management company detail with both sites bound (`375×812`).
- `screens/J-SAAS-06-3.jpg`: Mobile view after detaching F2 showing unbroken member email, historical invoices, and disabled delete button (`375×812`).
