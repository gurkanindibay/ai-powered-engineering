# Epic: Payment Tracking, Dual-Ledger Treasury & Delinquency Management

> **Epic ID:** EPIC-09  
> **Module:** `backend-rust`, `flutter-ui`, `flutter-domain`, `postgres-db`  
> **Bounded Context:** `Treasury & Billing Context` (Integrated with `Property & Occupancy Registry Context`)  
> **Status:** IN PROGRESS (6 / 12 Stories Completed; `STORY-09-03` and `09-08`..`09-12` implemented in backend/DB with 8 `@pending` scenarios)  
> **Target Audience:** `SITE_MANAGER`, `HOME_OWNER`, `HOME_RESIDENT`, `AUDITOR`, `ACCOUNTANT`, `SAAS_ADMIN` (debtor types: `OWNER`, `TENANT`)  
> **Governing Standards:** Kat Mülkiyeti Kanunu (634 Sayılı KMK Madde 20 & 22), Türk Borçlar Kanunu (TBK Madde 83 & 314), GAAP Dual-Ledger Accounting, TCMB FAST / Açık Bankacılık Standartları  
> **Invariants:** Strict decimal precision (`NUMERIC(15, 2)` / `rust_decimal::Decimal`), English-only code identifiers, zero floating-point arithmetic, immutable collection ledger.

---

## 1. Epic Overview & Architectural Purpose

While **EPIC-07** provided the bank integration infrastructure (*Sanal IBAN allocation, bank statement parsers, and periodic dues batch accruals*), **EPIC-09** establishes the dedicated **Treasury & Billing Context** for end-to-end payment tracking, multi-channel payment ingestion, dual-ledger sub-accounts (*Cari Hesap* for Owner vs Tenant), automated FIFO allocation, delinquency/aging analysis, inter-ledger transfers, and official payment receipt generation.

This module operates in strict coordination with the **Property & Occupancy Registry Context** (EPIC-08 / `OwnersResidentsModulePage`):
- It consumes occupancy lifecycle events (*Move-In, Move-Out, Vacancy, Ownership Transfer*) to target operational vs capital dues.
- It tracks distinct debtor sub-ledgers so that tenants are only liable for operational dues during their tenancy window, while property owners maintain legal statutory guarantees and capital dues liabilities.
- It supports third-party payments where a tenant pays capital dues (*Demirbaş*) on behalf of their landlord with automatic rent-offset receipts.
- It provides an inter-ledger transfer mechanism (*"Avansı Demirbaşa Aktar"*) for surplus funds.
- It provides Site Managers and Residents with unified payment visibility, real-time filtering, debt aging, and exportable payment receipts (`#TAH-2026-XXXX`).

---

## 2. Bounded Context Architecture & Visual Diagrams

### 2.1 Strategic Context Map & Domain Boundaries

```mermaid
flowchart TD
    subgraph Upstream ["PROPERTY REGISTRY & OCCUPANCY CONTEXT (Upstream - U)"]
        Site[Site Aggregate]
        Block[Block Entity]
        Unit[Unit Aggregate Root]
        Person[Person Entity]
        Occupancy[UnitOccupancy Entity]
        Household[HouseholdMember Value Object]
        
        Site --> Block --> Unit
        Unit --> Occupancy
        Occupancy --> Person
        Occupancy --> Household
    end

    subgraph Downstream ["TREASURY & BILLING CONTEXT (Downstream - D)"]
        subgraph Channels ["Tahsilat Kanalları (Payment Ingestion)"]
            SanalIban["Sanal IBAN (FAST Webhooks)"]
            BankStmt["Banka Ekstresi (Excel/MT940)"]
            OnlinePos["Online Kredi Kartı / POS"]
            ManualCash["Elden / Nakit Tahsilat Makbuzu"]
        end

        subgraph CoreTreasury ["Finans & Cari Hesap Motoru"]
            PaymentEntry[PaymentEntry Aggregate Root]
            AllocationEngine[TBK 101 -> 102 -> 100 Dağıtım Motoru]
            SubLedger[Çift Defter: Kiracı Cari vs Malik Cari]
            PenaltyEngine[KMK %5 Gecikme Tazminatı Motoru]
            ReceiptVoucher[Resmi Tahsilat Makbuzu #TAH-XXXX]
            AdvanceLedger[Avans Bakiye Rezervuarı]
            InterLedgerEngine[Cari Hesaplar Arası Virman Motoru]
        end

        Channels --> PaymentEntry
        PaymentEntry --> AllocationEngine
        AllocationEngine --> SubLedger
        AllocationEngine --> PenaltyEngine
        AllocationEngine --> AdvanceLedger
        AllocationEngine --> ReceiptVoucher
        AdvanceLedger -. "Avansı Demirbaşa Aktar" .-> InterLedgerEngine
        InterLedgerEngine --> SubLedger
    end

    Upstream -- "Domain Events (Published Language - PL)
    • UnitOccupancyChangedEvent
    • ResidentMoveOutEvent
    • PropertyOwnershipTransferredEvent" --> ACL["Anti-Corruption Layer (ACL)
    Customer-Supplier Relationship"]
    
    ACL --> CoreTreasury
```

---

### 2.2 Payment Payer & Intent Detection Decision Tree (NLP Keyword Matching)

When a payment is ingested from bank statements or FAST webhooks, the system resolves both the unit and the payer's liability intent:

```mermaid
flowchart TD
    Inflow[Gelen Para Transferi] --> Channel{Ödeme Kanalı}

    Channel -- Sanal IBAN (Daireye Özel) --> UnitKnown[Daire ID %100 Biliniyor]
    Channel -- Ana Site IBAN'ı --> RegexUnit[Açıklamadan Regex ile Daire Çözümle]
    Channel -- Mobil Uygulama --> AuthUnit[Giriş Yapan Sakin Bilgisi Alınır]

    UnitKnown & RegexUnit & AuthUnit --> PayerIdentity{Gönderen Kişi Kim?}

    PayerIdentity -- Kat Maliki Adı / IBAN'ı --> OwnerFlow[Kat Maliki Carisine Yönlendir]
    PayerIdentity -- Hane Sakini Adı --> TenantFlow[Kiracı İşletme Carisine Yönlendir]
    PayerIdentity -- Kiracı Adı / IBAN'ı --> KeywordCheck{Açıklamada Anahtar Kelime Var mı?}

    KeywordCheck -- 'DEMİRBAŞ', 'ASANSÖR', 'ÇATI', 'MALİK ADINA' --> CapitalOverride[Kiracı Malik Adına Demirbaş Ödüyor!<br>Borç Türü: CAPITAL_DUES<br>Kira Mahsup Dekontu Üret]
    KeywordCheck -- 'AİDAT', 'KİRA' veya Belirsiz --> TenantDues[Kiracı İşletme Aidatına Mahsup Et<br>Borç Türü: OPERATIONAL_DUES]

    OwnerFlow --> SettleCapital[1. Varsa Gecikme Zammı -> 2. Demirbaş -> 3. Avans]
    CapitalOverride --> SettleOwnerCapital[Malikin Açık Demirbaş Borcunu Kapat]
    TenantDues --> SettleTenant[1. Gecikme Zammı -> 2. En Eski Aidat -> 3. Avans]
```

---

### 2.3 Inter-Ledger Advance-to-Capital Offset Workflow (Virman)

When a tenant sends funds that exceed their operational dues, creating a debtor-scoped advance balance (`advance_balances` + `advance_ledger_entries`, with post-exit/transfer holds in `person_advance_holds`), the resident can submit an inter-ledger virman request (`POST /api/v1/residents/{unit_id}/virman-requests`) for Site Manager approval (`POST /api/v1/resident-requests/virman/{id}/decide`), or the Site Manager can execute a direct inter-ledger virman (`POST /api/v1/payments/inter-ledger-transfer`) to settle the landlord's capital dues:

```mermaid
sequenceDiagram
    autonumber
    actor Tenant as Kiracı (Canan Kaya)
    actor Owner as Kat Maliki (Selim Evsahibi)
    actor Manager as Site Yöneticisi
    participant Engine as Inter-Ledger Virman Motoru
    participant Ledger as Çift Defter (Cari Hesap)
    participant Receipt as Makbuz Servisi (#TAH-XXXX)

    Note over Tenant,Owner: Senaryo: Ev sahibi kiracıya "Demirbaşı sen öde, kiradan düş" demiştir.
    Tenant->>Ledger: Kiracı ₺4.400 gönderdi (₺1.400 Aidat kapandı, ₺3.000 Avans kaldı)
    Ledger-->>Manager: Bildirim: Daire 14'te ₺3.000 Kiracı Avansı ve ₺3.000 Malik Demirbaş Borcu var!
    
    alt Yönetici Doğrudan Virman (LedgerManageAll)
        Manager->>Engine: POST /api/v1/payments/inter-ledger-transfer
    else Kiracı Virman Talebi + Yönetici Onayı (FinanceManage)
        Tenant->>Manager: POST /api/v1/residents/{unit_id}/virman-requests
        Manager->>Engine: POST /api/v1/resident-requests/virman/{id}/decide (Approve)
    end

    Engine->>Ledger: advance_balances (TENANT) -= ₺3.000,00 (advance_ledger_entries VIRMAN_DEBIT)
    Engine->>Ledger: Kat Maliki Asansör Demirbaş Borcu = PAID (Ödendi)
    Engine->>Receipt: Üret: Resmi Kira Mahsup Dekontu (#TAH-2026-000481)
    Receipt-->>Tenant: İndirilebilir PDF Dekont: "Malik adına ödenmiştir (KMK 22)"
    Receipt-->>Owner: SMS / Bildirim: "Demirbaş borcunuz kiracınız tarafından kapatıldı."
```

---

### 2.4 Mülk Devri (Ev Satışı) ve Kiracı Tahliyesi Yaşam Döngüsü

```mermaid
stateDiagram-v2
    direction TB
    
    state "1. Normal Kiracılı Oturum" as Rented {
        İşletmeAidatı --> Kiracı_Selin
        DemirbaşAidatı --> Malik_Ahmet
    }

    state "Olay: Ev Sahibi Evi Sattı (Tapu Devri)" as OwnerSale {
        DevirTarihiGirilir : 28.10.2026
        EskiMalikBorcuDondurulur : Devir öncesi borçlar Ahmet'te kalır
        YeniMalikTanımlanır : units.owner_person_id = Mehmet
        KiracıKiraSözleşmesiDevamEder : Kiracı Selin oturmaya devam eder
    }

    state "Olay: Kiracı Daireyi Boşalttı (Tahliye)" as TenantMoveOut {
        ÇıkışBakiyesiDondurulur : unit_occupancies.exit_balance = ₺1.400
        DaireBoşYapılır : units.occupancy_status = VACANT
        GelecekAidatlarMalikeDöner : KMK 20 gereği boş dönem aidatı malik öder
    }

    Rented --> OwnerSale : Malik Evi Sattı
    Rented --> TenantMoveOut : Kiracı Taşındı
    OwnerSale --> Rented : Yeni Malik İle Devam
    TenantMoveOut --> Rented : Yeni Kiracı Taşındı (Sıfır Bakiye İle)
```

---

## 3. User Stories & Acceptance Criteria

### STORY-09-01: Unified Payment Inflow Stream & Multi-Channel Transaction Ledger
- **Status:** `COMPLETED`
- **Epic Ref:** `EPIC-09` | **Task Ref:** `task-15`
- **Description:** Provide a centralized payment tracking stream aggregating payments from all channels:
  1. Flat-Specific Virtual IBAN (FAST webhooks)
  2. Reconciled Bank Statements (Excel, MT940, CSV)
  3. Direct Credit Card / Online POS
  4. Manual Cash / Bank Transfer receipts entered by Site Manager.
  The stream allows instant filtering by Date Range, Block & Unit, Debtor Type (`TENANT` vs `OWNER`), Payment Channel, and Settlement Status.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Filter payment stream by tenant payments for current month
    Given the site manager opens the "Ödeme Takibi" (Payment Tracking) module
    When filtering by period "Ekim 2026" and debtor type "TENANT"
    Then the system lists all verified tenant payments
    And displays total collected amount, collection rate, and channel distribution breakdown
    And clicking any payment opens the detailed allocation breakdown dialog
  ```

Executable scenarios: [`STORY-09-01-unified-payment-stream.feature`](../features/EPIC-09/STORY-09-01-unified-payment-stream.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-09-02: Dual-Ledger FIFO Payment Allocation & KMK Interest Settlement Engine
- **Status:** `COMPLETED`
- **Epic Ref:** `EPIC-09` | **Task Ref:** `task-16`
- **Description:** When a payment is delivered (or confirmed manually), the allocation engine (`backend/src/services/payment_tracking_service/payment_recording.rs`) settles outstanding obligations for the settling debtor according to Kat Mülkiyeti Kanunu (KMK Article 20) and Turkish Code of Obligations (**TBK 101 → TBK 102 → TBK 100**):
  1. **TBK 101 (Designated Liabilities First):** Any liabilities explicitly designated by the payer are settled first, each using the **TBK 100** waterfall (accrued KMK 20 delay penalty first, then principal).
  2. **TBK 102 (Oldest Open Liabilities):** Any remaining funds settle the settling debtor's other open liabilities oldest due-date first, each using **TBK 100** (penalty, then principal).
  3. **Surplus:** Any remaining balance is credited to the settling debtor's advance reservoir (`advance_balances` + `advance_ledger_entries`, with post-exit/title-transfer holds in `person_advance_holds`, `V52__person_advance_holds.sql`).
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Settle delay penalty first, then oldest dues, then credit surplus as advance
    Given Unit "A Blok D:14" has an overdue operational due of ₺1.400,00 with ₺23,33 delay penalty
    When a payment of ₺2.000,00 is received via Sanal IBAN
    Then ₺23,33 is allocated to clear the delay penalty
    And ₺1.400,00 is allocated to settle the principal dues liability (Status = PAID)
    And the surplus of ₺576,67 is credited to the settling debtor's advance balance (advance_balances / advance_ledger_entries)
    And the payment allocation audit record reflects the TBK 101/102/100 distribution
  ```

Executable scenarios: [`STORY-09-02-fifo-allocation-engine.feature`](../features/EPIC-09/STORY-09-02-fifo-allocation-engine.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-09-03: Real-Time Debt Aging, Delinquency Tracking & Sub-Ledger (Cari Hesap) Ekstresi
- **Status:** `IN PROGRESS` (Core aging & statement implemented; `@SC-09-03-03` is `@pending`)
- **Epic Ref:** `EPIC-09` | **Task Ref:** `task-18`
- **Description:** Provide an itemized, printable Sub-Ledger (*Cari Hesap Ekstresi*) separate for the Tenant and the Property Owner, alongside an interactive Debt Aging report (*Borç Yaşlandırma Raporu*) segmented into:
  - Vadesi Gelmemiş (Current / Not due)
  - 1 - 30 Gün Gecikmede (Mild delinquency, 5% interest accrual)
  - 31 - 60 Gün Gecikmede (Notice issued / İhtar aşaması)
  - 60+ Gün Gecikmede (Legal enforcement ready / KMK Madde 20 İcra Takibi).
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Generate itemized Cari Hesap Ekstresi for Tenant
    Given Tenant "Canan Kiracı" in "B Blok D:99"
    When the Site Manager requests the tenant sub-ledger statement
    Then the statement only includes operational dues, payments made by Canan, and delay interest
    And excludes capital dues assessed to the Property Owner
    And displays the net balance with statutory interest breakdown
  ```

Executable scenarios: [`STORY-09-03-debt-aging-and-sub-ledger.feature`](../features/EPIC-09/STORY-09-03-debt-aging-and-sub-ledger.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-09-04: Official Digital Payment Receipt Generation (`#TAH-2026-XXXX`) & Voucher Export
- **Status:** `COMPLETED`
- **Epic Ref:** `EPIC-09` | **Task Ref:** `task-17`
- **Description:** Every settled payment transaction automatically generates a legally compliant, sequentially numbered Digital Payment Receipt (*Tahsilat Makbuzu* / *Dekont* with unique sequence `#TAH-YYYY-XXXXXX`). The receipt includes:
  - Site Title & Potential Tax Number (*Site Vergi Kimlik No*)
  - Payer Name, Unit Identifier, Debtor Role (`Kat Maliki` / `Kiracı`)
  - Payment Method, Date/Time, Reference Code
  - Itemized Allocation (*Hangi aya ve gidere mahsup edildiği*)
  - Digital verification hash / QR code for fraud prevention
  - Print & PDF download options in mobile and web clients.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Issue sequential payment receipt upon settlement
    Given a successful dues payment of ₺1.423,33 for "A Blok D:14"
    When the payment is recorded in the collection ledger
    Then a receipt record is created with sequence code "TAH-2026-000142"
    And the resident can view and download the official receipt in Papara-style fullscreen view
    And the receipt includes the site tax ID and itemized dues breakdown
  ```

Executable scenarios: [`STORY-09-04-payment-receipts.feature`](../features/EPIC-09/STORY-09-04-payment-receipts.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-09-05: Occupancy Lifecycle Financial Settlement & Move-Out Frozen Balance Handover
- **Status:** `COMPLETED`
- **Epic Ref:** `EPIC-09` | **Task Ref:** `task-19`
- **Description:** When a resident moves out (triggered in `OwnersResidentsModulePage` or via Move-Out flow), the Treasury module executes an automated financial settlement:
  1. Computes final closing balance of tenant up to move-out date.
  2. Closes tenant's active billing session and stamps exit balance on `unit_occupancies.exit_balance`.
  3. Freezes historical receivables without deleting them.
  4. Automatically shifts future recurring operational dues liabilities to Property Owner while unit is `VACANT`.
  5. Joint owner liability for tenant operational dues under KMK Art. 22 is tracked automatically via `dues_liability_joint_owners` (`V47__tenant_joint_liability_owners.sql`) and surfaced on the resident statement (`backend/src/services/resident_statement.rs`) without requiring a manual guarantor transfer on move-out.
  6. **Four-Eyes Advance Exit Settlements (`V39`):** Any remaining advance balance of a departing resident is disposed only via an explicit, four-eyes `advance_exit_settlements` request (`PAYOUT` recorded in `advance_exit_disbursements`, or `TRANSFER` to the other debtor role) via `POST /api/v1/site-admin/units/{unit_id}/advance-exit-settlements`, `GET /api/v1/site-admin/advance-exit-settlements`, and `POST /api/v1/site-admin/advance-exit-settlements/{id}/decide`. Exit settlements are blocked while the departing debtor still holds unpaid frozen exit dues.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Move-out freezes tenant balance and shifts recurring accrual to owner
    Given Tenant "Zeynep Kaya" vacates "B Blok D:12" with ₺1.400,00 unpaid dues
    When the move-out action is finalized in the property registry
    Then Zeynep Kaya's sub-ledger is frozen with ₺1.400,00 outstanding
    And subsequent monthly operational dues are automatically billed to the Property Owner
    And past payment receipts remain attributed to Zeynep Kaya
  ```

Executable scenarios: [`STORY-09-05-move-out-settlement.feature`](../features/EPIC-09/STORY-09-05-move-out-settlement.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-09-06: Tenant Paying Capital Dues On Behalf of Landlord & Automated Rent Offset (Kiracının Malik Adına Demirbaş Ödemesi)
- **Status:** `COMPLETED`
- **Epic Ref:** `EPIC-09` | **Task Ref:** `task-16`, `task-17`
- **Description:** Under Turkish lease agreements and KMK Art. 22, landlords frequently request tenants to pay capital/fixture assessments (*Demirbaş*) on their behalf and deduct the amount from their rent. The system must support this workflow through three coordinated paths:
  1. **NLP Keyword Intent Extraction:** When a tenant's transfer contains keywords like `"DEMİRBAŞ"`, `"ASANSÖR"`, `"ÇATI"`, `"MANTOLAMA"`, or `"MALİK ADINA"`, route the funds to settle the owner's `CAPITAL_DUES` liability rather than operational dues.
  2. **Inter-Ledger Advance Offset ("Avansı Demirbaşa Aktar"):** Direct inter-ledger virman (`POST /api/v1/payments/inter-ledger-transfer`) requires `LedgerManageAll` (Site Manager only); tenants/residents submit **virman requests** (`POST /api/v1/residents/{unit_id}/virman-requests` in `flutter/lib/ui/payments/resident_self_service.dart`) that await Site Manager approval (`GET /api/v1/resident-requests/virman`, `POST /api/v1/resident-requests/virman/{id}/decide`, requiring `FinanceManage`) with full audit logging.
  3. **Official Rent-Deduction Receipt:** Generate an official receipt (`#TAH-YYYY-XXXXXX`) that explicitly declares: *“Payer: Tenant (Canan Kaya), Debtor: Property Owner (Selim Evsahibi), Purpose: Capital Elevator Assessment under KMK Art. 22 (Eligible for rent offset)”*.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Tenant pays elevator fixture fee on behalf of landlord
    Given Unit "A Blok D:14" has Tenant "Canan Kaya" and Owner "Selim Evsahibi"
    And Selim Evsahibi has an outstanding CAPITAL_DUES assessment of ₺3.000,00 for "Asansör Revizyonu"
    When Canan Kaya transfers ₺3.000,00 with description "A Blok D:14 Asansör Demirbaş"
    Then the system identifies CAPITAL_DUES intent from the keyword
    And allocates ₺3.000,00 to Selim Evsahibi's capital dues liability (Status = PAID)
    And issues official receipt #TAH-2026-000481 stating "Ödeyen: Canan Kaya (Kiracı), Adına Ödenen: Selim Evsahibi (Kat Maliki)"
    And Canan Kaya's tenant operational dues balance remains unchanged
  ```

Executable scenarios: [`STORY-09-06-tenant-pays-capital-on-behalf.feature`](../features/EPIC-09/STORY-09-06-tenant-pays-capital-on-behalf.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-09-07: Change of Ownership (Property Sale) & Title Deed Financial Handover (Tapu Devri ve Mülk Satış Kapanışı)
- **Status:** `COMPLETED`
- **Epic Ref:** `EPIC-09` | **Task Ref:** `task-19`
- **Description:** When an apartment is sold to a new owner, the system must separate past liabilities from future assessments according to the legal deed transfer date:
  1. **Historical Ledger Freezing:** All capital dues and uncollected debts accrued prior to the transfer date remain attributed to the Previous Owner (`Old Owner`).
  2. **New Owner Assignment:** The new owner is bound to `units.owner_person_id` starting from the deed transfer date.
  3. **Tenancy Preservation:** If an active tenant resides in the unit, their lease, deposit notes, and operational dues schedule continue seamlessly without interruption.
  4. **Subsequent Assessments:** All future capital levies and any vacant-period operational dues are automatically debited to the New Owner.
  5. **Person-Scoped Advance Holds (`V52`):** Any remaining seller advance at title transfer moves out of the unit's role bucket into `person_advance_holds` (mirrored in `advance_ledger_entries.person_id` with `TITLE_TRANSFER_HOLD` / `TITLE_TRANSFER_DEBIT`) so the buyer starts with zero advance and the seller's funds stay held until an approved `V39` exit payout or transfer.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Property ownership transfer freezes old owner balance and binds new owner
    Given Unit "B Blok D:10" is owned by "Ahmet Yılmaz" with ₺2.500,00 unpaid capital dues
    When the Site Manager registers a Title Deed Transfer to "Burak Demir" effective 2026-10-28
    Then Ahmet Yılmaz's sub-ledger is frozen with ₺2.500,00 historical capital liability
    And Burak Demir is assigned as current Property Owner starting 2026-10-28 with ₺0,00 initial balance
    And all future capital dues and vacant period charges are billed to Burak Demir
    And active tenant records and operational dues remain unaffected
  ```

Executable scenarios: [`STORY-09-07-change-of-ownership.feature`](../features/EPIC-09/STORY-09-07-change-of-ownership.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-09-08: Per-Unit Monthly Tariff Override & Bulk Tariff Correction
- **Status:** `IN PROGRESS` (Implemented in backend/DB via `V51`; `@SC-09-08-01` and `@SC-09-08-02` are `@pending`)
- **Epic Ref:** `EPIC-09` | **Migrations:** `V51__unit_monthly_tariff_override.sql`
- **Description:** Support explicit per-unit monthly dues overrides (`units.monthly_tariff_override`, `NUMERIC(15, 2) > 0`) with deterministic accrual precedence (`operating-budget share > unit override > house-type tariff`), and provide a four-eyes bulk tariff correction workflow (`POST /api/v1/billing-periods/{id}/bulk-tariff-correction` via `bulk_tariff_correction_service.rs`) to adjust mis-accrued open liabilities across a billing period. Paid liabilities cannot be edited in place and direct staff to payment reversal or supplementary charges.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Accrual respects per-unit monthly tariff override over house-type tariff
    Given a unit without an operating-budget share override and with units.monthly_tariff_override set
    When monthly operational dues are accrued for the billing period
    Then the accrual uses the unit's monthly_tariff_override instead of the house-type tariff
  ```

Executable scenarios: [`STORY-09-08-tariff-override-and-bulk-correction.feature`](../features/EPIC-09/STORY-09-08-tariff-override-and-bulk-correction.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-09-09: Payment Reversals, Reassignments, Edit Validation & Value Date
- **Status:** `IN PROGRESS` (Implemented in backend/DB via `V16`–`V18`, `V71`; `@SC-09-09-01` and `@SC-09-09-02` are `@pending`)
- **Epic Ref:** `EPIC-09` | **Migrations:** `V16__payment_ledger_integrity.sql`, `V17__payment_ledger_hardening.sql`, `V18__payments_phase2.sql`, `V71__payment_value_date.sql`
- **Description:** Preserve an immutable collection ledger by disallowing destructive in-place payment edits and providing audited remediation workflows in `handlers/payments.rs`:
  1. **Payment Reversal (`POST /api/v1/payments/reverse`):** Requires step-up (`PaymentReverse`), reverses settlement allocations, and stamps an offsetting reversal record.
  2. **Four-Eyes Payment Reassignment (`POST /api/v1/payments/reassignments`, `POST /api/v1/payments/reassignments/{id}/decide`, `GET /api/v1/payments/reassignments`):** Moves a misattributed payment by reversing the original receipt and recording a replacement payment on the target unit/debtor at approval time after a second authorized user approves.
  3. **Receipt Edit Validation (`POST /api/v1/payments/receipts/{id}/validate-edit`):** Evaluates whether a proposed receipt change is permissible or requires reversal/reassignment.
  4. **Value Date (`V71`):** Stores an optional `value_date` (`valör tarihi`) column on `payment_receipts` and `payment_entries` for direct payment/reconciliation recording so late-fee and backdated settlement calculations use the bank value date when supplied.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Site Manager requests four-eyes payment reassignment via reversal and replacement
    Given a settled payment receipt recorded on the wrong unit
    When an authorized user submits POST /api/v1/payments/reassignments and a second approver decides it
    Then the original receipt is reversed and a replacement payment is recorded and allocated on the target unit

  Scenario: Payment receipt and ledger entry store bank value date when recorded
    Given a payment is recorded with an explicit bank value_date
    When the receipt and payment entry are persisted
    Then payment_receipts.value_date and payment_entries.value_date store the supplied bank value date
  ```

Executable scenarios: [`STORY-09-09-payment-reversals-and-reassignments.feature`](../features/EPIC-09/STORY-09-09-payment-reversals-and-reassignments.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-09-10: Reconciliation Queue Manual Assign & Reject
- **Status:** `IN PROGRESS` (Implemented in backend/DB via `V49`, `V88`; `@SC-09-10-01` is `@pending`)
- **Epic Ref:** `EPIC-09` | **Cross-Ref:** `EPIC-11` (`STORY-11-09`) | **Migrations:** `V49__reconciliation_match_assignments.sql`, `V88__bank_reconciliation_run_account.sql`
- **Description:** Enable Site Managers to manually triage unmatched bank statement lines in the reconciliation queue (`handlers/reconciliation/match_actions.rs`):
  1. **Assign (`POST /api/v1/bank/statements/reconciliation-queue/{match_id}/assign`):** Stores `assigned_unit_id` and `assigned_debtor_role` (`OWNER` or `TENANT`) separately from machine-matched `matched_unit_id` (`V49`), enforced by `TenantScope` so unbound or cross-site items cannot be assigned.
  2. **Reject (`POST /api/v1/bank/statements/reconciliation-queue/{match_id}/reject`):** Marks non-dues or erroneous statement items as rejected within the caller's tenant boundary.
  3. **Account-Scoped Reconciliation Runs (`V88`):** Links `bank_reconciliation_runs.site_bank_account_id` to `site_bank_accounts` for multi-account year-close verification.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Site Manager assigns an unmatched reconciliation queue item to a unit and debtor role
    Given an unmatched bank statement line in the site's reconciliation queue
    When calling POST /api/v1/bank/statements/reconciliation-queue/{match_id}/assign with unit and debtor role
    Then assigned_unit_id and assigned_debtor_role are stored apart from matched_unit_id for confirmation
  ```

Executable scenarios: [`STORY-09-10-reconciliation-queue-assign-reject.feature`](../features/EPIC-09/STORY-09-10-reconciliation-queue-assign-reject.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-09-11: KMK Art. 22 Owner Joint-Liability Payment Settlement
- **Status:** `IN PROGRESS` (Implemented in backend/DB via `V47`; `@SC-09-11-01` is `@pending`)
- **Epic Ref:** `EPIC-09` | **Cross-Ref:** `EPIC-08` (`STORY-08-14`), `EPIC-11` (`STORY-11-03`) | **Migrations:** `V47__tenant_joint_liability_owners.sql`
- **Description:** Allow an authenticated `HOME_OWNER` to settle open tenant operational dues for which the owner is jointly liable under KMK Art. 22/1 (`dues_liability_joint_owners`) by flagging `pays_tenant_liability = true` on `payment_intents` (`card_payment_service.rs`). The payment routes to the `TENANT` operational ledger while recording `settles_tenant_joint_liability` and `OWNER` as the payer on the receipt without mixing owner and tenant ledgers.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Owner pays jointly liable tenant operational dues via pays_tenant_liability
    Given a unit with an active owner and unpaid tenant operational dues covered by dues_liability_joint_owners
    When the owner initiates a payment intent with pays_tenant_liability = true
    Then the payment settles the tenant operational dues and marks settles_tenant_joint_liability on the receipt
  ```

Executable scenarios: [`STORY-09-11-kmk22-joint-liability-payment.feature`](../features/EPIC-09/STORY-09-11-kmk22-joint-liability-payment.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

### STORY-09-12: Supplementary Charges, Effective Due Dates & Backdated Penalty Re-evaluation
- **Status:** `IN PROGRESS` (Implemented in backend/DB via `V41`, `V45`, `V46`; `@SC-09-12-01` is `@pending`)
- **Epic Ref:** `EPIC-09` | **Migrations:** `V41__penalty_reevaluation_adjustments.sql`, `V45__effective_due_date.sql`, `V46__supplementary_charges.sql`
- **Description:** Support accurate billing and late-fee accounting when charges are posted mid-period or payments are backdated:
  1. **Supplementary Charges (`V46`):** When a backdated move-in or missed billing occurs for a closed period, `supplementary_charge_service.rs` posts a supplementary liability in the currently open period carrying `source_period` (`uq_unit_period_expense` and `uq_unit_period_key_expense` distinguish `COALESCE(source_period, '')`).
  2. **Effective Due Date (`V45`):** `dues_liabilities.effective_due_date` (`>= due_date`) sets the start date for grace periods, KMK delay-penalty accrual, and aging without altering `due_date` FIFO and limitation ordering.
  3. **Backdated Penalty Re-evaluation (`V41`):** Recording a payment with an earlier payment/value date triggers system-generated `PENALTY_REEVALUATION` (`source = 'PAYMENT_DATE'`) entries in `ledger_adjustments` to reverse excess late fees with a balanced GL entry rather than mutating history.
- **Acceptance Criteria (Gherkin):**
  ```gherkin
  Scenario: Backdated payment re-evaluates KMK late fees via an audited ledger adjustment
    Given an overdue liability with accrued KMK delay penalty
    When a backdated payment is recorded with an earlier value date
    Then a system-generated PENALTY_REEVALUATION adjustment (source PAYMENT_DATE) reverses excess penalty without mutating prior rows
  ```

Executable scenarios: [`STORY-09-12-supplementary-charges-and-effective-due-dates.feature`](../features/EPIC-09/STORY-09-12-supplementary-charges-and-effective-due-dates.feature) (run and reported by scenario id, see `scripts/feature_traceability.py`).

---

## 4. Verification Harness & Engineering Quality Gates

All implementations under EPIC-09 must satisfy:
1. **Decimal Precision Gate:** Monetary balances computed strictly in `rust_decimal::Decimal` and Dart `Decimal`.
2. **Sequential Receipt Gate:** Receipt sequence numbers must be monotonic and gap-free per site.
3. **Dual-Ledger Audit Gate:** Tenant payments must never offset capital project liabilities unless explicit capital intent or inter-ledger virman is authorized.
4. **Automated Test Matrix:** Integration test suite covering FIFO allocation waterfall, multi-channel payment ingestion, tenant-paying-capital flow, and property sale handover.
