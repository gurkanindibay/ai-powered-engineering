import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/announcement_composer_page.dart';
import 'package:sitepulse/ui/components/dues/reopen_status_widgets.dart';
import 'package:sitepulse/ui/components/issue_report_status_page.dart';
import 'package:sitepulse/ui/components/money_breakdown_card.dart';
import 'package:sitepulse/ui/components/open_issue_reports_card.dart';
import 'package:sitepulse/ui/payments/finance/expense_workflows.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import 'package:sitepulse_domain/domain/models/finance_hub_models.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';
import 'package:sitepulse_domain/domain/repositories/finance_operations_repository.dart';
import 'package:sitepulse_domain/domain/repositories/payments_phase3_repository.dart';

class _Vendors implements PaymentsPhase3Repository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #vendors
      ? Future.value(<FinanceVendor>[])
      : throw UnimplementedError('${invocation.memberName}');
}

class _Reports implements FinanceOperationsRepository {
  @override
  Future<List<FinanceRecord>> issueReports({String? unitId}) async => [
    {'id': 1, 'status': 'OPEN'},
    {'id': 2, 'status': 'RESOLVED'},
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

Widget _app(Widget home) => MaterialApp(theme: AppTheme.light(), home: home);

void main() {
  // covers: SC-11-07-100
  testWidgets('the vendor form marks required fields and reports them all', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: ExpenseWorkflowActions(
            repository: _Vendors(),
            canManage: true,
            refreshExpenses: () {},
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('finance_vendors')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('finance_new_vendor')));
    await tester.pumpAndSettle();
    expect(find.text('Tedarikçi adı *'), findsOneWidget);
    expect(find.text('Vergi numarası *'), findsOneWidget);

    await tester.tap(find.byKey(const Key('finance_form_submit')));
    await tester.pumpAndSettle();

    expect(find.text('Bu alanı doldurun.'), findsOneWidget);
    expect(find.textContaining('Vergi numarası'), findsAtLeastNWidgets(2));
  });

  // covers: SC-07-19-16
  testWidgets('a rejected reopen request stays visible with its reason', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: ReopenRequestStatus(
            periodId: 'p1',
            pending: const [],
            decided: const [
              PeriodReopenRequest(
                id: '6',
                periodId: 'p1',
                reason: 'Eksik fatura',
                requestedBy: 'a@example.com',
                status: 'REJECTED',
                decisionNote: 'Fatura zaten kayıtlı',
              ),
            ],
            onRequest: () {},
            onWithdraw: (_) {},
          ),
        ),
      ),
    );

    expect(
      find.textContaining('reddedildi · Gerekçe: Fatura zaten kayıtlı'),
      findsOneWidget,
    );
    expect(find.text('Yeniden açma iste'), findsOneWidget);
  });

  // covers: SC-02-05-05
  testWidgets('leaving an edited announcement asks before discarding', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => AnnouncementComposerPage(
                  initialTitle: 'Su',
                  initialBody: 'Salı',
                  onSubmit: (_, _) async => true,
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, 'Elektrik');
    await tester.pump();

    await tester.tap(find.byTooltip('Geri Dön'));
    await tester.pumpAndSettle();
    expect(find.text('Değişiklikler silinsin mi?'), findsOneWidget);

    await tester.tap(find.byKey(const Key('announcement_discard_confirm')));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(find.text('Duyuruyu Düzenle'), findsNothing);
  });

  // covers: SC-01-04-11
  testWidgets('the fault report status screen shows the whole description', (
    tester,
  ) async {
    final text = 'Asansör arızalı. ' * 40;
    await tester.pumpWidget(
      _app(
        IssueReportStatusPage(
          report: {'id': 4, 'status': 'OPEN', 'description': text},
        ),
      ),
    );

    final shown = tester.widget<Text>(
      find.byKey(const Key('issue_report_description')),
    );
    expect(shown.data, text);
    expect(shown.maxLines, isNull);
  });

  // covers: SC-01-04-12
  testWidgets('the manager home counts the open fault reports', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: OpenIssueReportsCard(
            siteName: 'Begonya',
            repository: _Reports(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1 açık talep / arıza bildirimi'), findsOneWidget);
  });

  // covers: SC-07-14-91
  testWidgets('a money row keeps each figure on its own line at phone width', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: MoneyBreakdownCard(
            title: 'A Blok D:1',
            amountLabel: 'Açık',
            amount: '₺1.500,00',
            highlight: Decimal.one > Decimal.zero,
            values: const [('Tahakkuk', '₺1.500,00'), ('Ödenen', '₺0,00')],
          ),
        ),
      ),
    );

    expect(find.text('Açık ₺1.500,00'), findsOneWidget);
    expect(find.text('Ödenen'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // covers: SC-07-27-06
  testWidgets('chips keep a 48 px touch target', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Center(
            child: FilterChip(label: const Text('Ay'), onSelected: (_) {}),
          ),
        ),
      ),
    );

    expect(
      tester.getSize(find.byType(FilterChip)).height,
      greaterThanOrEqualTo(48),
    );
  });
}
