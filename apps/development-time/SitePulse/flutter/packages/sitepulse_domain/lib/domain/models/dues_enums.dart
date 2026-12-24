part of 'dues_models.dart';

enum DebtStatus {
  pending('Pending'),
  overdue('Overdue'),
  paid('Paid');

  final String label;
  const DebtStatus(this.label);
}

enum DebtorType {
  tenant('TENANT', 'Kiracı'),
  owner('OWNER', 'Kat Maliki');

  final String code;
  final String label;
  const DebtorType(this.code, this.label);

  static DebtorType fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'TENANT') return DebtorType.tenant;
    return DebtorType.owner;
  }
}

enum ExpenseType {
  operationalDues('OPERATIONAL_DUES', 'İşletme Projesi (Genel Aidat)'),
  capitalDues('CAPITAL_DUES', 'Yatırım / Demirbaş Bütçesi');

  final String code;
  final String label;
  const ExpenseType(this.code, this.label);

  static ExpenseType fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'CAPITAL_DUES' || upper == 'DEMIRBAS' || upper == 'CAPITAL') {
      return ExpenseType.capitalDues;
    }
    return ExpenseType.operationalDues;
  }
}

enum OccupancyStatus {
  ownerOccupied('OWNER_OCCUPIED', 'Ev Sahibi'),
  tenantOccupied('TENANT_OCCUPIED', 'Kiracı'),
  vacant('VACANT', 'Boş');

  final String code;
  final String label;
  const OccupancyStatus(this.code, this.label);

  static OccupancyStatus fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'TENANT_OCCUPIED' || upper == 'TENANT') {
      return OccupancyStatus.tenantOccupied;
    }
    if (upper == 'VACANT') {
      return OccupancyStatus.vacant;
    }
    return OccupancyStatus.ownerOccupied;
  }
}

enum DuesPeriodStatus {
  active('ACTIVE', 'Aktif'),
  closed('CLOSED', 'Kapatıldı'),
  draft('DRAFT', 'Taslak'),
  reopened('REOPENED', 'Düzeltiliyor'),
  locked('LOCKED', 'Kilitli'),
  unknown('UNKNOWN', 'Bilinmiyor');

  final String code;
  final String label;
  const DuesPeriodStatus(this.code, this.label);

  bool get hasCloseHistory =>
      this == closed || this == locked || this == reopened;

  static DuesPeriodStatus fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'CLOSED') return DuesPeriodStatus.closed;
    if (upper == 'DRAFT') return DuesPeriodStatus.draft;
    if (upper == 'REOPENED') return DuesPeriodStatus.reopened;
    if (upper == 'LOCKED') return DuesPeriodStatus.locked;
    if (upper == 'OPEN' || upper == 'ACTIVE') return DuesPeriodStatus.active;
    return DuesPeriodStatus.unknown;
  }
}

/// Independent auditor review state for a closed billing period (LC-2).
enum PeriodReviewStatus {
  awaitingReview('AWAITING_REVIEW', 'İnceleme bekliyor'),
  reviewed('REVIEWED', 'İncelendi'),
  findingRaised('FINDING_RAISED', 'Bulgu bildirildi'),
  findingResolved('FINDING_RESOLVED', 'Bulgu çözüldü');

  final String code;
  final String label;
  const PeriodReviewStatus(this.code, this.label);

  static PeriodReviewStatus fromCode(String? code) =>
      switch (code?.toUpperCase()) {
        'REVIEWED' => PeriodReviewStatus.reviewed,
        'FINDING_RAISED' => PeriodReviewStatus.findingRaised,
        'FINDING_RESOLVED' => PeriodReviewStatus.findingResolved,
        _ => PeriodReviewStatus.awaitingReview,
      };
}

enum TenantSiteStatus {
  active('ACTIVE', 'Aktif'),
  suspended('SUSPENDED', 'Askıda'),
  deleted('DELETED', 'Silindi');

  final String code;
  final String label;
  const TenantSiteStatus(this.code, this.label);

  static TenantSiteStatus fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'SUSPENDED') return TenantSiteStatus.suspended;
    if (upper == 'DELETED') return TenantSiteStatus.deleted;
    return TenantSiteStatus.active;
  }
}

enum TenantPlanType {
  standard('STANDARD', 'Standart'),
  premium('PREMIUM', 'Premium'),
  enterprise('ENTERPRISE', 'Kurumsal'),
  community('COMMUNITY', 'Topluluk');

  final String code;
  final String label;
  const TenantPlanType(this.code, this.label);

  /// Display label for a stored plan code; unknown codes are shown as stored.
  static String labelFor(String code) {
    for (final plan in values) {
      if (plan.code == code.toUpperCase()) return plan.label;
    }
    return 'Bilinmeyen paket';
  }

  static TenantPlanType fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'PREMIUM') return TenantPlanType.premium;
    if (upper == 'ENTERPRISE') return TenantPlanType.enterprise;
    if (upper == 'COMMUNITY') return TenantPlanType.community;
    return TenantPlanType.standard;
  }
}

enum BankStatementFormat {
  excel('EXCEL', 'Excel (.xlsx/.xls)'),
  csv('CSV', 'CSV Metin Dosyası'),
  mt940('MT940', 'SWIFT MT940'),
  auto('AUTO', 'Otomatik Tanıma');

  final String code;
  final String label;
  const BankStatementFormat(this.code, this.label);

  static BankStatementFormat fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'CSV') return BankStatementFormat.csv;
    if (upper == 'MT940') return BankStatementFormat.mt940;
    if (upper == 'AUTO') return BankStatementFormat.auto;
    return BankStatementFormat.excel;
  }
}

enum ReconciliationStatus {
  pending('ONAY_BEKLIYOR', 'Onay Bekliyor'),
  approved('ONAYLANDI', 'Onaylandı'),
  unmatched('ESLESTIRILEMEDI', 'Eşleştirilemedi'),
  expense('GIDER', 'Gider'),
  alreadyUploaded('ZATEN_YUKLENDI', 'Zaten Yüklendi'),
  rejected('REDDEDILDI', 'Reddedildi');

  final String code;
  final String label;
  const ReconciliationStatus(this.code, this.label);

  static ReconciliationStatus fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'ONAYLANDI' || upper == 'APPROVED')
      return ReconciliationStatus.approved;
    if (upper == 'ESLESTIRILEMEDI' || upper == 'UNMATCHED')
      return ReconciliationStatus.unmatched;
    if (upper == 'GIDER' || upper == 'EXPENSE')
      return ReconciliationStatus.expense;
    if (upper == 'ZATEN_YUKLENDI' ||
        upper == 'ZATEN_ODENDI' ||
        upper == 'ALREADY_UPLOADED') {
      return ReconciliationStatus.alreadyUploaded;
    }
    if (upper == 'REDDEDILDI' || upper == 'REJECTED') {
      return ReconciliationStatus.rejected;
    }
    return ReconciliationStatus.pending;
  }
}

enum PaymentChannel {
  creditCard('CREDIT_CARD', 'Kredi Kartı'),
  bankTransfer('BANK_TRANSFER', 'Banka Havalesi / EFT'),
  bankStatement('BANK_STATEMENT', 'Banka Ekstresi'),
  fast('FAST', 'FAST Anlık Transfer'),
  cash('CASH', 'Nakit'),
  manualCash('MANUAL_CASH', 'Elden Nakit'),
  virtualIban('VIRTUAL_IBAN', 'Sanal IBAN'),
  interLedger('INTER_LEDGER', 'Hesaplar Arası Virman'),
  onlinePayment('ONLINE_PAYMENT', 'Online Ödeme'),
  other('OTHER', 'Diğer');

  final String code;
  final String label;
  const PaymentChannel(this.code, this.label);

  static PaymentChannel fromCode(String? code) {
    final upper = code?.toUpperCase() ?? '';
    if (upper.contains('CARD') || upper.contains('KART'))
      return PaymentChannel.creditCard;
    if (upper.contains('STATEMENT') || upper.contains('EKSTRE'))
      return PaymentChannel.bankStatement;
    if (upper.contains('ONLINE')) return PaymentChannel.onlinePayment;
    if (upper.contains('VIRTUAL') || upper.contains('VIBAN'))
      return PaymentChannel.virtualIban;
    if (upper.contains('FAST')) return PaymentChannel.fast;
    if (upper.contains('INTER_LEDGER')) return PaymentChannel.interLedger;
    if (upper.contains('MANUAL')) return PaymentChannel.manualCash;
    if (upper.contains('CASH') || upper.contains('NAKIT'))
      return PaymentChannel.cash;
    if (upper.contains('BANK') ||
        upper.contains('HAVALE') ||
        upper.contains('EFT') ||
        upper.contains('TRANSFER')) {
      return PaymentChannel.bankTransfer;
    }
    return PaymentChannel.other;
  }
}

enum SettlementStatus {
  settled('SETTLED', 'Eşleşti ve Kapandı'),
  pending('PENDING', 'Beklemede'),
  unmatched('UNMATCHED', 'Eşleşmedi'),
  reversed('REVERSED', 'İptal / İade Edildi');

  final String code;
  final String label;
  const SettlementStatus(this.code, this.label);

  static SettlementStatus fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'PENDING') return SettlementStatus.pending;
    if (upper == 'UNMATCHED') return SettlementStatus.unmatched;
    if (upper == 'REVERSED') return SettlementStatus.reversed;
    return SettlementStatus.settled;
  }
}

enum CapitalProjectCategory {
  elevator('ELEVATOR', 'Asansör & Revizyon'),
  facadeInsulation('FACADE_INSULATION', 'Çatı & Dış Cephe Yalıtım'),
  roofWaterproofing('ROOF_WATERPROOFING', 'Çatı İzolasyon ve Onarım'),
  generator('GENERATOR', 'Jeneratör & Enerji'),
  securitySystem('SECURITY_SYSTEM', 'Kamera & Güvenlik'),
  fireSafety('FIRE_SAFETY', 'Yangın Güvenlik Tesisatı'),
  other('OTHER', 'Diğer Demirbaş');

  final String code;
  final String label;
  const CapitalProjectCategory(this.code, this.label);

  static CapitalProjectCategory fromCode(String? code) {
    final upper = code?.toUpperCase() ?? '';
    if (upper.contains('ELEVATOR') || upper.contains('ASANSOR'))
      return CapitalProjectCategory.elevator;
    if (upper.contains('FACADE') || upper.contains('MANTOLAMA'))
      return CapitalProjectCategory.facadeInsulation;
    if (upper.contains('ROOF') || upper.contains('CATI'))
      return CapitalProjectCategory.roofWaterproofing;
    if (upper.contains('GENERATOR') || upper.contains('JENERATOR'))
      return CapitalProjectCategory.generator;
    if (upper.contains('SECURITY') ||
        upper.contains('GUVENLIK') ||
        upper.contains('KAMERA')) {
      return CapitalProjectCategory.securitySystem;
    }
    if (upper.contains('FIRE') || upper.contains('YANGIN'))
      return CapitalProjectCategory.fireSafety;
    return CapitalProjectCategory.other;
  }
}

enum AllocationBasis {
  byLandShare('BY_LAND_SHARE', 'Arsa Payı Oranında (KMK 20)'),
  equalPerUnit('EQUAL_PER_UNIT', 'Eşit Paylaşım');

  final String code;
  final String label;
  const AllocationBasis(this.code, this.label);

  static AllocationBasis fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'EQUAL_PER_UNIT' || upper == 'EQUAL')
      return AllocationBasis.equalPerUnit;
    return AllocationBasis.byLandShare;
  }
}

enum CapitalProjectStatus {
  active('ACTIVE', 'Devam Ediyor'),
  completed('COMPLETED', 'Tamamlandı'),
  cancelled('CANCELLED', 'İptal Edildi'),
  draft('DRAFT', 'Taslak');

  final String code;
  final String label;
  const CapitalProjectStatus(this.code, this.label);

  static CapitalProjectStatus fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'COMPLETED') return CapitalProjectStatus.completed;
    if (upper == 'CANCELLED') return CapitalProjectStatus.cancelled;
    if (upper == 'DRAFT') return CapitalProjectStatus.draft;
    return CapitalProjectStatus.active;
  }
}

enum DisbursementMethod {
  bankTransfer('BANK_TRANSFER', 'Banka Transferi / Havale'),
  fast('FAST', 'FAST Transfer'),
  cash('CASH', 'Nakit'),
  check('CHECK', 'Çek');

  final String code;
  final String label;
  const DisbursementMethod(this.code, this.label);

  static DisbursementMethod fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'FAST') return DisbursementMethod.fast;
    if (upper == 'CASH') return DisbursementMethod.cash;
    if (upper == 'CHECK') return DisbursementMethod.check;
    return DisbursementMethod.bankTransfer;
  }
}

enum RegistrationStatus {
  pending('PENDING', 'Onay Bekliyor'),
  approved('APPROVED', 'Onaylandı'),
  rejected('REJECTED', 'Reddedildi');

  final String code;
  final String label;
  const RegistrationStatus(this.code, this.label);

  static RegistrationStatus fromCode(String? code) {
    final upper = code?.toUpperCase();
    if (upper == 'APPROVED') return RegistrationStatus.approved;
    if (upper == 'REJECTED') return RegistrationStatus.rejected;
    return RegistrationStatus.pending;
  }
}
