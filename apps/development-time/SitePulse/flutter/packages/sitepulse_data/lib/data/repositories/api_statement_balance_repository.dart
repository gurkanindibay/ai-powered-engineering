import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_domain/domain/repositories/statement_balance_repository.dart';

/// HTTP implementation of the year-end statement balances.
class ApiStatementBalanceRepository implements StatementBalanceRepository {
  ApiStatementBalanceRepository({SitePulseApiClient? client})
    : _client = client ?? SitePulseApiClient.shared;

  final SitePulseApiClient _client;

  @override
  Future<YearEndStatementBalances> yearEndStatements(int year) async {
    final response = await _client.get(
      _client.uri('/api/v1/bank-matching/year-end-statements', {'year': year}),
    );
    if (response.statusCode != 200) {
      throw StateError(
        'Statement balance request failed (${response.statusCode}).',
      );
    }
    return YearEndStatementBalances.fromJson(
      json.decode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
    );
  }

  @override
  Future<void> recordStatementBalance({
    required String accountId,
    required String businessDate,
    required Decimal closingBalance,
  }) async {
    final response = await _client.post(
      _client.uri('/api/v1/bank-matching/daily-reconciliation'),
      headers: const {'Content-Type': 'application/json'},
      body: json.encode({
        'business_date': businessDate,
        'bank_closing_balance': closingBalance.toString(),
        'site_bank_account_id': accountId,
        'lines': const <Object>[],
        'balance_only': true,
      }),
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw StateError(
        'Statement balance could not be saved (${response.statusCode}).',
      );
    }
  }
}
