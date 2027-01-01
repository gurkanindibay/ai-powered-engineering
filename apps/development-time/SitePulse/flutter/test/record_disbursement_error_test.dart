import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_data/data/repositories/api_capital_projects_repository.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse/ui/features/capital_projects/view_models/capital_projects_controller.dart';
import 'package:sitepulse/ui/features/capital_projects/views/record_disbursement_page.dart';

void main() {
  testWidgets('amount above the available project balance is rejected inline', (
    tester,
  ) async {
    final project = CapitalProjectItem(
      id: 'project-1',
      siteId: 'site-1',
      title: 'Roof',
      category: 'ROOF_FACADE',
      totalBudget: Decimal.parse('10000'),
      allocationBasis: 'EQUAL_PER_UNIT',
      collectedAmount: Decimal.parse('476.19'),
      disbursedAmount: Decimal.parse('100'),
      remainingFundBalance: Decimal.parse('376.19'),
      status: 'ACTIVE',
      targetStartDate: DateTime(2026, 11, 1),
      installmentsCount: 3,
      totalUnitsCount: 7,
    );
    var submissions = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RecordDisbursementModal(
            activeProject: project,
            projectId: project.id,
            recordCapitalDisbursement:
                (
                  id, {
                  required milestoneName,
                  invoiceNumber,
                  required amount,
                  disbursementDate,
                  required recipientName,
                  required recipientIban,
                  paymentReference,
                  disbursementMethod,
                  notes,
                }) async {
                  submissions++;
                  return null;
                },
          ),
        ),
      ),
    );
    final amount = find.byKey(const Key('input_disbursement_amount'));
    await tester.enterText(amount, '500');
    await tester.pumpAndSettle();
    expect(
      find.text('Tutar kullanılabilir proje bakiyesini (₺376,19) aşamaz.'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const Key('input_disbursement_milestone')),
      'First milestone',
    );
    await tester.enterText(
      find.byKey(const Key('input_disbursement_recipient')),
      'Contractor',
    );
    await tester.enterText(
      find.byKey(const Key('input_disbursement_iban')),
      'TR330006100519786457841326',
    );
    final submit = find.byKey(const Key('btn_submit_disbursement'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(submissions, 0);
    await tester.enterText(amount, '376,19');
    await tester.pumpAndSettle();
    expect(
      find.text('Tutar kullanılabilir proje bakiyesini (₺376,19) aşamaz.'),
      findsNothing,
    );
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(submissions, 1);
  });

  for (final blankMessage in [false, true]) {
    testWidgets(
      blankMessage
          ? 'shows a fallback for a blank server message'
          : 'shows the backend conflict and keeps the form available',
      (tester) async {
        const message =
            'Hakediş tutarı projede tahsil edilmiş kullanılabilir bakiyeyi aşamaz.';
        final controller = CapitalProjectsController(
          isTestMode: false,
          repository: ApiCapitalProjectsRepository(
            client: SitePulseApiClient(
              baseUrlOverride: 'https://sitepulse.test',
              transport: MockClient(
                (request) async => http.Response(
                  jsonEncode({'message': blankMessage ? '' : message}),
                  409,
                  headers: {'content-type': 'application/json'},
                ),
              ),
            ),
          ),
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RecordDisbursementModal(
                activeProject: null,
                projectId: 'project-1',
                recordCapitalDisbursement: controller.recordCapitalDisbursement,
              ),
            ),
          ),
        );
        await tester.enterText(
          find.byKey(const Key('input_disbursement_milestone')),
          'First milestone',
        );
        await tester.enterText(
          find.byKey(const Key('input_disbursement_amount')),
          '1000',
        );
        await tester.enterText(
          find.byKey(const Key('input_disbursement_recipient')),
          'Contractor',
        );
        await tester.enterText(
          find.byKey(const Key('input_disbursement_iban')),
          'TR330006100519786457841326',
        );
        await tester.ensureVisible(
          find.byKey(const Key('btn_submit_disbursement')),
        );
        await tester.tap(find.byKey(const Key('btn_submit_disbursement')));
        await tester.pumpAndSettle();
        expect(
          find.text(
            blankMessage
                ? 'Hakediş ödemesi kaydedilemedi. Tekrar deneyin.'
                : message,
          ),
          findsOneWidget,
        );
        expect(find.byType(RecordDisbursementModal), findsOneWidget);
        expect(
          tester
              .widget<ElevatedButton>(
                find.byKey(const Key('btn_submit_disbursement')),
              )
              .onPressed,
          isNotNull,
        );
      },
    );
  }

  // covers: SC-07-27-90
  testWidgets('a required error clears once its field is filled', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RecordDisbursementModal(
            activeProject: null,
            projectId: 'project-1',
            recordCapitalDisbursement:
                (
                  id, {
                  required milestoneName,
                  invoiceNumber,
                  required amount,
                  disbursementDate,
                  required recipientName,
                  required recipientIban,
                  paymentReference,
                  disbursementMethod,
                  notes,
                }) async => null,
          ),
        ),
      ),
    );
    final submit = find.byKey(const Key('btn_submit_disbursement'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Aşama tanımı zorunludur'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('input_disbursement_milestone')),
      'First milestone',
    );
    await tester.pumpAndSettle();
    expect(find.text('Aşama tanımı zorunludur'), findsNothing);
    expect(find.text('Alıcı zorunludur'), findsOneWidget);
  });
}
