import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_money_field.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/repositories/statement_balance_repository.dart';

import '../../../testing/test_id.dart';
import '../tr_formats.dart';

/// Records the year-end statement balance of each bank account held at the year end (YC3).
class StatementBalanceCard extends StatefulWidget {
  const StatementBalanceCard({
    super.key,
    required this.year,
    required this.repository,
    required this.onSaved,
  });

  final int year;
  final StatementBalanceRepository repository;

  /// Called after a balance is stored, so the year checks can be read again.
  final VoidCallback onSaved;

  @override
  State<StatementBalanceCard> createState() => _StatementBalanceCardState();
}

class _StatementBalanceCardState extends State<StatementBalanceCard> {
  YearEndStatementBalances? _sheet;
  final Map<String, TextEditingController> _fields = {};
  final Map<String, GlobalKey<FormState>> _forms = {};
  String? _saving;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  Decimal? _enteredTotal(YearEndStatementBalances sheet) {
    Decimal total = Decimal.zero;
    var anyParsed = false;
    for (final account in sheet.accounts) {
      final raw = _fields[account.id]?.text ?? '';
      if (raw.trim().isEmpty) continue;
      final parsed = MoneyInput.parse(raw).amount;
      if (parsed == null) return null;
      total += parsed;
      anyParsed = true;
    }
    return anyParsed ? total : null;
  }

  Future<void> _load() async {
    try {
      final sheet = await widget.repository.yearEndStatements(widget.year);
      if (!mounted) return;
      for (final account in sheet.accounts) {
        final balance = account.closingBalance;
        _fields.putIfAbsent(
          account.id,
          () => TextEditingController(
            text: balance == null ? '' : MoneyFormatter.formatPlain(balance),
          )..addListener(_onFieldChanged),
        );
      }
      setState(() => _sheet = sheet);
    } catch (error) {
      _fail('Banka hesapları yüklenemedi.', error);
    }
  }

  Future<void> _save(StatementBalanceAccount account) async {
    if (!(_forms[account.id]?.currentState?.validate() ?? false)) return;
    final balance = MoneyInput.parse(_fields[account.id]!.text).amount!;
    setState(() {
      _saving = account.id;
      _error = null;
    });
    try {
      await widget.repository.recordStatementBalance(
        accountId: account.id,
        businessDate: _sheet!.businessDate,
        closingBalance: balance,
      );
      if (!mounted) return;
      setState(() => _saving = null);
      widget.onSaved();
    } catch (error) {
      _fail('Ekstre bakiyesi kaydedilemedi.', error);
    }
  }

  void _fail(String message, Object error) {
    AppLogger.warn(
      'Statement balance request failed',
      tag: 'YearClose',
      error: error,
    );
    if (!mounted) return;
    setState(() {
      _saving = null;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final sheet = _sheet;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Yıl sonu banka ekstre bakiyeleri',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (sheet != null) Text('Ekstre tarihi: ${trDay('${sheet.businessDate}')}'),
        if (sheet?.ledgerBalance != null) ...[
          const SizedBox(height: 4),
          testId(
            'statement_ledger_balance',
            Text(
              'Sistemdeki defter bakiyesi: ${MoneyFormatter.format(sheet!.ledgerBalance!)}',
              key: const Key('statement_ledger_balance'),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
          if (_enteredTotal(sheet) case final enteredTotal?) ...[
            const SizedBox(height: 2),
            testId(
              'statement_balance_difference',
              Text(
                'Fark: ${MoneyFormatter.format(enteredTotal - sheet.ledgerBalance!)}',
                key: const Key('statement_balance_difference'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: enteredTotal == sheet.ledgerBalance!
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          ],
        ],
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        for (final account
            in sheet?.accounts ?? const <StatementBalanceAccount>[])
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Form(
              key: _forms.putIfAbsent(account.id, GlobalKey<FormState>.new),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: testId(
                      'statement_balance_${account.id}',
                      SpMoneyFormField(
                        key: Key('statement_balance_${account.id}'),
                        controller: _fields[account.id],
                        positive: false,
                        decoration: InputDecoration(
                          labelText: '${account.bankName} (${account.iban})',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  testId(
                    'statement_balance_save_${account.id}',
                    FilledButton(
                      key: Key('statement_balance_save_${account.id}'),
                      onPressed: _saving == null ? () => _save(account) : null,
                      child: const Text('Kaydet'),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
