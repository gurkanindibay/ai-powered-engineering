import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse_data/logging/app_logger.dart';

// period-refusal: shown by payment_tracking_actions.dart

/// Treasury payment stream, debt aging, receipts, and payer matching state.
class PaymentsController extends ChangeNotifier {
  PaymentsController({
    required PaymentsRepository repository,
    required this.isTestModeProvider,
    required this.siteIdProvider,
    required this.unitIdProvider,
    required this.selectedMonthProvider,
    required this.refreshSiteManagerOverview,
  }) : _repository = repository;

  final PaymentsRepository _repository;

  final bool Function() isTestModeProvider;
  bool get isTestMode => isTestModeProvider();
  final String? Function() siteIdProvider;
  final String? Function() unitIdProvider;
  final String? Function() selectedMonthProvider;
  final Future<void> Function({
    String? siteId,
    String? period,
    bool includeAncillaryData,
  })
  refreshSiteManagerOverview;

  String? manualPaymentError;

  /// The server refused the last manual payment, so nothing was recorded.
  bool manualPaymentRefused = false;

  UnitMatchingCriteria? matchingCriteria;

  PaymentStreamResponseDto? _paymentStream;
  PaymentStreamResponseDto? get paymentStream => _paymentStream;
  Object? _paymentStreamError;
  Object? get paymentStreamError => _paymentStreamError;
  DebtAgingReportDto? _debtAgingReport;
  DebtAgingReportDto? get debtAgingReport => _debtAgingReport;
  Object? _debtAgingError;
  Object? get debtAgingError => _debtAgingError;
  bool _isDebtAgingLoading = false;
  bool get isDebtAgingLoading => _isDebtAgingLoading;
  PaymentReceiptDto? selectedReceipt;
  bool _isPaymentStreamLoading = false;
  bool get isPaymentStreamLoading => _isPaymentStreamLoading;
  int _paymentStreamRequestSeq = 0;
  int _ledgerRevision = 0;
  int get ledgerRevision => _ledgerRevision;

  void clear({bool notify = true}) {
    manualPaymentError = null;
    matchingCriteria = null;
    _paymentStream = null;
    _paymentStreamError = null;
    _debtAgingReport = null;
    _debtAgingError = null;
    _isDebtAgingLoading = false;
    selectedReceipt = null;
    _isPaymentStreamLoading = false;
    _paymentStreamRequestSeq++;
    _ledgerRevision = 0;
    if (notify) notifyListeners();
  }

  /// Clears cached aging data and prefetches the updated report after an accrual.
  Future<void> refreshAfterAccrual(String siteId) async {
    _debtAgingReport = null;
    _debtAgingError = null;
    _ledgerRevision++;
    notifyListeners();
    if (isTestMode) {
      await fetchDebtAgingReport(siteId: siteId);
      return;
    }
    try {
      final result = await _repository.debtAgingReport(siteId);
      if (result != null) {
        _debtAgingReport = result;
        notifyListeners();
      }
    } catch (e) {
      AppLogger.warn(
        'refreshAfterAccrual debtAgingReport failed',
        tag: 'PaymentsController',
        error: e,
      );
    }
  }

  Future<String?> requestAdvanceExitSettlement({
    required String unitId,
    required String kind,
    required String sourceDebtor,
    required String requestKey,
    required Decimal amount,
    required String beneficiaryName,
    int? beneficiaryPersonId,
    String? targetDebtor,
    String? note,
  }) async {
    if (isTestMode) return null;
    try {
      await _repository.createAdvanceExitSettlement(
        unitId,
        kind: kind,
        sourceDebtor: sourceDebtor,
        requestKey: requestKey,
        amount: amount,
        beneficiaryName: beneficiaryName,
        beneficiaryPersonId: beneficiaryPersonId?.toString(),
        targetDebtor: targetDebtor,
        note: note,
      );
      return null;
    } catch (error) {
      AppLogger.warn(
        'Advance exit settlement request failed',
        tag: 'PaymentsController',
        error: error,
      );
      return AppStrings.localizeBackendMessage(error.toString());
    }
  }

  Future<void> fetchUnitMatchingCriteria([String? unitId]) async {
    final effectiveUnitId = unitId ?? (unitIdProvider());
    if (effectiveUnitId == null || effectiveUnitId.isEmpty) return;
    try {
      final result = await _repository.matchingCriteria(effectiveUnitId);
      if (result != null) {
        matchingCriteria = result;
        notifyListeners();
      }
    } catch (e) {
      AppLogger.warn(
        'Matching criteria fetch error',
        tag: 'PaymentsController',
        error: e,
      );
    }
  }

  Future<void> addSenderIbanToUnit({
    required String iban,
    String? label,
    String? bankName,
    String? unitId,
  }) async {
    final effectiveUnitId = unitId ?? (unitIdProvider());
    if (effectiveUnitId == null || effectiveUnitId.isEmpty) return;
    final clean = iban.replaceAll(' ', '').toUpperCase();
    try {
      final result = await _repository.addSenderIban(
        unitId: effectiveUnitId,
        iban: iban,
        label: label,
        bankName: bankName,
      );
      if (result != null) {
        matchingCriteria = result;
        notifyListeners();
        return;
      }
    } catch (e) {
      AppLogger.warn(
        'addSenderIbanToUnit remote error',
        tag: 'PaymentsController',
        error: e,
      );
    }

    // Local fallback
    final currentList = List<RegisteredSenderIban>.from(
      matchingCriteria?.rememberedIbans ?? [],
    );
    currentList.removeWhere((i) => i.senderIban == clean);
    currentList.add(
      RegisteredSenderIban(
        senderIban: clean,
        formattedIban: iban,
        label: label,
        bankName: bankName,
      ),
    );
    matchingCriteria = matchingCriteria?.copyWith(rememberedIbans: currentList);
    notifyListeners();
  }

  Future<void> deleteSenderIbanFromUnit({
    required String iban,
    String? unitId,
  }) async {
    final effectiveUnitId = unitId ?? (unitIdProvider());
    if (effectiveUnitId == null || effectiveUnitId.isEmpty) return;
    final clean = iban.replaceAll(' ', '').toUpperCase();
    try {
      final result = await _repository.deleteSenderIban(
        unitId: effectiveUnitId,
        iban: clean,
      );
      if (result != null) {
        matchingCriteria = result;
        notifyListeners();
        return;
      }
    } catch (e) {
      AppLogger.warn(
        'deleteSenderIbanFromUnit remote error',
        tag: 'PaymentsController',
        error: e,
      );
    }

    // Local fallback
    final currentList = List<RegisteredSenderIban>.from(
      matchingCriteria?.rememberedIbans ?? [],
    );
    currentList.removeWhere((i) => i.senderIban == clean);
    matchingCriteria = matchingCriteria?.copyWith(rememberedIbans: currentList);
    notifyListeners();
  }

  Future<void> updateUnitPayerNames({
    required List<String> names,
    String? unitId,
  }) async {
    final effectiveUnitId = unitId ?? (unitIdProvider());
    if (effectiveUnitId == null || effectiveUnitId.isEmpty) return;
    try {
      final result = await _repository.updatePayerNames(
        unitId: effectiveUnitId,
        names: names,
      );
      if (result != null) {
        matchingCriteria = result;
        notifyListeners();
        return;
      }
    } catch (e) {
      AppLogger.warn(
        'updateUnitPayerNames remote error',
        tag: 'PaymentsController',
        error: e,
      );
    }

    // Local fallback
    matchingCriteria = matchingCriteria?.copyWith(registeredPayerNames: names);
    notifyListeners();
  }

  /// True when [requestSeq] is not the newest payment-stream request, so its
  /// response must not write the stream state (loading, error or data).
  bool _isStalePaymentStreamRequest(int requestSeq) =>
      requestSeq != _paymentStreamRequestSeq;

  PaymentStreamResponseDto _currentPaymentStream() =>
      _paymentStream ??
      PaymentStreamResponseDto(
        entries: const [],
        totalVolume: Decimal.zero,
        settledVolume: Decimal.zero,
        unmatchedVolume: Decimal.zero,
        totalCount: 0,
      );

  Future<PaymentStreamResponseDto> fetchPaymentStream({
    String? channel,
    String? payerRole,
    String? settlementStatus,
    String? unitId,
    String? search,
    String? siteId,
  }) async {
    final requestSeq = ++_paymentStreamRequestSeq;
    _isPaymentStreamLoading = true;
    _paymentStreamError = null;
    notifyListeners();

    final effectiveSiteId = siteId ?? siteIdProvider() ?? '';
    final queryParams = <String, String>{'site_id': effectiveSiteId};
    if (channel != null && channel.isNotEmpty && channel != 'ALL')
      queryParams['channel'] = channel;
    if (payerRole != null && payerRole.isNotEmpty && payerRole != 'ALL')
      queryParams['payer_role'] = payerRole;
    if (settlementStatus != null &&
        settlementStatus.isNotEmpty &&
        settlementStatus != 'ALL')
      queryParams['settlement_status'] = settlementStatus;
    if (unitId != null && unitId.isNotEmpty) queryParams['unit_id'] = unitId;
    if (search != null && search.isNotEmpty) queryParams['search'] = search;

    if (!isTestMode) {
      try {
        final result = await _repository.paymentStream(query: queryParams);
        if (_isStalePaymentStreamRequest(requestSeq))
          return _currentPaymentStream();
        if (result != null) {
          _paymentStream = result;
          _paymentStreamError = null;
          _isPaymentStreamLoading = false;
          notifyListeners();
          return _paymentStream!;
        }
        _paymentStreamError = Exception(
          'Tahsilat akışı yüklenemedi. Lütfen tekrar deneyin.',
        );
      } catch (e) {
        AppLogger.warn(
          'fetchPaymentStream error',
          tag: 'PaymentsController',
          error: e,
        );
        if (_isStalePaymentStreamRequest(requestSeq))
          return _currentPaymentStream();
        _paymentStreamError = e;
      }
    }

    if (_isStalePaymentStreamRequest(requestSeq))
      return _currentPaymentStream();

    if (isTestMode) {
      final mockEntries = [
        PaymentEntryDto(
          id: 1,
          siteId: effectiveSiteId,
          unitId: 'd-14',
          unitLabel: 'A Blok D:14',
          payerName: 'Ahmet Yılmaz',
          payerRole: 'OWNER',
          receiptNumber: 'TAH-2026-000001',
          amount: Decimal.parse('1400.00'),
          paymentChannel: 'VIRTUAL_IBAN',
          settlementStatus: 'SETTLED',
          description: 'Eylül 2026 Aidatı Sanal IBAN Otomatik Eşleşme',
          paymentDate: DateTime.now().subtract(const Duration(days: 2)),
          createdAt: DateTime.now().subtract(const Duration(days: 2)),
        ),
        PaymentEntryDto(
          id: 2,
          siteId: effectiveSiteId,
          unitId: 'd-14',
          unitLabel: 'A Blok D:14',
          payerName: 'Kerem Yılmaz',
          payerRole: 'TENANT',
          receiptNumber: 'TAH-2026-000002',
          amount: Decimal.parse('2500.00'),
          paymentChannel: 'BANK_STATEMENT',
          settlementStatus: 'SETTLED',
          description: 'Asansör Revizyon ve Demirbaş Katkı Payı [Kira Mahsubu]',
          paymentDate: DateTime.now().subtract(const Duration(days: 1)),
          createdAt: DateTime.now().subtract(const Duration(days: 1)),
        ),
        PaymentEntryDto(
          id: 3,
          siteId: effectiveSiteId,
          unitId: 'd-14',
          unitLabel: 'A Blok D:14',
          payerName: 'Site Yönetimi',
          payerRole: 'OWNER',
          receiptNumber: 'TAH-2026-000003',
          amount: Decimal.parse('500.00'),
          paymentChannel: 'INTER_LEDGER',
          settlementStatus: 'SETTLED',
          description: 'Avans Bakiyesinden Demirbaş Borcuna Virman',
          paymentDate: DateTime.now(),
          createdAt: DateTime.now(),
        ),
      ];

      _paymentStream = PaymentStreamResponseDto(
        entries: mockEntries,
        totalVolume: Decimal.parse('4400.00'),
        settledVolume: Decimal.parse('4400.00'),
        unmatchedVolume: Decimal.zero,
        totalCount: 3,
      );
      _paymentStreamError = null;
      _isPaymentStreamLoading = false;
      notifyListeners();
      return _paymentStream!;
    }

    _isPaymentStreamLoading = false;
    notifyListeners();
    return _currentPaymentStream();
  }

  Future<DebtAgingReportDto> fetchDebtAgingReport({String? siteId}) async {
    final effectiveSiteId = siteId ?? siteIdProvider() ?? '';
    _isDebtAgingLoading = true;
    _debtAgingError = null;
    notifyListeners();
    if (!isTestMode) {
      try {
        final result = await _repository.debtAgingReport(effectiveSiteId);
        if (result != null) {
          _debtAgingReport = result;
          _debtAgingError = null;
          _isDebtAgingLoading = false;
          notifyListeners();
          return _debtAgingReport!;
        }
        _debtAgingError = Exception(
          'Borç yaşlandırma raporu yüklenemedi. Lütfen tekrar deneyin.',
        );
      } catch (e) {
        AppLogger.warn(
          'fetchDebtAgingReport error',
          tag: 'PaymentsController',
          error: e,
        );
        _debtAgingError = e;
      }
    }

    if (!isTestMode) {
      _isDebtAgingLoading = false;
      notifyListeners();
      return _debtAgingReport ??
          DebtAgingReportDto(
            asOfDate: DateTime.now(),
            totalCurrent: Decimal.zero,
            total1to30Days: Decimal.zero,
            total31to60Days: Decimal.zero,
            total60PlusDays: Decimal.zero,
            totalPenalty: Decimal.zero,
            grandTotal: Decimal.zero,
            brackets: const [],
          );
    }

    _debtAgingReport = DebtAgingReportDto(
      asOfDate: DateTime.now(),
      totalCurrent: Decimal.parse('1400.00'),
      total1to30Days: Decimal.parse('1000.00'),
      total31to60Days: Decimal.parse('800.00'),
      total60PlusDays: Decimal.parse('2200.00'),
      totalPenalty: Decimal.parse('245.50'),
      grandTotal: Decimal.parse('5645.50'),
      brackets: [
        DebtAgingBracketDto(
          unitId: 'd-14',
          unitLabel: 'A Blok D:14',
          residentName: 'Ahmet Yılmaz',
          debtorType: 'OWNER',
          currentDue: Decimal.parse('1400.00'),
          overdue1to30Days: Decimal.parse('1000.00'),
          overdue31to60Days: Decimal.parse('800.00'),
          overdue60PlusDays: Decimal.parse('2200.00'),
          accruedDelayPenalty: Decimal.parse('245.50'),
          totalOutstanding: Decimal.parse('5645.50'),
        ),
      ],
    );
    _debtAgingError = null;
    _isDebtAgingLoading = false;
    notifyListeners();
    return _debtAgingReport!;
  }

  /// Where the same manual payment would go. Errors (RC-1 included) propagate.
  Future<ManualPaymentPreviewDto?> previewManualPayment({
    required String unitId,
    required Decimal amount,
    required String payerName,
    required String payerRole,
    required String paymentChannel,
    DateTime? paymentDate,
    DateTime? valueDate,
    String? targetPeriod,
    List<String> targetDueIds = const [],
    String? targetExpenseType,
    bool settlesOwnerCapitalDues = false,
    String? siteId,
  }) async {
    if (isTestMode) return null;
    return _repository.previewManualPayment(
      siteId: siteId ?? siteIdProvider() ?? '',
      unitId: unitId,
      amount: amount,
      payerName: payerName,
      payerRole: payerRole,
      paymentChannel: paymentChannel,
      paymentDate: paymentDate,
      valueDate: valueDate,
      targetPeriod: targetPeriod,
      targetDueIds: targetDueIds,
      targetExpenseType: targetExpenseType,
      settlesOwnerCapitalDues: settlesOwnerCapitalDues,
    );
  }

  /// Reloads every figure and row that a recorded or reversed payment moves.
  Future<void> refreshAfterLedgerChange(String siteId) async {
    await fetchPaymentStream(siteId: siteId);
    await fetchDebtAgingReport(siteId: siteId);
    await refreshSiteManagerOverview(
      siteId: siteId,
      period: selectedMonthProvider(),
      includeAncillaryData: false,
    );
  }

  Future<PaymentReceiptDto?> recordManualPayment({
    required String unitId,
    required Decimal amount,
    required String payerName,
    required String payerRole,
    required String paymentChannel,
    String? description,
    DateTime? paymentDate,
    DateTime? valueDate,
    String? targetPeriod,
    List<String> targetDueIds = const [],
    String? targetExpenseType,
    bool settlesOwnerCapitalDues = false,
    String? siteId,
  }) async {
    manualPaymentError = null;
    manualPaymentRefused = false;
    final effectiveSiteId = siteId ?? siteIdProvider() ?? '';
    if (!isTestMode) {
      try {
        final receipt = await _repository.recordManualPayment(
          siteId: effectiveSiteId,
          unitId: unitId,
          amount: amount,
          payerName: payerName,
          payerRole: payerRole,
          paymentChannel: paymentChannel,
          description: description,
          paymentDate: paymentDate,
          valueDate: valueDate,
          targetPeriod: targetPeriod,
          targetDueIds: targetDueIds,
          targetExpenseType: targetExpenseType,
          settlesOwnerCapitalDues: settlesOwnerCapitalDues,
        );
        if (receipt != null) {
          await refreshAfterLedgerChange(effectiveSiteId);
          return receipt;
        }
        AppLogger.warn(
          'recordManualPayment rejected',
          tag: 'PaymentsController',
        );
      } catch (e) {
        if (e is ApiException &&
            e.statusCode == 409 &&
            (PeriodRefusalCatalogue.parseCode(e.code) ??
                    PeriodRefusalCatalogue.parseCode(e.message)) ==
                PeriodRefusalCode.rc1) {
          rethrow;
        }
        manualPaymentError = AppStrings.userErrorMessage(e);
        // Only a rejected input keeps the form; 401/403 are not correctable there.
        manualPaymentRefused =
            e is ApiException && const {400, 409, 422}.contains(e.statusCode);
        AppLogger.error(
          'recordManualPayment error',
          tag: 'PaymentsController',
          error: e,
        );
      }
      // Never show a receipt for a payment the server did not confirm.
      return null;
    }

    final receipt = PaymentReceiptDto(
      id: 99,
      siteId: effectiveSiteId,
      unitId: unitId,
      receiptNumber: 'TAH-2026-000099',
      sequenceNumber: 99,
      payerName: payerName,
      payerRole: payerRole,
      totalAmount: amount,
      paymentChannel: paymentChannel,
      allocatedPrincipal: amount,
      allocatedPenalty: Decimal.zero,
      allocatedAdvance: Decimal.zero,
      isRentOffsetEligible: payerRole == 'TENANT' && settlesOwnerCapitalDues,
      verificationHash:
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      issuedAt: DateTime.now(),
    );
    return receipt;
  }

  /// Why the last virman was refused, for the form to show.
  String? interLedgerError;

  Future<Map<String, dynamic>?> executeInterLedgerTransfer({
    required String unitId,
    required Decimal amount,
    String? note,
    String? siteId,
  }) async {
    final effectiveSiteId = siteId ?? siteIdProvider() ?? '';
    interLedgerError = null;
    if (!isTestMode) {
      try {
        final result = await _repository.executeInterLedgerTransfer(
          siteId: effectiveSiteId,
          unitId: unitId,
          amount: amount,
          note: note,
        );
        if (result != null) {
          await fetchPaymentStream(siteId: effectiveSiteId);
          await fetchDebtAgingReport(siteId: effectiveSiteId);
          await refreshSiteManagerOverview(
            siteId: effectiveSiteId,
            period: selectedMonthProvider(),
            includeAncillaryData: false,
          );
          return result;
        }
        AppLogger.warn(
          'executeInterLedgerTransfer rejected',
          tag: 'PaymentsController',
        );
      } catch (e) {
        AppLogger.error(
          'executeInterLedgerTransfer error',
          tag: 'PaymentsController',
          error: e,
        );
        interLedgerError = e is ApiException && e.message.isNotEmpty
            ? 'Virman yapılamadı: ${e.message}'
            : 'Sunucudan yanıt alınamadı; virman doğrulanamadı. Hareketleri kontrol edin.';
      }
      return null;
    }

    return {
      'success': true,
      'message':
          '${formatTry(amount)} avans bakiyesinden demirbaş borcuna başarıyla aktarıldı.',
      'receipt_number': 'TAH-2026-000101',
      'remaining_advance_balance': '500.00',
    };
  }

  Future<PaymentReceiptDto?> fetchReceipt(
    String identifier, {
    String? siteId,
  }) async {
    final effectiveSiteId = siteId ?? siteIdProvider() ?? '';
    if (!isTestMode) {
      try {
        final result = await _repository.receipt(
          identifier: identifier,
          siteId: effectiveSiteId,
        );
        if (result != null) {
          selectedReceipt = result;
          notifyListeners();
          return selectedReceipt;
        }
      } catch (e) {
        AppLogger.warn(
          'fetchReceipt error',
          tag: 'PaymentsController',
          error: e,
        );
      }
      return null;
    }

    selectedReceipt = PaymentReceiptDto(
      id: 1,
      siteId: effectiveSiteId,
      unitId: 'd-14',
      receiptNumber: identifier,
      sequenceNumber: 1,
      payerName: 'Ahmet Yılmaz',
      payerRole: 'OWNER',
      totalAmount: Decimal.parse('1400.00'),
      paymentChannel: 'VIRTUAL_IBAN',
      allocatedPrincipal: Decimal.parse('1400.00'),
      allocatedPenalty: Decimal.zero,
      allocatedAdvance: Decimal.zero,
      verificationHash:
          '4a533b37b01a755d7f02d08a0d78386f68809ff44f2bbcf8fb0d5a4208a0ab2b',
      issuedAt: DateTime.now(),
    );
    notifyListeners();
    return selectedReceipt;
  }
}
