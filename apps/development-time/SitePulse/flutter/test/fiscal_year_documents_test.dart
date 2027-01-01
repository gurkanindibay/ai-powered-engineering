@Tags(['finance'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/year_close/fiscal_year_documents.dart';
import 'package:sitepulse/ui/components/year_close/fiscal_year_page.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_document_models.dart';
import 'package:sitepulse_domain/domain/models/fiscal_year_models.dart';
import 'package:sitepulse_domain/domain/repositories/fiscal_year_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _Years extends Fake implements FiscalYearRepository {
  @override
  Future<List<FiscalYearOverview>> fiscalYears() async => [];

  @override
  Future<List<FiscalYearOverview>> fiscalYearTimeline() => fiscalYears();
}

class _Periods extends Fake implements PaymentsPhase3Repository {}

class _Documents extends Fake implements FiscalYearDocumentRepository {
  final List<String> requests = [];
  FiscalYearAuditReport? report;

  static final statement = FiscalYearUnitStatement.fromJson({
    'owner_name': 'Zeynep Ak',
    'period_start': '2025-01-01',
    'period_end': '2025-12-31',
    'snapshot_version': 2,
    'snapshot_status': 'FINAL',
    'advance_balance': '1335.95',
    'statement': {
      'unit_id': 'unit-8',
      'unit_label': 'A Blok 8',
      'opening_balance': '100.10',
      'accrued': '1000',
      'late_fees': '0',
      'adjustments': '0',
      'paid': '1000',
      'closing_balance': '100.10',
    },
  });

  @override
  Future<List<int>> yearEndPack(int year) async {
    requests.add('pack:$year');
    return [1, 2, 3];
  }

  @override
  Future<List<FiscalYearUnitStatement>> annualUnitStatements(int year) async {
    requests.add('list:$year');
    return [statement];
  }

  @override
  Future<List<int>> annualUnitStatementsPdf(int year) async {
    requests.add('list-pdf:$year');
    return [6, 7];
  }

  @override
  Future<FiscalYearUnitStatement> annualUnitStatement(
    int year,
    String unitId,
  ) async {
    requests.add('statement:$year:$unitId');
    return statement;
  }

  @override
  Future<List<int>> annualUnitStatementPdf(int year, String unitId) async {
    requests.add('statement-pdf:$year:$unitId');
    return [4, 5];
  }

  @override
  Future<FiscalYearAuditReport> auditReport(int year) async {
    requests.add('audit:$year');
    if (report case final report?) return report;
    return const FiscalYearAuditReport(
      status: 'PENDING',
      snapshotVersion: 2,
      noIndependentReview: false,
      findings: [],
      signatures: [],
    );
  }

  @override
  Future<FiscalYearAuditReport> signAuditReport(
    int year, {
    FiscalYearAuditVote? vote,
    String? summary,
    String? dissentNote,
    bool noIndependentReview = false,
  }) async {
    requests.add(
      'sign:$year:${vote?.name}:$summary:$dissentNote:$noIndependentReview',
    );
    return const FiscalYearAuditReport(
      status: 'SIGNED',
      snapshotVersion: 2,
      noIndependentReview: false,
      findings: [],
      signatures: [],
    );
  }

  @override
  Future<List<int>> auditReportPdf(int year) async {
    requests.add('audit-pdf:$year');
    return [6];
  }

  @override
  Future<FiscalYearSettings> fiscalYearSettings() async =>
      const FiscalYearSettings(startMonth: 1);

  @override
  Future<bool> updateAuditBoardSettings(bool unanimityRequired) async {
    requests.add('unanimity:$unanimityRequired');
    return unanimityRequired;
  }

  @override
  Future<FiscalYearSettings> updateFiscalYearSettings(int startMonth) async {
    requests.add('start-month:$startMonth');
    return FiscalYearSettings(
      startMonth: startMonth,
      effectiveOn: '2026-02-01',
    );
  }
}

class _DecisionDocuments extends _Documents {
  static final decisionStatement = FiscalYearUnitStatement.fromJson({
    'owner_name': 'Zeynep Ak',
    'period_start': '2025-01-01',
    'period_end': '2025-12-31',
    'snapshot_version': 2,
    'snapshot_status': 'FINAL',
    'decision_number': 9,
    'statement': {
      'unit_id': 'unit-8',
      'unit_label': 'A Blok 8',
      'opening_balance': '0.00',
      'accrued': '1000',
      'late_fees': '0',
      'adjustments': '0',
      'paid': '1000',
      'closing_balance': '0.00',
    },
  });

  @override
  Future<List<FiscalYearUnitStatement>> annualUnitStatements(int year) async =>
      [decisionStatement];

  @override
  Future<List<int>> annualUnitStatementsPdf(int year) async {
    requests.add('list-pdf:$year');
    return [6, 7];
  }

  @override
  Future<FiscalYearUnitStatement> annualUnitStatement(
    int year,
    String unitId,
  ) async => decisionStatement;
}

void main() {
  late _Documents repository;
  late List<(String, List<int>)> saved;
  late int auditChanges;

  setUp(() {
    repository = _Documents();
    saved = [];
    auditChanges = 0;
  });

  Future<void> open(
    WidgetTester tester,
    UserRole role, {
    bool canReview = true,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: FiscalYearDocuments(
          role: role,
          year: 2025,
          canReview: canReview,
          repository: repository,
          onAuditChanged: () => auditChanges++,
          savePdf: (name, bytes) async => saved.add((name, bytes)),
        ),
      ),
    ),
  );

  Future<void> tap(WidgetTester tester, String id) async {
    await tester.tap(find.byKey(Key(id)));
    await tester.pumpAndSettle();
  }

  // covers: SC-07-20-12
  testWidgets('the flat statement list totals the closing balances', (
    tester,
  ) async {
    await open(tester, UserRole.auditor);
    await tap(tester, 'fiscal_year_unit_statements_open');

    expect(find.text('Toplam kapanış bakiyesi'), findsOneWidget);
    expect(find.textContaining('Güncel malik: Zeynep Ak'), findsOneWidget);
    // covers: SC-07-20-26
    await tap(tester, 'fiscal_year_unit_statements_download');
    expect(repository.requests, contains('list-pdf:2025'));
    expect(saved.single.$1, 'yil-sonu-daire-ekstreleri-2025.pdf');
  });

  // covers: SC-07-20-12
  testWidgets(
    'the decision book sits by the pack and the statement links its decision',
    (tester) async {
      repository = _DecisionDocuments();
      await open(tester, UserRole.auditor);
      expect(
        find.byKey(const Key('finance_desk_assembly_link')),
        findsOneWidget,
      );
      await tap(tester, 'fiscal_year_unit_statements_open');
      await tester.tap(find.text('A Blok 8'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('fiscal_year_statement_decision_link')),
        findsOneWidget,
      );
      expect(find.text('Karar #9'), findsOneWidget);
    },
  );

  // covers: SC-07-20-09
  testWidgets(
    'manager downloads the pack and views and downloads a unit statement',
    (tester) async {
      await open(tester, UserRole.siteManager);
      await tap(tester, 'fiscal_year_pack_download');
      await tap(tester, 'fiscal_year_unit_statements_open');
      await tester.tap(find.text('A Blok 8'));
      await tester.pumpAndSettle();
      expect(find.text('Kesinleşti'), findsOneWidget);
      // SC-07-20-12: dates read as dd.MM.yyyy, not ISO.
      expect(find.textContaining('31.12.2025'), findsOneWidget);
      expect(find.text('Kapanış bakiyesi'), findsOneWidget);
      // covers: SC-07-25-29
      expect(find.textContaining('Malik: Zeynep Ak'), findsOneWidget);
      expect(find.text('Gecikme bedeli'), findsOneWidget);
      // SC-07-20-16: the advance held at year end, as residents see it.
      expect(find.text('Avans bakiyesi'), findsOneWidget);
      expect(find.text('₺1.335,95'), findsOneWidget);

      final download = find.byKey(
        const Key('fiscal_year_unit_statement_download'),
      );
      await tester.ensureVisible(download);
      await tap(tester, 'fiscal_year_unit_statement_download');

      expect(repository.requests, [
        'pack:2025',
        'list:2025',
        'statement:2025:unit-8',
        'statement-pdf:2025:unit-8',
      ]);
      expect(saved.map((file) => file.$1), [
        'yil-sonu-2025.pdf',
        'daire-unit-8-2025.pdf',
      ]);
      expect(saved.map((file) => file.$2), [
        [1, 2, 3],
        [4, 5],
      ]);
    },
  );

  // covers: SC-07-20-19
  // covers: SC-07-24-14
  testWidgets('audit report shows the figures the auditor signs', (
    tester,
  ) async {
    repository.report = FiscalYearAuditReport.fromJson({
      'status': 'PENDING',
      'snapshot_version': 1,
      'no_independent_review': false,
      'findings': <dynamic>[],
      'signatures': [
        {'user_id': '7', 'email': 'a@b.test', 'vote': 'APPROVE'},
      ],
      'signer_names': {'7': 'Ayşe Yılmaz'},
      'figures': {
        'total_income': '1200.50',
        'total_expense': '200.00',
        'net_result': '1000.50',
        'reserve_balance': '50.00',
        'receivables': '75.00',
        'debtor_count': 2,
      },
      'open_findings': ['Gelecek yılın işletme projesi hazır olmalı. [Uyarı]'],
    });

    await open(tester, UserRole.auditor);
    await tap(tester, 'fiscal_year_audit_report_open');

    expect(find.text('Rakamlar'), findsOneWidget);
    expect(find.text('Kabul edilen uyarılar'), findsOneWidget);
    for (final label in [
      'Toplam gelir (tahakkuk)',
      'Toplam gider',
      'Net fark',
      'Yedek akçe bakiyesi',
      'Daire borçları',
      'Borçlu daire sayısı',
      'Gelecek yılın işletme projesi hazır olmalı.',
      'Ayşe Yılmaz',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.textContaining('1.000,50'), findsOneWidget);
  });

  // covers: SC-07-24-07
  testWidgets('auditor signs a pending report and downloads the signed PDF', (
    tester,
  ) async {
    await open(tester, UserRole.auditor);
    await tap(tester, 'fiscal_year_audit_report_open');
    await tap(tester, 'fiscal_year_audit_review');
    // Signing asks only for confirmation; the vote defaults to approval (#2261).
    await tap(tester, 'fiscal_year_audit_confirm');

    expect(find.text('İmzalandı'), findsOneWidget);
    expect(find.byKey(const Key('fiscal_year_audit_review')), findsNothing);
    expect(auditChanges, 1);
    await tap(tester, 'fiscal_year_audit_report_download');
    expect(repository.requests, [
      'audit:2025',
      'sign:2025:approve:null:null:false',
      'audit-pdf:2025',
    ]);
    expect(saved.single.$1, 'denetim-raporu-2025.pdf');
    expect(saved.single.$2, [6]);
  });

  testWidgets('dissent requires a note and submits the note with the vote', (
    tester,
  ) async {
    await open(tester, UserRole.auditor);
    await tap(tester, 'fiscal_year_audit_report_open');
    await tap(tester, 'fiscal_year_audit_dissent');
    await tester.tap(find.byType(DropdownButtonFormField<FiscalYearAuditVote>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Karşı oy').last);
    await tester.pumpAndSettle();
    await tap(tester, 'fiscal_year_audit_submit');
    expect(find.text('Karşı oy gerekçesini girin.'), findsOneWidget);
    expect(repository.requests, ['audit:2025']);
    await tester.enterText(
      find.byType(TextFormField).last,
      '  Disputed balance  ',
    );
    await tap(tester, 'fiscal_year_audit_submit');
    await tap(tester, 'btn_confirm_ok');
    expect(repository.requests, [
      'audit:2025',
      'sign:2025:dissent:null:Disputed balance:false',
    ]);
  });

  // covers: SC-07-24-08
  testWidgets(
    'accountant can read reports and closed-year signing stays role gated',
    (tester) async {
      await open(tester, UserRole.accountant);
      await tap(tester, 'fiscal_year_audit_report_open');
      expect(
        find.byKey(const Key('fiscal_year_audit_report_download')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('fiscal_year_audit_review')), findsNothing);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await open(tester, UserRole.auditor, canReview: false);
      await tap(tester, 'fiscal_year_audit_report_open');
      expect(find.byKey(const Key('fiscal_year_audit_review')), findsNothing);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await open(tester, UserRole.homeResident);
      expect(find.byKey(const Key('fiscal_year_pack_download')), findsNothing);
    },
  );

  // covers: SC-07-24-09
  testWidgets('only the manager can open settings from the fiscal-year page', (
    tester,
  ) async {
    Future<void> openYear(UserRole role) async {
      await tester.pumpWidget(
        MaterialApp(
          home: FiscalYearPage(
            role: role,
            repository: _Years(),
            documents: repository,
            periods: _Periods(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await openYear(UserRole.siteManager);
    expect(find.byKey(const Key('fiscal_year_settings_open')), findsOneWidget);
    await tap(tester, 'fiscal_year_settings_open');
    expect(find.text('Mali yıl ayarları'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await openYear(UserRole.auditor);
    expect(find.byKey(const Key('fiscal_year_settings_open')), findsNothing);
  });

  // covers: SC-07-24-09
  testWidgets('settings save the start month and board rule independently', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: FiscalYearSettingsPage(repository: repository)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ocak'), findsOneWidget);
    await tester.tap(find.text('Mali yıl başlangıç ayı'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Şubat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Başlangıç ayını kaydet'));
    await tester.pumpAndSettle();
    expect(find.text('Yürürlük tarihi: 01.02.2026'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<bool>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oy birliği').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('İmza kuralını kaydet'));
    await tester.pumpAndSettle();
    expect(repository.requests, ['start-month:2', 'unanimity:true']);
  });
}
