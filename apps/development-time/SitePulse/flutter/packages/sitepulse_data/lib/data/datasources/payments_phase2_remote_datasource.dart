import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:http/http.dart' as http;

import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/resident_year_statement.dart';
import 'sitepulse_api_client.dart';

/// Remote datasource for SPEC-007 statements, receipt PDFs, card intents,
/// receipt reversal, and operating budgets.
class PaymentsPhase2RemoteDatasource {
  final SitePulseApiClient _client;

  PaymentsPhase2RemoteDatasource({SitePulseApiClient? client})
      : _client = client ?? SitePulseApiClient.shared;

  static const _timeout = Duration(seconds: 10);
  static const _json = {'Content-Type': 'application/json'};

  dynamic _decode(http.Response r) {
    try {
      return _client.decode(r);
    } on ApiException catch (e) {
      throw ApiFailure(
        e.statusCode,
        e.message,
        code: e.code,
        traceId: e.traceId,
        details: e.details,
      );
    }
  }

  Map<String, dynamic>? _site(String? siteId) =>
      siteId == null || siteId.isEmpty ? null : {'site_id': siteId};

  String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<ResidentStatement> statement(String unitId) async {
    final r = await _client
        .get(_client.uri('/api/v1/residents/$unitId/statement'))
        .timeout(_timeout);
    return ResidentStatement.fromJson(_decode(r) as Map<String, dynamic>);
  }

  Future<ResidentStatement> openDues(String unitId) async {
    final r = await _client
        .get(_client.uri('/api/v1/collections/open-dues/$unitId'))
        .timeout(_timeout);
    return ResidentStatement.fromJson(_decode(r) as Map<String, dynamic>);
  }

  Future<List<int>> statementPdf(String unitId) async {
    final r = await _client
        .get(_client.uri('/api/v1/residents/$unitId/statement/pdf'))
        .timeout(_timeout);
    if (r.statusCode != 200) _decode(r);
    return r.bodyBytes;
  }

  Future<List<ResidentYearStatement>> yearStatements(String unitId) async {
    final r = await _client
        .get(_client.uri('/api/v1/residents/$unitId/year-statements'))
        .timeout(_timeout);
    return (_decode(r) as List<dynamic>)
        .map((e) => ResidentYearStatement.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<int>> yearStatementPdf(String unitId, int fiscalYear) async {
    final r = await _client
        .get(_client.uri(
          '/api/v1/residents/$unitId/year-statements/$fiscalYear/pdf',
        ))
        .timeout(_timeout);
    if (r.statusCode != 200) _decode(r);
    return r.bodyBytes;
  }

  Future<List<int>> receiptPdf(String receiptNumber, {String? siteId}) async {
    final r = await _client
        .get(_client.uri(
          '/api/v1/payments/receipts/$receiptNumber/pdf',
          _site(siteId),
        ))
        .timeout(_timeout);
    if (r.statusCode != 200) _decode(r);
    return r.bodyBytes;
  }

  Future<CardPaymentIntent> createCardPayment(
    String unitId,
    Decimal amount, {
    String? debtorType,
    bool paysTenantLiability = false,
  }) async {
    final r = await _client
        .post(
          _client.uri('/api/v1/residents/$unitId/payment-intents'),
          headers: _json,
          body: json.encode({
            'amount': amount.toStringAsFixed(2),
            'debtor_type': ?debtorType,
            if (paysTenantLiability) 'pays_tenant_liability': true,
          }),
        )
        .timeout(_timeout);
    return CardPaymentIntent.fromJson(_decode(r) as Map<String, dynamic>);
  }

  Future<CardPaymentIntent> cardPayment(String unitId, String intentId) async {
    final r = await _client
        .get(_client.uri('/api/v1/residents/$unitId/payment-intents/$intentId'))
        .timeout(_timeout);
    return CardPaymentIntent.fromJson(_decode(r) as Map<String, dynamic>);
  }

  Future<String> reverseReceipt(
    String receiptNumber,
    String reason, {
    String? siteId,
  }) async {
    final r = await _client
        .post(
          _client.uri('/api/v1/payments/reverse'),
          headers: _json,
          body: json.encode({
            'receipt': receiptNumber,
            'reason': reason,
            if (siteId != null && siteId.isNotEmpty) 'site_id': siteId,
          }),
        )
        .timeout(_timeout);
    final body = _decode(r) as Map<String, dynamic>;
    return (body['reversal_receipt'] as Map<String, dynamic>)['receipt_number']
        .toString();
  }

  Future<List<OperatingBudget>> budgets({String? siteId}) async {
    final r = await _client
        .get(_client.uri('/api/v1/operating-budgets', _site(siteId)))
        .timeout(_timeout);
    return (_decode(r) as List<dynamic>)
        .map((e) => OperatingBudget.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<BudgetCompliance> compliance({String? siteId}) async {
    final r = await _client
        .get(_client.uri('/api/v1/operating-budgets/compliance', _site(siteId)))
        .timeout(_timeout);
    return BudgetCompliance.fromJson(_decode(r) as Map<String, dynamic>);
  }

  Future<OperatingBudget> createBudget(
    int fiscalYear,
    List<BudgetLine> lines, {
    String? siteId,
    String? notes,
  }) async {
    final r = await _client
        .post(
          _client.uri('/api/v1/operating-budgets', _site(siteId)),
          headers: _json,
          body: json.encode({
            'fiscal_year': fiscalYear,
            'lines': lines.map((l) => l.toJson()).toList(),
            if (notes != null && notes.trim().isNotEmpty) 'notes': notes,
          }),
        )
        .timeout(_timeout);
    return OperatingBudget.fromJson(_decode(r) as Map<String, dynamic>);
  }

  Future<OperatingBudget> previewBudget(
    int fiscalYear,
    List<BudgetLine> lines, {
    String? siteId,
  }) async {
    final r = await _client
        .post(
          _client.uri('/api/v1/operating-budgets/preview', _site(siteId)),
          headers: _json,
          body: json.encode({
            'fiscal_year': fiscalYear,
            'lines': lines.map((l) => l.toJson()).toList(),
          }),
        )
        .timeout(_timeout);
    return OperatingBudget.fromJson(_decode(r) as Map<String, dynamic>);
  }

  Future<OperatingBudget> _action(
    String budgetId,
    String action,
    Map<String, dynamic> body, {
    String? siteId,
  }) async {
    final r = await _client
        .post(
          _client.uri('/api/v1/operating-budgets/$budgetId/$action', _site(siteId)),
          headers: _json,
          body: json.encode(body),
        )
        .timeout(_timeout);
    return OperatingBudget.fromJson(_decode(r) as Map<String, dynamic>);
  }

  Future<OperatingBudget> issueInterim(String id, {String? siteId}) =>
      _action(id, 'issue-interim', {}, siteId: siteId);

  Future<OperatingBudget> approve(
    String id,
    String decisionRef,
    DateTime decisionDate, {
    String? siteId,
  }) =>
      _action(
        id,
        'approve',
        {
          'assembly_decision_ref': decisionRef,
          'assembly_decision_date': _day(decisionDate),
        },
        siteId: siteId,
      );

  Future<OperatingBudget> reject(
    String id,
    String reason, {
    String? siteId,
  }) =>
      _action(id, 'reject', {'reason': reason}, siteId: siteId);

  Future<OperatingBudget> finalize(String id, {String? siteId}) =>
      _action(id, 'finalize', {}, siteId: siteId);

  Future<OperatingBudget> recordService(
    String id,
    String unitId,
    String recipient,
    String method,
    DateTime servedOn, {
    String? siteId,
  }) =>
      _action(
        id,
        'service',
        {
          'unit_id': unitId,
          'recipient_name': recipient,
          'method': method,
          'served_on': _day(servedOn),
        },
        siteId: siteId,
      );

  Future<OperatingBudget> fileObjection(
    String id,
    String unitId,
    String objector,
    String reason, {
    String? siteId,
  }) =>
      _action(
        id,
        'objections',
        {
          'unit_id': unitId,
          'objector_name': objector,
          'reason': reason,
        },
        siteId: siteId,
      );

  Future<OperatingBudget> resolveObjection(
    String id,
    String objectionId,
    String status, {
    String? siteId,
  }) =>
      _action(
        id,
        'objections/$objectionId/resolve',
        {'status': status},
        siteId: siteId,
      );

  Future<void> deleteDraft(String id, {String? siteId}) async {
    final r = await _client
        .delete(_client.uri('/api/v1/operating-budgets/$id', _site(siteId)))
        .timeout(_timeout);
    if (r.statusCode != 204) _decode(r);
  }

  Future<BudgetCompliance> setPolicy(bool require, {String? siteId}) async {
    final r = await _client
        .put(
          _client.uri('/api/v1/operating-budgets/policy', _site(siteId)),
          headers: _json,
          body: json.encode({'require_operating_budget': require}),
        )
        .timeout(_timeout);
    return BudgetCompliance.fromJson(_decode(r) as Map<String, dynamic>);
  }

  Future<bool> prorationPolicy({String? siteId}) async {
    final r = await _client
        .get(_client.uri('/api/v1/site-admin/proration-policy', _site(siteId)))
        .timeout(_timeout);
    return (_decode(r) as Map<String, dynamic>)['proration_enabled'] as bool? ??
        false;
  }

  Future<bool> setProrationPolicy(bool enabled, {String? siteId}) async {
    final r = await _client
        .put(
          _client.uri('/api/v1/site-admin/proration-policy', _site(siteId)),
          headers: _json,
          body: json.encode({'proration_enabled': enabled}),
        )
        .timeout(_timeout);
    return (_decode(r) as Map<String, dynamic>)['proration_enabled'] as bool? ??
        false;
  }
}
