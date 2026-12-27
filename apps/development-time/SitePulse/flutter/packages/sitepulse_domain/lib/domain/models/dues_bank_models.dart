part of 'dues_models.dart';

enum SupportedBank {
  kuveytTurk('KUVEYT_TURK', 'Kuveyt Türk Katılım Bankası', 'EXCEL', '.xlsx', '00205'),
  isBankasi('IS_BANKASI', 'Türkiye İş Bankası', 'CSV', '.csv', '00064'),
  ziraatBankasi('ZIRAAT_BANKASI', 'Ziraat Bankası', 'MT940', '.sta', '00010'),
  garantiBbva('GARANTI_BBVA', 'Garanti BBVA', 'CSV', '.csv', '00062'),
  akbank('AKBANK', 'Akbank', 'CSV', '.csv', '00046'),
  yapiKredi('YAPI_KREDI', 'Yapı Kredi Bankası', 'EXCEL', '.xlsx', '00067'),
  halkbank('HALKBANK', 'Halkbank', 'MT940', '.sta', '00012'),
  vakifbank('VAKIFBANK', 'Vakıfbank', 'MT940', '.sta', '00015'),
  denizBank('DENIZBANK', 'DenizBank', 'CSV', '.csv', '00134'),
  qnbFinansbank('QNB_FINANSBANK', 'QNB Finansbank', 'CSV', '.csv', '00111');

  final String code;
  final String displayName;
  final String statementFormat; // 'EXCEL', 'CSV', 'MT940'
  final String fileExtension;

  const SupportedBank(
    this.code,
    this.displayName,
    this.statementFormat,
    this.fileExtension,
    this.eftCode,
  );

  /// The bank's code inside a Turkish IBAN, as the server checks it.
  final String eftCode;

  BankStatementFormat get format =>
      BankStatementFormat.fromCode(statementFormat);

  static SupportedBank? fromCode(String code) {
    for (final b in SupportedBank.values) {
      if (b.code.toUpperCase() == code.toUpperCase()) return b;
    }
    return null;
  }
}

/// A bank and statement format returned by the supported-bank API catalogue.
class BankCatalogEntry {
  final String code;
  final String displayName;
  final String statementFormat;

  const BankCatalogEntry({
    required this.code,
    required this.displayName,
    required this.statementFormat,
  });

  bool get supportsExcel => statementFormat.toUpperCase() == 'EXCEL';

  factory BankCatalogEntry.fromJson(Map<String, dynamic> json) =>
      BankCatalogEntry(
        code: json['code']?.toString() ?? '',
        displayName: json['display_name']?.toString() ?? '',
        statementFormat: json['statement_format']?.toString() ?? '',
      );
}

class SiteBankAccount {
  final String id;
  final String siteId;
  final String bankCode;
  final String bankName;
  final String iban;
  final String accountHolder;
  final String statementFormat;
  final bool isActive;
  final String? configuredBy;
  final DateTime updatedAt;

  const SiteBankAccount({
    required this.id,
    required this.siteId,
    required this.bankCode,
    required this.bankName,
    required this.iban,
    required this.accountHolder,
    required this.statementFormat,
    this.isActive = true,
    this.configuredBy,
    required this.updatedAt,
  });

  SupportedBank? get supportedBank => SupportedBank.fromCode(bankCode);
  BankStatementFormat get format =>
      BankStatementFormat.fromCode(statementFormat);

  factory SiteBankAccount.fromJson(Map<String, dynamic> json) {
    return SiteBankAccount(
      id: json['id']?.toString() ?? '',
      siteId: json['site_id']?.toString() ?? '',
      bankCode: json['bank_code']?.toString() ?? '',
      bankName: json['bank_name']?.toString() ?? '',
      iban: json['iban']?.toString() ?? '',
      accountHolder: json['account_holder']?.toString() ?? '',
      statementFormat: json['statement_format']?.toString() ?? 'EXCEL',
      isActive: json['is_active'] as bool? ?? true,
      configuredBy: json['configured_by']?.toString(),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'site_id': siteId,
    'bank_code': bankCode,
    'bank_name': bankName,
    'iban': iban,
    'account_holder': accountHolder,
    'statement_format': statementFormat,
    'is_active': isActive,
    'configured_by': configuredBy,
    'updated_at': updatedAt.toIso8601String(),
  };

  SiteBankAccount copyWith({
    String? id,
    String? siteId,
    String? bankCode,
    String? bankName,
    String? iban,
    String? accountHolder,
    String? statementFormat,
    bool? isActive,
    String? configuredBy,
    DateTime? updatedAt,
  }) {
    return SiteBankAccount(
      id: id ?? this.id,
      siteId: siteId ?? this.siteId,
      bankCode: bankCode ?? this.bankCode,
      bankName: bankName ?? this.bankName,
      iban: iban ?? this.iban,
      accountHolder: accountHolder ?? this.accountHolder,
      statementFormat: statementFormat ?? this.statementFormat,
      isActive: isActive ?? this.isActive,
      configuredBy: configuredBy ?? this.configuredBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class ReconciliationHostMessage {
  final String messageId;
  final String matchId;
  final String block;
  final int unitNo;
  final String residentName;
  final Decimal amount;
  final String messageText;
  final DateTime sentAt;

  const ReconciliationHostMessage({
    required this.messageId,
    required this.matchId,
    required this.block,
    required this.unitNo,
    required this.residentName,
    required this.amount,
    required this.messageText,
    required this.sentAt,
  });

  String get flatDesc => unitLabel(block, unitNo);
}

class ManualAssignmentResult {
  final FlatPaymentStatus flat;
  final bool sendOptionalMessage;
  final String? optionalMessageText;
  final bool rememberSenderIban;
  final String? debtorAssignment;

  const ManualAssignmentResult({
    required this.flat,
    this.sendOptionalMessage = false,
    this.optionalMessageText,
    this.rememberSenderIban = true,
    this.debtorAssignment,
  });
}

class RegisteredSenderIban {
  final String senderIban;
  final String formattedIban;
  final String? label;
  final String? bankName;

  const RegisteredSenderIban({
    required this.senderIban,
    required this.formattedIban,
    this.label,
    this.bankName,
  });

  factory RegisteredSenderIban.fromJson(Map<String, dynamic> json) {
    return RegisteredSenderIban(
      senderIban: json['sender_iban'] ?? '',
      formattedIban: json['formatted_iban'] ?? json['sender_iban'] ?? '',
      label: json['label'],
      bankName: json['bank_name'],
    );
  }

  Map<String, dynamic> toJson() => {
    'sender_iban': senderIban,
    'formatted_iban': formattedIban,
    'label': label,
    'bank_name': bankName,
  };
}

class UnitMatchingCriteria {
  final String unitId;
  final String block;
  final int unitNumber;
  final String residentName;
  final String? virtualIban;
  final List<RegisteredSenderIban> rememberedIbans;
  final List<String> registeredPayerNames;
  final String recommendedDescription;

  const UnitMatchingCriteria({
    required this.unitId,
    required this.block,
    required this.unitNumber,
    required this.residentName,
    this.virtualIban,
    required this.rememberedIbans,
    required this.registeredPayerNames,
    required this.recommendedDescription,
  });

  String get flatDesc => unitLabel(block, unitNumber);

  factory UnitMatchingCriteria.fromJson(Map<String, dynamic> json) {
    return UnitMatchingCriteria(
      unitId: json['unit_id'] ?? '',
      block: json['block'] ?? 'A',
      unitNumber: json['unit_number'] ?? 1,
      residentName: json['resident_name'] ?? '',
      virtualIban: json['virtual_iban'],
      rememberedIbans:
          (json['remembered_ibans'] as List<dynamic>?)
              ?.map(
                (i) =>
                    RegisteredSenderIban.fromJson(Map<String, dynamic>.from(i)),
              )
              .toList() ??
          [],
      registeredPayerNames:
          (json['registered_payer_names'] as List<dynamic>?)
              ?.map((n) => n.toString())
              .toList() ??
          [],
      recommendedDescription: json['recommended_description'] ?? '',
    );
  }

  UnitMatchingCriteria copyWith({
    List<RegisteredSenderIban>? rememberedIbans,
    List<String>? registeredPayerNames,
  }) {
    return UnitMatchingCriteria(
      unitId: unitId,
      block: block,
      unitNumber: unitNumber,
      residentName: residentName,
      virtualIban: virtualIban,
      rememberedIbans: rememberedIbans ?? this.rememberedIbans,
      registeredPayerNames: registeredPayerNames ?? this.registeredPayerNames,
      recommendedDescription: recommendedDescription,
    );
  }
}
