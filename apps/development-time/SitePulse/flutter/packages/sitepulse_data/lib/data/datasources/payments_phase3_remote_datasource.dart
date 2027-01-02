import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:http/http.dart' as http;

import 'package:sitepulse_domain/domain/formatting/json_decimal.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/management_term_models.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_document_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase2_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/models/payment_reassignment_models.dart';
import 'package:sitepulse_domain/domain/models/period_snapshot.dart';

import 'sitepulse_api_client.dart';

part 'finance_hub_remote_operations.dart';
part 'payment_reassignment_remote_operations.dart';

/// Remote datasource for SPEC-009 finance desk, resident self-service,
/// sale clearance, advance exit settlements, collections, and KVKK endpoints.
class PaymentsPhase3RemoteDatasource {
  final SitePulseApiClient _client;

  PaymentsPhase3RemoteDatasource({SitePulseApiClient? client})
    : _client = client ?? SitePulseApiClient.shared;

  static const _timeout = Duration(seconds: 15);
  static const _json = {'Content-Type': 'application/json'};

  dynamic _decode(http.Response r) {
    try {
      return _client.decode(r);
    } on ApiException catch (error) {
      throw ApiFailure(
        error.statusCode,
        error.message,
        code: error.code,
        traceId: error.traceId,
        details: error.details,
      );
    }
  }

  Future<dynamic> _get(String path, [Map<String, String>? query]) async =>
      _decode(await _client.get(_client.uri(path, query)).timeout(_timeout));

  Future<dynamic> _post(String path, [Object? body]) async => _decode(
    await _client
        .post(
          _client.uri(path),
          headers: _json,
          body: json.encode(body ?? const <String, dynamic>{}),
        )
        .timeout(_timeout),
  );

  Future<dynamic> _put(String path, Object body) async => _decode(
    await _client
        .put(_client.uri(path), headers: _json, body: json.encode(body))
        .timeout(_timeout),
  );

  Future<List<int>> _bytes(String path, [Map<String, String>? query]) async {
    final r = await _client.get(_client.uri(path, query)).timeout(_timeout);
    if (r.statusCode != 200) _decode(r);
    return r.bodyBytes;
  }

  List<Map<String, dynamic>> _rows(dynamic v) =>
      (v as List<dynamic>).map((e) => e as Map<String, dynamic>).toList();

  String _money(Decimal d) => d.toStringAsFixed(2);
  String _date(DateTime d) => d.toIso8601String().substring(0, 10);

  Future<void> closeBillingPeriod(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  }) async {
    await _post('/api/v1/dues/periods/$periodId/close', {
      'accepted_warnings': acceptedWarnings
          .map((warning) => warning.toJson())
          .toList(),
      if (changeNote != null) 'change_note': changeNote,
    });
  }

  Future<void> closeBillingPeriodsThrough(
    String periodId, {
    List<AcceptedCloseWarning> acceptedWarnings = const [],
    String? changeNote,
  }) async {
    await _post('/api/v1/dues/periods/$periodId/close-through', {
      'accepted_warnings': acceptedWarnings
          .map((warning) => warning.toJson())
          .toList(),
      if (changeNote != null) 'change_note': changeNote,
    });
  }

  Future<CloseEvaluation> billingPeriodCloseChecks(String periodId) async =>
      CloseEvaluation.fromJson(
        (await _get('/api/v1/dues/close-checks', {'period_id': periodId}))
            as Map<String, dynamic>,
      );

  Future<List<int>> yearEndPack(int year) =>
      _bytes('/api/v1/fiscal-years/$year/year-end-pack');

  Future<List<FiscalYearUnitStatement>> annualUnitStatements(int year) async =>
      _rows(await _get('/api/v1/fiscal-years/$year/unit-statements'))
          .map(FiscalYearUnitStatement.fromJson)
          .toList();

  Future<List<int>> annualUnitStatementsPdf(int year) =>
      _bytes('/api/v1/fiscal-years/$year/unit-statements/pdf');

  Future<FiscalYearUnitStatement> annualUnitStatement(
    int year,
    String unitId,
  ) async => FiscalYearUnitStatement.fromJson(
    await _get(
      '/api/v1/fiscal-years/$year/units/${Uri.encodeComponent(unitId)}/statement',
    ) as Map<String, dynamic>,
  );

  Future<List<int>> annualUnitStatementPdf(int year, String unitId) => _bytes(
    '/api/v1/fiscal-years/$year/units/${Uri.encodeComponent(unitId)}/statement/pdf',
  );

  Future<FiscalYearAuditReport> auditReport(int year) async =>
      FiscalYearAuditReport.fromJson(
        await _get('/api/v1/fiscal-years/$year/audit-report')
            as Map<String, dynamic>,
      );

  Future<List<int>> auditReportPdf(int year) =>
      _bytes('/api/v1/fiscal-years/$year/audit-report/pdf');

  Future<FiscalYearAuditReport> signAuditReport(
    int year, {
    FiscalYearAuditVote? vote,
    String? summary,
    String? dissentNote,
    bool noIndependentReview = false,
  }) async => FiscalYearAuditReport.fromJson(
    await _post('/api/v1/fiscal-years/$year/audit-report/sign', {
      if (vote != null) 'vote': vote.name.toUpperCase(),
      if (summary != null) 'summary': summary,
      if (dissentNote != null) 'dissent_note': dissentNote,
      'no_independent_review': noIndependentReview,
    }) as Map<String, dynamic>,
  );

  Future<FiscalYearSettings> fiscalYearSettings() async =>
      FiscalYearSettings.fromJson(
        await _get('/api/v1/fiscal-year-settings') as Map<String, dynamic>,
      );

  Future<FiscalYearSettings> updateFiscalYearSettings(int startMonth) async =>
      FiscalYearSettings.fromJson(
        await _put('/api/v1/fiscal-year-settings', {'start_month': startMonth})
            as Map<String, dynamic>,
      );

  Future<bool> updateAuditBoardSettings(bool unanimityRequired) async {
    final result = await _put('/api/v1/fiscal-year-settings/audit-board', {
      'unanimity_required': unanimityRequired,
    }) as Map<String, dynamic>;
    return result['unanimity_required'] as bool;
  }

  Future<List<FiscalYearOverview>> fiscalYears() async =>
      _rows(await _get('/api/v1/fiscal-years'))
          .map(FiscalYearOverview.fromJson)
          .toList();

  Future<List<FiscalYearOverview>> fiscalYearTimeline() async =>
      _rows(await _get('/api/v1/fiscal-years', {'include_open': 'true'}))
          .map(FiscalYearOverview.fromJson)
          .toList();

  Future<FiscalYearSnapshot?> fiscalYearSnapshot(int year) async {
    final detail =
        (await _get('/api/v1/fiscal-years/$year')) as Map<String, dynamic>;
    final snapshot = detail['snapshot'] as Map<String, dynamic>?;
    return snapshot == null ? null : FiscalYearSnapshot.fromJson(snapshot);
  }

  Future<FiscalYearSnapshot> yearClosePreview(int year) async =>
      FiscalYearSnapshot.fromJson(
        (await _get('/api/v1/fiscal-years/$year/close-preview'))
            as Map<String, dynamic>,
      );

  Future<void> startFiscalYearClose(int year) async {
    await _post('/api/v1/fiscal-years/$year/start', const <String, Object?>{});
  }

  Future<void> closeFiscalYear(int year, Map<String, String> reasons) async {
    await _post('/api/v1/fiscal-years/$year/close', {
      'accepted_warnings': [
        for (final entry in reasons.entries)
          {'check_id': entry.key, 'reason': entry.value},
      ],
    });
  }

  Future<List<AccountableManager>> accountableManagers(int year) async {
    final rows =
        await _get('/api/v1/fiscal-years/$year/management') as List<dynamic>;
    final managers = <String, AccountableManager>{};
    for (final value in rows) {
      final row = value as Map<String, dynamic>;
      if (row['role'] == 'SITE_MANAGER') {
        final manager = AccountableManager.fromJson(row);
        managers[manager.userId] = manager;
      }
    }
    return managers.values.toList();
  }

  Future<List<ElectionCandidate>> assemblyElectionCandidates() async =>
      (await electionOptions()).candidates;

  Future<FiscalYearAssemblyDecision> recordFiscalYearAssemblyDecision(
    int year, {
    required String outcome,
    required String decidedOn,
    int callNumber = 1,
    int? decisionId,
    String? notes,
    List<ManagerReleaseDecision> managerReleases = const [],
    AssemblyElection? election,
    AssemblyBudgetAdoption? budget,
  }) async {
    final json = await _post('/api/v1/fiscal-years/$year/assembly-decision', {
      'outcome': outcome,
      'decided_on': decidedOn,
      'call_number': callNumber,
      if (decisionId != null) 'decision_id': decisionId,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      'manager_releases': managerReleases
          .map((release) => release.toJson())
          .toList(),
      if (election != null) 'election': election.toJson(),
      if (budget != null) 'budget': budget.toJson(),
    }) as Map<String, dynamic>;
    return FiscalYearAssemblyDecision.fromJson(json);
  }

  Future<CloseEvaluation> billingYearCloseChecks(int fiscalYear) async =>
      CloseEvaluation.fromJson(
        (await _get('/api/v1/dues/close-checks', {
          'fiscal_year': fiscalYear.toString(),
        })) as Map<String, dynamic>,
      );

  Future<SiteModeStatus> siteMode() async => SiteModeStatus.fromJson(
    (await _get('/api/v1/site-mode')) as Map<String, dynamic>,
  );

  Future<SiteModeStatus> updateSiteMode({required bool simple}) async =>
      SiteModeStatus.fromJson(
        (await _put('/api/v1/site-mode', {
          'mode': simple ? 'SIMPLE' : 'STANDARD',
        })) as Map<String, dynamic>,
      );

  Future<BillingPeriodClosePolicy> billingPeriodClosePolicy() async =>
      BillingPeriodClosePolicy.fromJson(
        (await _get('/api/v1/billing-period-close-policy'))
            as Map<String, dynamic>,
      );

  Future<BillingPeriodClosePolicy> updateBillingPeriodClosePolicy(
    BillingPeriodClosePolicy policy,
  ) async => BillingPeriodClosePolicy.fromJson(
    (await _put('/api/v1/billing-period-close-policy', policy.toJson()))
        as Map<String, dynamic>,
  );

  Future<DuesPeriodSummary> billingPeriodSummary(String periodId) async =>
      DuesPeriodSummary.fromJson(
        (await _get('/api/v1/dues/periods/$periodId/summary'))
            as Map<String, dynamic>,
      );

  Future<DuesPeriodCollection> billingPeriodCollection(String periodId) async =>
      DuesPeriodCollection.fromJson(
        (await _get('/api/v1/dues/periods/$periodId/collection'))
            as Map<String, dynamic>,
      );

  Future<List<PeriodSnapshot>> billingPeriodSnapshots(String periodId) async =>
      _rows(await _get('/api/v1/dues/periods/$periodId/snapshots'))
          .map(PeriodSnapshot.fromJson)
          .toList();

  Future<List<int>> closingPackPdf(String periodId, int? version) => _bytes(
    '/api/v1/dues/periods/$periodId/closing-pack',
    version == null ? null : {'version': version.toString()},
  );

  Future<Map<String, dynamic>> requestBillingPeriodReopen(
    String periodId,
    String reason,
  ) async =>
      (await _post('/api/v1/dues/periods/$periodId/reopen', {'reason': reason}))
          as Map<String, dynamic>;

  /// One request for the month and every later closed month (RO-1, RC-7).
  Future<Map<String, dynamic>> requestBillingPeriodReopenWithLaterMonths(
    String periodId,
    String reason,
  ) async => (await _post(
    '/api/v1/dues/periods/$periodId/reopen-with-later-months',
    {'reason': reason},
  )) as Map<String, dynamic>;

  /// Units whose sent statements a reopen could change (RO-7).
  Future<ReopenImpact> reopenImpact(
    String periodId, {
    bool includeLaterMonths = false,
  }) async => ReopenImpact.fromJson(
    (await _get('/api/v1/dues/periods/$periodId/reopen-impact', {
      'include_later_months': includeLaterMonths.toString(),
    })) as Map<String, dynamic>,
  );

  Future<List<PeriodReopenRequest>> periodReopenRequests({
    String? status,
  }) async => _rows(
    await _get('/api/v1/dues/period-reopen-requests', {'status': ?status}),
  ).map(PeriodReopenRequest.fromJson).toList();

  Future<void> decideBillingPeriodReopen(
    String requestId,
    bool approve, {
    String? note,
  }) => _post('/api/v1/dues/period-reopen-requests/$requestId/decide', {
    'approve': approve,
    'decision_note': ?note,
  });

  Future<void> withdrawBillingPeriodReopen(String requestId) =>
      _post('/api/v1/dues/period-reopen-requests/$requestId/withdraw', {});

  Future<PrivacyStatus> privacyStatus() async =>
      PrivacyStatus.fromJson(await _get('/api/v1/kvkk/me'));

  Future<PrivacyStatus> acknowledgePrivacy() async =>
      PrivacyStatus.fromJson(await _post('/api/v1/kvkk/me/acknowledge'));

  Future<PrivacyStatus> setConsent(String channel, bool granted) async =>
      PrivacyStatus.fromJson(
        await _put('/api/v1/kvkk/me/consents', {
          'consents': [
            {'channel': channel, 'granted': granted},
          ],
        }),
      );

  Future<void> publishPrivacyNotice(String title, String body) =>
      _post('/api/v1/kvkk/privacy-notices', {'title': title, 'body': body});

  Future<List<AccessLogItem>> accessLog() async =>
      _rows(await _get('/api/v1/kvkk/access-log'))
          .map(AccessLogItem.fromJson)
          .toList();

  Future<Map<String, dynamic>> debtorExport() async =>
      (await _get('/api/v1/kvkk/debtor-export')) as Map<String, dynamic>;

  Future<VirmanRequestItem> requestVirman(
    String unitId,
    Decimal amount, {
    String? note,
  }) async => VirmanRequestItem.fromJson(
    await _post('/api/v1/residents/$unitId/virman-requests', {
      'amount': _money(amount),
      if (note != null && note.isNotEmpty) 'note': note,
    }),
  );

  Future<List<VirmanRequestItem>> unitVirmanRequests(String unitId) async =>
      _rows(await _get('/api/v1/residents/$unitId/virman-requests'))
          .map(VirmanRequestItem.fromJson)
          .toList();

  Future<List<VirmanRequestItem>> siteVirmanRequests() async =>
      _rows(await _get('/api/v1/resident-requests/virman'))
          .map(VirmanRequestItem.fromJson)
          .toList();

  Future<void> decideVirman(int id, bool approve, {String? note}) => _post(
    '/api/v1/resident-requests/virman/$id/decide',
    {'approve': approve, 'note': ?note},
  );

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
  }) async => AdvanceExitSettlement.fromJson(
    await _post('/api/v1/site-admin/units/$unitId/advance-exit-settlements', {
      'kind': kind,
      'beneficiary_name': beneficiaryName,
      'source_debtor': sourceDebtor,
      'request_key': requestKey,
      'amount': _money(amount),
      'beneficiary_person_id': ?beneficiaryPersonId,
      'target_debtor': ?targetDebtor,
      if (note != null && note.isNotEmpty) 'note': note,
    }),
  );

  Future<List<AdvanceExitSettlement>> advanceExitSettlements() async =>
      _rows(await _get('/api/v1/site-admin/advance-exit-settlements'))
          .map(AdvanceExitSettlement.fromJson)
          .toList();

  Future<void> decideAdvanceExitSettlement(
    int id, {
    required bool approve,
    String? paymentReference,
    String? note,
  }) => _post('/api/v1/site-admin/advance-exit-settlements/$id/decide', {
    'approve': approve,
    if (paymentReference != null && paymentReference.isNotEmpty)
      'payment_reference': paymentReference,
    if (note != null && note.isNotEmpty) 'note': note,
  });

  Future<DisputeItem> dispute(
    String unitId,
    String dueId,
    String reason,
  ) async => DisputeItem.fromJson(
    await _post('/api/v1/residents/$unitId/disputes', {
      'due_id': dueId,
      'reason': reason,
    }),
  );

  Future<SaleClearance> saleClearance(
    String unitId, {
    DateTime? effectiveDate,
  }) async => SaleClearance.fromJson(
    await _get('/api/v1/site-admin/units/$unitId/sale-clearance', {
      if (effectiveDate != null) 'effective_date': _date(effectiveDate),
    }) as Map<String, dynamic>,
  );

  Future<List<int>> saleClearanceCsv(
    String unitId, {
    DateTime? effectiveDate,
  }) => _bytes('/api/v1/site-admin/units/$unitId/sale-clearance', {
    'format': 'csv',
    if (effectiveDate != null) 'effective_date': _date(effectiveDate),
  });

  Future<List<SellerPaysOverrideItem>> sellerPaysOverrides() async =>
      _rows(await _get('/api/v1/site-admin/seller-pays-overrides'))
          .map(SellerPaysOverrideItem.fromJson)
          .toList();

  Future<void> decideSellerPaysOverride(
    int id, {
    required bool approve,
    String? note,
  }) => _post('/api/v1/site-admin/seller-pays-overrides/$id/decide', {
    'approve': approve,
    if (note != null && note.isNotEmpty) 'note': note,
  });

  Future<List<DisputeItem>> unitDisputes(String unitId) async =>
      _rows(await _get('/api/v1/residents/$unitId/disputes'))
          .map(DisputeItem.fromJson)
          .toList();

  Future<List<DisputeItem>> siteDisputes() async =>
      _rows(await _get('/api/v1/resident-requests/disputes'))
          .map(DisputeItem.fromJson)
          .toList();

  Future<List<WaitingApproval>> waitingApprovals() async =>
      _rows(await _get('/api/v1/approvals/waiting'))
          .map(WaitingApproval.fromJson)
          .toList();

  Future<void> resolveDispute(int id, bool accept, String note) => _post(
    '/api/v1/resident-requests/disputes/$id/resolve',
    {'accept': accept, 'note': note},
  );

  Future<CardPaymentIntent> payDesignated(
    String unitId,
    Decimal amount,
    List<String> dueIds, {
    bool saveCard = false,
    int installments = 1,
    bool paysTenantLiability = false,
  }) async => CardPaymentIntent.fromJson(
    await _post('/api/v1/residents/$unitId/payment-intents', {
      'amount': _money(amount),
      if (dueIds.isNotEmpty) 'designation': {'due_ids': dueIds, 'exact': true},
      if (paysTenantLiability) 'pays_tenant_liability': true,
      'save_card': saveCard,
      'installments': installments,
    }),
  );

  Future<AutopayOverviewData> autopay(String unitId) async =>
      AutopayOverviewData.fromJson(
        await _get('/api/v1/residents/$unitId/autopay'),
      );

  Future<void> createMandate(String unitId, int cardId, {Decimal? maxAmount}) =>
      _post('/api/v1/residents/$unitId/autopay/mandates', {
        'payment_method_id': cardId,
        if (maxAmount != null) 'max_amount': _money(maxAmount),
      });

  Future<void> cancelMandate(String unitId, int mandateId) =>
      _post('/api/v1/residents/$unitId/autopay/mandates/$mandateId/cancel');

  Future<List<ExpenseItem>> expenses() async =>
      _rows(await _get('/api/v1/accounting/expenses'))
          .map(ExpenseItem.fromJson)
          .toList();

  Future<void> approveExpense(int id) =>
      _post('/api/v1/accounting/expenses/$id/approve');

  Future<void> rejectExpense(int id, String reason) =>
      _post('/api/v1/accounting/expenses/$id/reject', {'reason': reason});

  Future<void> payExpense(int id, Decimal amount) => _post(
    '/api/v1/accounting/expenses/$id/payments',
    {'amount': _money(amount)},
  );

  Future<TrialBalanceData> trialBalance() async =>
      TrialBalanceData.fromJson(await _get('/api/v1/accounting/trial-balance'));

  Future<List<int>> accountReportPdf(int year) => _bytes(
    '/api/v1/accounting/account-report',
    {'year': '$year', 'format': 'pdf'},
  );

  Future<List<CaseItem>> cases() async =>
      _rows(await _get('/api/v1/collections/cases'))
          .map(CaseItem.fromJson)
          .toList();

  Future<CollectionsWorkspaceData> collectionsWorkspace({
    String? period,
    String? blockId,
    String? bucket,
  }) async => CollectionsWorkspaceData.fromJson(
    (await _get('/api/v1/collections/workspace', {
      'period': ?period,
      'block_id': ?blockId,
      'bucket': ?bucket,
    })) as Map<String, dynamic>,
  );

  Future<String> sendCollectionReminder(
    String unitId, {
    required String debtorType,
  }) async {
    final result = (await _post('/api/v1/collections/reminders', {
      'unit_id': unitId,
      'debtor_type': debtorType,
    })) as Map<String, dynamic>;
    final status = result['status'].toString();
    if (status == 'SENT' && (result['failed_recipients'] as num? ?? 0) > 0) {
      return 'PARTIAL';
    }
    // The backend sets `already_sent` only for a SENT row (`send_reminder`);
    // a blocked or failed repeat keeps its own status.
    return status == 'SENT' && result['already_sent'] == true
        ? 'ALREADY_SENT'
        : status;
  }

  Future<PaymentPromiseItem> recordPaymentPromise(
    String unitId,
    Decimal amount,
    DateTime promisedOn, {
    required String debtorType,
    String? note,
  }) async => PaymentPromiseItem.fromJson(
    (await _post('/api/v1/collections/promises', {
      'unit_id': unitId,
      'debtor_type': debtorType,
      'promised_amount': _money(amount),
      'promised_on': _date(promisedOn),
      'note': ?note,
    })) as Map<String, dynamic>,
  );

  Future<List<PaymentPlanApprover>> paymentPlanApprovers() async =>
      _rows(await _get('/api/v1/payment-plans/approvers'))
          .map(PaymentPlanApprover.fromJson)
          .toList();

  Future<void> createPaymentPlan(
    String unitId, {
    required String debtorType,
    required int installmentCount,
    required DateTime firstDueDate,
  }) => _post('/api/v1/payment-plans', {
    'unit_id': unitId,
    'debtor_type': debtorType,
    'installment_count': installmentCount,
    'first_due_date': _date(firstDueDate),
  });

  Future<void> decidePaymentPlan(int id, bool approve, {String? note}) => _post(
    '/api/v1/payment-plans/$id/decide',
    {'approve': approve, 'note': ?note},
  );

  Future<void> openCollectionCase(
    String unitId, {
    required String debtorType,
    String? note,
  }) => _post('/api/v1/collections/cases', {
    'unit_id': unitId,
    'debtor_type': debtorType,
    'note': ?note,
  });

  Future<void> advanceCase(int id, String toStatus, {String? lawyerName}) =>
      _post('/api/v1/collections/cases/$id/advance', {
        'to_status': toStatus,
        'lawyer_name': ?lawyerName,
      });

  Future<List<int>> evidencePackPdf(int id) =>
      _bytes('/api/v1/collections/cases/$id/evidence-pack', {'format': 'pdf'});

  Future<String> lawyerLink(int id) async => ((await _post(
    '/api/v1/collections/cases/$id/lawyer-access',
  )) as Map<String, dynamic>)['pack_url'].toString();

  Future<List<PlanItem>> plans() async =>
      _rows(await _get('/api/v1/payment-plans'))
          .map(PlanItem.fromJson)
          .toList();

  Future<List<PlanItem>> unitPlans(String unitId) async =>
      _rows(await _get('/api/v1/residents/$unitId/payment-plans'))
          .map(PlanItem.fromJson)
          .toList();

  Future<List<AdjustmentItem>> adjustments() async =>
      _rows(await _get('/api/v1/adjustments'))
          .map(AdjustmentItem.fromJson)
          .toList();

  Future<void> decideAdjustment(int id, bool approve, {String? note}) => _post(
    '/api/v1/adjustments/$id/decide',
    {'approve': approve, if (note != null) 'note': note},
  );

  Future<Map<String, dynamic>> runDunning({bool preview = false}) async =>
      (await _post('/api/v1/dunning/run', {'preview': preview}))
          as Map<String, dynamic>;

  Future<ManagementOverview> managementOverview() async =>
      ManagementOverview.fromJson(
        (await _get('/api/v1/management-terms')) as Map<String, dynamic>,
      );

  Future<ElectionOptions> electionOptions() async => ElectionOptions.fromJson(
    (await _get('/api/v1/management-terms/election-options'))
        as Map<String, dynamic>,
  );

  Future<void> recordElection({
    required int decisionId,
    required List<String> managerUserIds,
    required List<String> auditorUserIds,
    int? handoverDays,
  }) async {
    await _post('/api/v1/management-terms/elections', {
      'decision_id': decisionId,
      'manager_user_ids': managerUserIds,
      'auditor_user_ids': auditorUserIds,
      if (handoverDays != null) 'handover_days': handoverDays,
    });
  }

  Future<ManagementOverview> completeHandover({String? targetUserId}) async =>
      ManagementOverview.fromJson(
        (await _post('/api/v1/management-terms/handover-complete', {
          if (targetUserId != null) 'target_user_id': targetUserId,
        })) as Map<String, dynamic>,
      );

  Future<void> setManagementTermYears(int years) async {
    await _put('/api/v1/management-terms/settings', {'term_years': years});
  }

  Future<void> setAssemblySchedule({int? month, String? article}) async {
    await _put('/api/v1/management-terms/assembly-schedule', {
      'plan_month': month,
      'plan_article': article,
    });
  }

  Future<List<DecisionItem>> decisions() async =>
      _rows(await _get('/api/v1/assembly/decisions'))
          .map(DecisionItem.fromJson)
          .toList();

  Future<CollectionAnalyticsData> analytics() async =>
      CollectionAnalyticsData.fromJson(
        await _get('/api/v1/analytics/collections', {'months': '6'}),
      );
}
