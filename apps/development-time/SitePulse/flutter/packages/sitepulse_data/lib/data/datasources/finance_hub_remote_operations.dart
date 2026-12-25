part of 'payments_phase3_remote_datasource.dart';

/// Accounting, retention, dunning and adjustment operations for the Finance Hub.
extension FinanceHubRemoteOperations on PaymentsPhase3RemoteDatasource {
  Future<List<FinanceVendor>> vendors() async =>
      _rows(await _get('/api/v1/accounting/vendors'))
          .map(
            (j) => (
              id: j['id'] as int,
              name: j['name'] as String,
              taxId: j['tax_id'] as String,
              active: j['active'] == true,
              iban: j['iban'] as String?,
              email: j['email'] as String?,
              phone: j['phone'] as String?,
            ),
          )
          .toList();

  Future<void> createVendor(
    String name,
    String taxId, {
    String? iban,
    String? email,
    String? phone,
  }) async {
    await _post('/api/v1/accounting/vendors', {
      'name': name,
      'tax_id': taxId,
      'iban': iban,
      'email': email,
      'phone': phone,
    });
  }

  Future<void> createExpense(ExpenseDraft draft) async {
    await _post('/api/v1/accounting/expenses', {
      'vendor_id': draft.vendorId,
      'invoice_number': draft.invoiceNumber,
      'invoice_date': _date(draft.invoiceDate),
      if (draft.dueDate case final date?) 'due_date': _date(date),
      'category': draft.category,
      'net_amount': _money(draft.net),
      'vat_amount': _money(draft.vat),
      'description': draft.description,
      'document_ref': draft.documentRef,
      'post_in_open_month': draft.postInOpenMonth,
    });
  }

  Future<Decimal> expenseApprovalLimit() async => readDecimal(
    await _get('/api/v1/accounting/approval-policy') as Map<String, dynamic>,
    'manager_limit',
  );

  Future<void> setExpenseApprovalLimit(Decimal limit) async {
    await _put('/api/v1/accounting/approval-policy', {
      'manager_limit': _money(limit),
    });
  }

  Future<List<FinanceAccount>> financeAccounts() async =>
      _rows(await _get('/api/v1/accounting/chart'))
          .map((j) => (code: j['code'] as String, name: j['name'] as String))
          .toList();

  Future<List<FinanceJournalEntry>> journalEntries({
    DateTime? from,
    DateTime? to,
  }) async =>
      _rows(
            await _get('/api/v1/accounting/journal', {
              if (from != null) 'from': _date(from),
              if (to != null) 'to': _date(to),
            }),
          )
          .map(
            (j) => (
              id: j['id'] as String? ?? '',
              date: j['date'] as String,
              reference: j['reference'] as String,
              source: j['source'] as String,
              description: j['description'] as String,
              unitId: j['unit_id']?.toString(),
              unitLabel: j['unit_label'] as String?,
              lines: _rows(j['lines'])
                  .map(
                    (line) => (
                      code: line['account_code'] as String,
                      name: line['account_name'] as String,
                      debit: readDecimal(line, 'debit'),
                      credit: readDecimal(line, 'credit'),
                    ),
                  )
                  .toList(),
            ),
          )
          .toList();

  Future<void> createJournalEntry(JournalDraft draft) async {
    await _post('/api/v1/accounting/journal', {
      if (draft.date case final date?) 'entry_date': _date(date),
      'kind': draft.kind,
      'description': draft.description,
      'lines': [
        for (final line in draft.lines)
          {
            'account_code': line.code,
            'debit': _money(line.debit),
            'credit': _money(line.credit),
          },
      ],
    });
  }

  Future<FinanceBudgetReport> financeBudgetReport(int year) async {
    final j = await _get('/api/v1/accounting/budget-vs-actual', {
      'year': '$year',
    }) as Map<String, dynamic>;
    return (
      year: j['fiscal_year'] as int,
      totalBudgeted: readDecimal(j, 'total_budgeted'),
      totalActual: readDecimal(j, 'total_actual'),
      rows: _rows(j['rows'])
          .map(
            (row) => (
              category: row['category'] as String,
              budgeted: readDecimal(row, 'budgeted'),
              actual: readDecimal(row, 'actual'),
              variance: readDecimal(row, 'variance'),
            ),
          )
          .toList(),
    );
  }

  Future<FinanceReserveReport> financeReserveReport(int year) async {
    final j = await _get('/api/v1/accounting/reserve-fund', {
      'year': '$year',
    }) as Map<String, dynamic>;
    return (
      year: j['fiscal_year'] as int,
      target: readDecimal(j, 'target'),
      allocated: readDecimal(j, 'allocated'),
      used: readDecimal(j, 'used'),
      balance: readDecimal(j, 'balance'),
    );
  }

  Future<FinanceDunningPolicy> dunningPolicy() async {
    final j = await _get('/api/v1/dunning/policy') as Map<String, dynamic>;
    return (
      enabled: j['enabled'] == true,
      steps: _rows(j['steps'])
          .map(
            (step) => (
              days: step['day_offset'] as int,
              kind: step['kind'] as String,
              channel: step['channel'] as String,
            ),
          )
          .toList(),
    );
  }

  Future<void> setDunningPolicy(FinanceDunningPolicy policy) async {
    await _put('/api/v1/dunning/policy', {
      'enabled': policy.enabled,
      'steps': [
        for (final step in policy.steps)
          {'day_offset': step.days, 'kind': step.kind, 'channel': step.channel},
      ],
    });
  }

  Future<List<FinanceDunningAction>> dunningActions() async =>
      _rows(await _get('/api/v1/dunning/actions'))
          .map(
            (j) => (
              id: j['id'] as int,
              dueId: j['due_id'] as String,
              unitLabel: j['unit_label'] as String? ?? '',
              debtorName: j['debtor_name'] as String? ?? '',
              period: j['period'] as String? ?? '',
              date: j['executed_on'] as String,
              kind: j['kind'] as String,
              channel: j['channel'] as String,
              outcome: j['outcome'] as String,
            ),
          )
          .toList();

  Future<List<int>> noticeLetterPdf(String dueId) async =>
      _bytes('/api/v1/dunning/notice-letter/${Uri.encodeComponent(dueId)}');

  Future<FinanceRetentionReview> retentionReview() async => _retentionReview(
    await _get('/api/v1/kvkk/retention') as Map<String, dynamic>,
  );

  Future<void> setRetentionMonths(String category, int months) async {
    await _put('/api/v1/kvkk/retention', {
      'category': category,
      'retention_months': months,
    });
  }

  Future<FinanceRetentionReview> purgeRetention() async => _retentionReview(
    await _post('/api/v1/kvkk/retention/purge') as Map<String, dynamic>,
  );

  Future<void> requestAdjustment(
    String dueId,
    AdjustmentKind kind,
    String reason, {
    Decimal? amount,
  }) async {
    await _post('/api/v1/adjustments', {
      'due_id': dueId,
      'kind': kind.code,
      'reason': reason,
      if (amount != null) 'amount': _money(amount),
    });
  }

  FinanceRetentionReview _retentionReview(Map<String, dynamic> j) => (
    purged: j['purged'] as int,
    rows: _rows(j['rows'])
        .map(
          (row) => (
            category: row['category'] as String,
            months: row['retention_months'] as int,
            expired: row['records_past_retention'] as int,
            purgeable: row['purgeable'] == true,
          ),
        )
        .toList(),
  );
}
