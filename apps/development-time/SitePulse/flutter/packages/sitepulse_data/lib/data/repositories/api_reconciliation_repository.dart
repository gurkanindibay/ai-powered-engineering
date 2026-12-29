import 'dart:convert';

import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/formatting/json_decimal.dart';
import 'package:sitepulse_domain/domain/repositories/reconciliation_repository.dart';

/// HTTP implementation for bank catalogue and site bank-account settings.
class ApiReconciliationRepository implements ReconciliationRepository {
  ApiReconciliationRepository({SitePulseApiClient? client})
    : _client = client ?? SitePulseApiClient.shared;

  final SitePulseApiClient _client;

  @override
  Future<List<BankCatalogEntry>> banks() async {
    final response = await _client.get(_client.uri('/api/v1/site-admin/banks'));
    if (response.statusCode != 200) return const [];
    final payload = json.decode(utf8.decode(response.bodyBytes));
    if (payload is! List) return const [];
    return payload
        .whereType<Map<String, dynamic>>()
        .map(BankCatalogEntry.fromJson)
        .where((bank) => bank.code.isNotEmpty && bank.displayName.isNotEmpty)
        .toList(growable: false);
  }

  @override
  Future<SiteBankAccount?> bankAccount(String siteId) async {
    final response = await _client.get(
      _client.uri('/api/v1/site-admin/bank-account/$siteId'),
    );
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw StateError('Bank account request failed (${response.statusCode}).');
    }
    // `null` means the site has no bank account yet.
    final data = json.decode(utf8.decode(response.bodyBytes));
    return data == null
        ? null
        : SiteBankAccount.fromJson(data as Map<String, dynamic>);
  }

  @override
  Future<SiteBankAccount?> saveBankAccount({
    required String siteId,
    required String bankCode,
    required String iban,
    required String accountHolder,
    required String configuredBy,
  }) async {
    final response = await _client.post(
      _client.uri('/api/v1/site-admin/bank-account/$siteId'),
      headers: const {'Content-Type': 'application/json'},
      body: json.encode({
        'bank_code': bankCode,
        'iban': iban,
        'account_holder': accountHolder,
        'configured_by': configuredBy,
      }),
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      _client.decode(response); // throws ApiException with the server error code (e.g. STEP_UP_REQUIRED)
      return null;
    }
    final data =
        json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (data['id'] == null) return null;
    return SiteBankAccount.fromJson(data);
  }

  @override
  Future<ReconciliationDebtQuote> debtQuote({
    required String siteId,
    required DateTime valueDate,
  }) async {
    final response = await _client.get(
      _client.uri('/api/v1/bank/statements/debt-quote', {
        'site_id': siteId,
        'value_date': valueDate.toIso8601String().split('T').first,
      }),
    );
    if (response.statusCode != 200) {
      throw StateError('Debt quote request failed (${response.statusCode}).');
    }
    return ReconciliationDebtQuote.fromJson(
      json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  @override
  Future<List<ReconciliationQueueItem>> stageQueue({
    required String siteId,
    required List<ReconciliationQueueItem> items,
  }) async {
    if (items.isEmpty) return const [];
    final response = await _client.post(
      _client.uri('/api/v1/bank/statements/reconciliation-queue'),
      headers: const {'Content-Type': 'application/json'},
      body: json.encode({
        'site_id': siteId,
        'matches': items.map((item) => item.toJson(siteId)).toList(),
      }),
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw StateError(
        'Reconciliation queue stage request failed (${response.statusCode}).',
      );
    }
    final payload = json.decode(utf8.decode(response.bodyBytes));
    if (payload is! List) return const [];
    return payload
        .whereType<Map<String, dynamic>>()
        .map(ReconciliationQueueItem.fromJson)
        .toList(growable: false);
  }

  @override
  Future<ReconciliationQueueItem> rejectMatch({
    required String siteId,
    required String matchId,
    required String reason,
  }) async {
    final response = await _client.post(
      _client.uri(
        '/api/v1/bank/statements/reconciliation-queue/${Uri.encodeComponent(matchId)}/reject',
      ),
      headers: const {'Content-Type': 'application/json'},
      body: json.encode({'site_id': siteId, 'reason': reason}),
    );
    // decode throws ApiException with the status and server message on refusal.
    return ReconciliationQueueItem.fromJson(
      _client.decode(response) as Map<String, dynamic>,
    );
  }

  @override
  Future<ReconciliationConfirmOutcome?> confirmMatches({
    required String siteId,
    required List<String> matchIds,
    required List<ReconciliationQueueItem> matches,
    String? optionalMessage,
    required bool rememberSenderIban,
    required bool settlesOwnerCapitalDues,
    Map<String, String> debtorAssignments = const {},
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/bank/statements/confirm-reconciliation'),
          headers: const {'Content-Type': 'application/json'},
          body: json.encode({
            'site_id': siteId,
            'match_ids': matchIds,
            'matches': matches.map((item) => item.toJson(siteId)).toList(),
            'remember_sender_iban': rememberSenderIban,
            'optional_message': optionalMessage,
            if (debtorAssignments.isNotEmpty)
              'debtor_assignments': debtorAssignments,
            'owner_capital_match_ids': settlesOwnerCapitalDues
                ? matchIds
                : <String>[],
          }),
        )
        .timeout(const Duration(seconds: 5));
    if (response.statusCode == 204) return null;
    final body = _client.decode(response);
    if (body is Map<String, dynamic>) {
      return ReconciliationConfirmOutcome.fromJson(body);
    }
    if (body is Map) {
      return ReconciliationConfirmOutcome.fromJson(
        Map<String, dynamic>.from(body),
      );
    }
    return null;
  }

  @override
  Future<Map<String, ReconciliationPayer>> payerRoles({
    required String siteId,
    required List<ReconciliationQueueItem> items,
    Set<String>? selectedMatchIds,
    Map<String, String> debtorAssignments = const {},
    bool settlesOwnerCapitalDues = false,
  }) async {
    final response = await _client.post(
      _client.uri('/api/v1/bank/statements/payer-preview'),
      headers: const {'Content-Type': 'application/json'},
      body: json.encode({
        'site_id': siteId,
        'lines': [
          for (final item in items)
            if ((item.assignedUnitId ?? item.matchedUnitId) != null)
              {
                'match_id': item.matchId,
                'unit_id': item.assignedUnitId ?? item.matchedUnitId,
                'sender_name': item.transaction.senderName,
                'value_date': item.transaction.date.toIso8601String().split('T').first,
                'amount': item.transaction.amount.toString(),
                'description': item.transaction.description,
                if (debtorAssignments[item.matchId] case final role?)
                  'assigned_debtor_role': role,
                if (selectedMatchIds != null)
                  'included_in_batch': selectedMatchIds.contains(item.matchId),
                if (settlesOwnerCapitalDues)
                  'settles_owner_capital_dues': true,
              },
        ],
      }),
    );
    final body = _client.decode(response) as Map<String, dynamic>;
    return {
      for (final line in (body['items'] as List? ?? const []))
        (line as Map<String, dynamic>)['match_id'].toString():
            ReconciliationPayer(
              line['payer_role'].toString(),
              hasPayableDebt: line['has_payable_debt'] as bool? ?? true,
              payableDebt: readDecimalOrNull(line, 'payable_debt'),
              assignmentDebts: line['assignment_debts'] is Map
                  ? {
                      for (final key in (line['assignment_debts'] as Map).keys)
                        key.toString(): readDecimal(line['assignment_debts'], key.toString()),
                    }
                  : null,
              debtors: line['debtors'] is List
                  ? [
                      for (final d in line['debtors'] as List)
                        UnitDebtQuote.fromJson(d as Map<String, dynamic>),
                    ]
                  : null,
            ),
    };
  }
}
