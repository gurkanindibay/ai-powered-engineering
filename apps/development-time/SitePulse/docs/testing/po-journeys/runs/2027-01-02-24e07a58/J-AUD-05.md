# J-AUD-05: Check year-end statements against the assembly decisions book

**Execution 100/100 · Experience 89/100 · Quadrant: Ship-ready**

Build `24e07a58`, preset `F2` (continuing from `J-AUD-02`: 2026 closed and signed by `Burak Şahin`, then approved and locked by Manager via `Mali yıl` → `Genel kurul kararı` on `06.01.2027` after advancing clock past the meeting time without rerunning `clock tick`), role `AUDITOR`, viewports `1280×800` and `375×812`.

**Goal:** Check year-end statements against the assembly decisions book.

## Steps
1. Before assembly decision (`2026 · Denetlendi`): download `Yıl sonu dosyasını indir` (`yil-sonu-2026.pdf`), open `Yıllık daire ekstreleri` ([1](screens/J-AUD-05-1.jpg)), open `A Blok D:1` (`Taslak`), download `Tüm daire ekstrelerini indir (PDF)` (`yil-sonu-daire-ekstreleri-2026.pdf`), inspect `A Blok D:1` at `375×812` ([2](screens/J-AUD-05-2.jpg)).
2. As Manager, record assembly approval decision (`Onayla ve kilitle`, `İbra edildi`, `06.01.2027`) with the confirmation dialog (`Yılı kilitlemeyi onaylayın`). Verified DB `fiscal_years.status = 'LOCKED'`, `fiscal_year_assembly_decisions` `decision_number = 1`, `outcome = APPROVED`.
3. Switch back to Auditor `Burak Şahin`, open `Mali yıl` → `2026` (`2026 · Kilitli`, `Karar #1 · 06.01.2027 · Onaylandı`), open `Yıllık daire ekstreleri` → `A Blok D:1` (`Kesinleşti`, `Karar #1` button) ([3](screens/J-AUD-05-3.jpg)), re-download `Tüm daire ekstrelerini indir (PDF)`, and open `Karar defteri` (`Karar 1: 2026 mali yılı hesaplarının onayı ve ibrası · Kabul edildi`).

**Result:** Goal reached unaided. Statements transitioned from `Taslak` to `Kesinleşti` with the linked `Karar #1`, and `Tüm daire ekstrelerini indir (PDF)` downloaded the actual 7-unit statements PDF (`yil-sonu-daire-ekstreleri-2026.pdf`), not the general assembly pack.

## Numbers verified
- **Year-end pack (`yil-sonu-2026.pdf`)**: `Toplam gelir (tahakkuk) ₺42.997,50` (`600 Aidat gelirleri ₺39.000,00` + `642 Gecikme tazminatı gelirleri (KMK 20) ₺3.997,50`), `Toplam gider ₺0,00`, `Net fark ₺42.997,50`.
- **Unit statements total (`Yıllık daire ekstreleri 2026`)**: `₺42.997,50` (`A-1..A-5` `₺6.615,00`, `A-6` `₺9.922,50`, `A-7` `₺0,00`).
- **A Blok D:1** (screen + draft/final PDF): opening `₺0,00`, accrued `₺6.000,00`, late fee `₺615,00`, adjustments `₺0,00`, paid `₺0,00` (payment was made `05.01.2027`), closing `₺6.615,00`.

## Ledger health
`pm_ledger_health.py check --site-id 1 --db sitepulse_journey_1 --json`: **GREEN** (5 automated invariants PASS: I1, I4, I6, I10, I11; 0 FAIL; 7 MANUAL).

## Scores
- **Execution 100/100**: goal completed unaided 40, exact numbers 30 (screen + both PDFs + DB), automated ledger invariants 15, console/network 15 (no unexpected errors during auditor walk).
- **Experience 89/100** (mean 4.57/5). Quadrant: **Ship-ready**.

| Dimension | 1-5 | Evidence (fact unless noted) |
| --- | --- | --- |
| findability | 5 | `Yıl sonu dosyasını indir`, `Yıllık daire ekstreleri`, `Yıl sonu denetim raporu`, and `Karar defteri` sit together on `Mali yıl` |
| efficiency | 5 | Finalized statement links directly to `Karar #1` (`#fiscal_year_statement_decision_link`) |
| form_and_error_prevention | 5 | Read-only auditor view; Manager decision form had neither approve nor reject preselected and asked confirmation before locking |
| money_readability | 5 | Holder name (`Malik: Ayşe Kaya`) shown on statement card; totals match across screen and both PDFs |
| feedback_and_states | 4 | Clear `Taslak` → `Kesinleşti` states and explanatory text; download toast wording was not inspected in the tree snapshot |
| copy_and_language | 4 | Plain Turkish and accurate draft/finalized wording; `Karar defteri` button appears twice on the `Mali yıl` screen |
| accessibility_and_layout | 4 | Cards fit cleanly at `375×812`; two `Karar defteri` buttons add minor visual clutter |

## What would make each score a 5
- feedback_and_states (4): Confirm filename clearly on each PDF download.
- copy_and_language (4) / accessibility_and_layout (4): Keep one `Karar defteri` button on the `Mali yıl` screen instead of duplicating it under the explanatory sentence.

## Previous findings (`0f52fa11`)
- `#2260` G1-8 (`Tüm daireleri indir (PDF)` returned year-end assembly pack): **FIXED** — button is renamed `Tüm daire ekstrelerini indir (PDF)` and downloads `yil-sonu-daire-ekstreleri-2026.pdf` containing all 7 flat statements (`– Genel kurul kararına kadar taslak` before decision, `– Kesinleşmiş` after).
- `#2261` UX7-9 (decision book button beside statements + link from statement): **FIXED**.
- `#2262` UX8-2 (holder name on statement): **FIXED**.
- `#2265` UX11-1 (draft until assembly decides): **FIXED**.
- `#2259` F1-3 / `#2263` UX9-6 (Manager assembly decision form has no `(Y4)`/`(Y6)` codes and no preselected radio): **FIXED** (observed during setup).

## Findings
- `#2334` (Low, fact, UX polish): Duplicate `Karar defteri` button on `Mali yıl` screen.

## Test-environment steps
- Continuation of `J-AUD-02`'s F2 stack (with `fiscal_years` 2026 set to `CLOSING` in E2E mode prior to closing).
- Advanced clock from `2027-01-05` to `2027-01-06` without running `clock tick` so meeting time passed before recording the assembly decision.
- Manager's `Kararı kaydet` recorded `Karar 1` directly on `Mali yıl`; the draft meeting created earlier in `Kurul toplantıları` was not used for voting.

## Ambiguities
- None new (note: `Karar 1` detail page was not expanded inside `Karar defteri`; its summary row and DB row were verified).

## Screenshots
- `screens/J-AUD-05-1.jpg`: `Yıllık daire ekstreleri 2026` list (`1280×800`).
- `screens/J-AUD-05-2.jpg`: `A Blok D:1` draft annual statement (`375×812`).
- `screens/J-AUD-05-3.jpg`: `A Blok D:1` finalized annual statement with `Karar #1` link (`1280×800`).
