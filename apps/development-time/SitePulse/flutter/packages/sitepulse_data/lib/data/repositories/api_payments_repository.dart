import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:http/http.dart' as http;
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/payments_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

import '../datasources/sitepulse_api_client.dart';

/// API-backed implementation for the payment stream and matching workflows.
class ApiPaymentsRepository implements PaymentsRepository {
  ApiPaymentsRepository({
    SitePulseApiClient? client,
    required PaymentsPhase3Repository paymentsPhase3Repository,
  }) : _client = client ?? SitePulseApiClient.shared,
       _paymentsPhase3Repository = paymentsPhase3Repository;

  final SitePulseApiClient _client;
  final PaymentsPhase3Repository _paymentsPhase3Repository;

  void _throwApiError(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      _client.decodeMap(response);
    }
  }

  @override
  Future<UnitMatchingCriteria?> matchingCriteria(String unitId) async {
    final response = await _client
        .get(_client.uri('/api/v1/residents/$unitId/matching-criteria'))
        .timeout(const Duration(seconds: 2));
    _throwApiError(response);
    if (response.statusCode != 200) return null;
    return UnitMatchingCriteria.fromJson(_client.decodeMap(response));
  }

  @override
  Future<UnitMatchingCriteria?> addSenderIban({
    required String unitId,
    required String iban,
    String? label,
    String? bankName,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/residents/$unitId/matching-criteria/ibans'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'sender_iban': iban,
            'label': label,
            'bank_name': bankName,
          }),
        )
        .timeout(const Duration(seconds: 3));
    _throwApiError(response);
    if (response.statusCode != 200) return null;
    return UnitMatchingCriteria.fromJson(_client.decodeMap(response));
  }

  @override
  Future<UnitMatchingCriteria?> deleteSenderIban({
    required String unitId,
    required String iban,
  }) async {
    final response = await _client
        .delete(
          _client.uri(
            '/api/v1/residents/$unitId/matching-criteria/ibans/${Uri.encodeComponent(iban)}',
          ),
        )
        .timeout(const Duration(seconds: 3));
    _throwApiError(response);
    if (response.statusCode != 200) return null;
    return UnitMatchingCriteria.fromJson(_client.decodeMap(response));
  }

  @override
  Future<UnitMatchingCriteria?> updatePayerNames({
    required String unitId,
    required List<String> names,
  }) async {
    final response = await _client
        .put(
          _client.uri(
            '/api/v1/residents/$unitId/matching-criteria/payer-names',
          ),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'payer_names': names}),
        )
        .timeout(const Duration(seconds: 3));
    _throwApiError(response);
    if (response.statusCode != 200) return null;
    return UnitMatchingCriteria.fromJson(_client.decodeMap(response));
  }

  @override
  Future<PaymentStreamResponseDto?> paymentStream({
    required Map<String, String> query,
  }) async {
    final response = await _client
        .get(_client.uri('/api/v1/payments/stream', query))
        .timeout(const Duration(seconds: 4));
    _throwApiError(response);
    if (response.statusCode != 200) return null;
    return PaymentStreamResponseDto.fromJson(_client.decodeMap(response));
  }

  @override
  Future<DebtAgingReportDto?> debtAgingReport(String siteId) async {
    final response = await _client
        .get(_client.uri('/api/v1/payments/debt-aging', {'site_id': siteId}))
        .timeout(const Duration(seconds: 4));
    _throwApiError(response);
    if (response.statusCode != 200) return null;
    return DebtAgingReportDto.fromJson(_client.decodeMap(response));
  }

  @override
  Future<PaymentReceiptDto?> recordManualPayment({
    required String siteId,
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
    required bool settlesOwnerCapitalDues,
  }) async {
    final response = await _client.postIdempotent(
      _client.uri('/api/v1/payments/record-manual'),
      body: _manualPaymentBody(
        siteId: siteId,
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
      ),
    );
    _throwApiError(response);
    if (response.statusCode != 200 && response.statusCode != 201) return null;
    return PaymentReceiptDto.fromJson(_client.decodeMap(response));
  }

  @override
  Future<ManualPaymentPreviewDto?> previewManualPayment({
    required String siteId,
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
    required bool settlesOwnerCapitalDues,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/payments/record-manual/preview'),
          headers: const {'Content-Type': 'application/json'},
          body: _manualPaymentBody(
            siteId: siteId,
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
          ),
        )
        .timeout(const Duration(seconds: 8));
    _throwApiError(response);
    if (response.statusCode != 200) return null;
    return ManualPaymentPreviewDto.fromJson(_client.decodeMap(response));
  }

  String _manualPaymentBody({
    required String siteId,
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
    required bool settlesOwnerCapitalDues,
  }) => jsonEncode({
    'site_id': siteId,
    'unit_id': unitId,
    'amount': amount.toStringAsFixed(2),
    'payer_name': payerName,
    'payer_role': payerRole,
    'payment_channel': paymentChannel,
    'description': description,
    if (paymentDate != null)
      'payment_date': paymentDate.toUtc().toIso8601String(),
    if (valueDate != null)
      'value_date':
          '${valueDate.year.toString().padLeft(4, '0')}-${valueDate.month.toString().padLeft(2, '0')}-${valueDate.day.toString().padLeft(2, '0')}',
    'settles_owner_capital_dues': settlesOwnerCapitalDues,
    if (targetPeriod != null || targetDueIds.isNotEmpty)
      'designation': {
        'periods': [if (targetPeriod != null) targetPeriod],
        'due_ids': targetDueIds,
        'expense_type': ?targetExpenseType,
        'exact': true,
      }
    else if (targetExpenseType != null || targetDueIds.isNotEmpty)
      'designation': {
        if (targetDueIds.isNotEmpty) 'due_ids': targetDueIds,
        'expense_type': ?targetExpenseType,
      },
  });

  @override
  Future<Map<String, dynamic>?> executeInterLedgerTransfer({
    required String siteId,
    required String unitId,
    required Decimal amount,
    String? note,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/payments/inter-ledger-transfer'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'site_id': siteId,
            'unit_id': unitId,
            'amount': amount.toStringAsFixed(2),
            'note': note,
          }),
        )
        .timeout(const Duration(seconds: 8));
    _throwApiError(response);
    if (response.statusCode != 200) return null;
    return _client.decodeMap(response);
  }

  @override
  Future<List<ReconciliationQueueItem>> openBankLines() async => [
    for (final item in await bankLines())
      if (!item.isApproved && !item.isRejected && !item.isAlreadyUploaded) item,
  ];

  @override
  Future<List<ReconciliationQueueItem>> bankLines() async {
    final response = await _client
        .get(_client.uri('/api/v1/bank/statements/reconciliation-queue'))
        .timeout(const Duration(seconds: 5));
    _throwApiError(response);
    if (response.statusCode != 200) return const [];
    final list = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
    return [
      for (final item in list)
        ReconciliationQueueItem.fromJson(item as Map<String, dynamic>),
    ];
  }

  @override
  Future<PaymentReceiptDto?> financeReceipt(String identifier) async {
    final response = await _client
        .get(
          _client.uri(
            '/api/v1/finance/receipts/${Uri.encodeComponent(identifier)}',
          ),
        )
        .timeout(const Duration(seconds: 4));
    _throwApiError(response);
    if (response.statusCode != 200) return null;
    return PaymentReceiptDto.fromJson(_client.decodeMap(response));
  }

  @override
  Future<PaymentReceiptDto?> receipt({
    required String identifier,
    required String siteId,
  }) async {
    final response = await _client
        .get(
          _client.uri('/api/v1/payments/receipts/$identifier', {
            if (siteId.isNotEmpty) 'site_id': siteId,
          }),
        )
        .timeout(const Duration(seconds: 4));
    _throwApiError(response);
    if (response.statusCode != 200) return null;
    return PaymentReceiptDto.fromJson(_client.decodeMap(response));
  }

  @override
  Future<AdvanceExitSettlement> createAdvanceExitSettlement(
    String unitId, {
    required String kind,
    required String beneficiaryName,
    required String sourceDebtor,
    required String requestKey,
    required Decimal amount,
    String? beneficiaryPersonId,
    String? targetDebtor,
    String? note,
  }) => _paymentsPhase3Repository.createAdvanceExitSettlement(
    unitId,
    kind: kind,
    beneficiaryName: beneficiaryName,
    sourceDebtor: sourceDebtor,
    requestKey: requestKey,
    amount: amount,
    beneficiaryPersonId: beneficiaryPersonId,
    targetDebtor: targetDebtor,
    note: note,
  );
}
