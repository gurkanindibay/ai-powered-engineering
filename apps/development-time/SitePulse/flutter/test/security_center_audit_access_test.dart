@Tags(['auth'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/audit_event_tile.dart';
import 'package:sitepulse/ui/components/audit_export_saver.dart';
import 'package:sitepulse/ui/components/security_center_page.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';
import 'package:sitepulse_domain/domain/models/audit_event_filter.dart';
import 'package:sitepulse_domain/domain/models/audit_export_file.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';

/// Security and audit screen coverage for issue #1297: error versus empty,
/// pagination, export visibility, export failure handling and the detail sheet.
/// Widgets are found by key, never by display text, so translation cannot break them.
void main() {
  // covers: SC-06-08-03
  testWidgets(
    'a refused list load shows the error state, never the empty one',
    (tester) async {
      final repo = _Repo()
        ..pages.add(
          () => throw const ApiException(message: 'forbidden', statusCode: 403),
        );
      await _pump(tester, repo, _session());

      expect(find.byKey(const Key('security_list_error')), findsOneWidget);
      expect(find.byKey(const Key('audit_event_1')), findsNothing);
      expect(find.byKey(const Key('security_more')), findsNothing);
      expect(repo.fetches, hasLength(1));
    },
  );

  // covers: SC-06-08-03
  testWidgets('an empty result is a plain empty list without error or paging', (
    tester,
  ) async {
    final repo = _Repo()..pages.add(() => const <AuditEvent>[]);
    await _pump(tester, repo, _session());

    expect(find.byKey(const Key('security_list_error')), findsNothing);
    expect(find.byKey(const Key('security_list_loading')), findsNothing);
    expect(find.byKey(const Key('security_more')), findsNothing);
    expect(find.byType(AuditEventTile), findsNothing);
    expect(repo.fetches, hasLength(1));
  });

  // covers: SC-06-08-04
  testWidgets('older pages are appended with the last event id as cursor', (
    tester,
  ) async {
    final repo = _Repo()
      ..pages.add(() => [for (var i = 200; i > 100; i--) _event(i)])
      ..pages.add(() => [_event(100), _event(99)]);
    await _pump(tester, repo, _session());
    expect(repo.fetches.single.before, isNull);
    expect(find.byKey(const Key('security_more')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('security_more')));
    await tester.tap(find.byKey(const Key('security_more')));
    await tester.pumpAndSettle();

    expect(repo.fetches.last.before, 101, reason: 'cursor is the last id');
    expect(find.byKey(const Key('audit_event_200')), findsOneWidget);
    expect(find.byKey(const Key('audit_event_99')), findsOneWidget);
    expect(
      find.byKey(const Key('security_more')),
      findsNothing,
      reason: 'a short page ends the list',
    );
  });

  // covers: SC-06-08-05
  testWidgets('export is offered only to holders of the export permission', (
    tester,
  ) async {
    final withoutExport = _Repo()..pages.add(() => [_event(1)]);
    await _pump(tester, withoutExport, _session());
    expect(find.byKey(const Key('security_export')), findsNothing);
    expect(find.byKey(const Key('audit_event_1')), findsOneWidget);

    final withExport = _Repo()..pages.add(() => [_event(1)]);
    await _pump(tester, withExport, _session(export: true));
    expect(find.byKey(const Key('security_export')), findsOneWidget);
  });

  // covers: SC-06-08-05
  testWidgets('a refused export reports its own error and saves nothing', (
    tester,
  ) async {
    final repo = _Repo()
      ..pages.add(() => [_event(1)])
      ..exports.add(
        () => throw const ApiException(message: 'nope', statusCode: 403),
      );
    final saved = <AuditExportFile>[];
    await _pump(
      tester,
      repo,
      _session(export: true),
      exportSaver: (f) async => saved.add(f),
    );
    await tester.tap(find.byKey(const Key('security_export')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('security_export_error')), findsOneWidget);
    expect(find.byKey(const Key('security_export_done')), findsNothing);
    expect(find.byKey(const Key('btn_step_up_verify')), findsNothing);
    expect(saved, isEmpty);
    expect(find.byKey(const Key('audit_event_1')), findsOneWidget);
  });

  // covers: SC-06-08-05
  testWidgets(
    'a failed password check keeps the prompt open and cancelling saves no file',
    (tester) async {
      final repo = _Repo()
        ..pages.add(() => [_event(1)])
        ..exports.add(() => null)
        ..verifies = false;
      final saved = <AuditExportFile>[];
      await _pump(
        tester,
        repo,
        _session(export: true),
        exportSaver: (f) async => saved.add(f),
      );
      await tester.tap(find.byKey(const Key('security_export')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'wrong');
      await tester.tap(find.byKey(const Key('btn_step_up_verify')));
      await tester.pumpAndSettle();

      // The prompt stays open after a wrong password; nothing is exported yet.
      expect(find.byKey(const Key('btn_step_up_verify')), findsOneWidget);
      expect(saved, isEmpty);

      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(saved, isEmpty);
      expect(repo.exportCalls, 1, reason: 'no retry without verification');
      expect(find.byKey(const Key('security_export_done')), findsNothing);
      expect(find.byKey(const Key('security_export_error')), findsOneWidget);
    },
  );

  // covers: SC-06-08-06
  testWidgets('tapping a row on the screen opens its detail sheet', (
    tester,
  ) async {
    final repo = _Repo()..pages.add(() => [_event(7)]);
    await _pump(tester, repo, _session());
    expect(find.byKey(const Key('audit_detail_sheet')), findsNothing);

    await tester.ensureVisible(find.byKey(const Key('audit_event_7')));
    await tester.tap(find.byKey(const Key('audit_event_7')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('audit_detail_sheet')), findsOneWidget);
  });
}

Future<void> _pump(
  WidgetTester tester,
  _Repo repo,
  UserSession session, {
  AuditExportSaver? exportSaver,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: SecurityCenterPage(
        session: session,
        repository: repo,
        exportSaver: exportSaver,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

UserSession _session({bool export = false}) => UserSession(
  id: '1',
  fullName: 'Manager',
  email: 'manager@example.com',
  phone: '',
  role: UserRole.siteManager,
  siteName: 'Site',
  unitName: 'Unit',
  authProvider: AuthProvider.local,
  permissions: [
    const PermissionScope(
      code: 'AUDIT_LOG_READ',
      title: 'Audit',
      isGranted: true,
      isolationNote: '',
    ),
    if (export)
      const PermissionScope(
        code: 'AUDIT_LOG_EXPORT',
        title: 'Export',
        isGranted: true,
        isolationNote: '',
      ),
  ],
);

AuditEvent _event(int id) => AuditEvent.tryParse({
  'event_id': id,
  'action': 'PAYMENT_CREATED',
  'occurred_at': 't',
  'actor_kind': 'USER',
  'resource_type': 'x',
  'outcome': 'SUCCESS',
})!;

class _Fetch {
  const _Fetch(this.before, this.filter);
  final int? before;
  final AuditEventFilter filter;
}

/// Scripted repository: each queued callback may return rows or throw.
class _Repo extends Fake implements AuthSecurityRepository {
  final pages = <List<AuditEvent> Function()>[];
  final exports = <AuditExportFile? Function()>[];
  final fetches = <_Fetch>[];
  int exportCalls = 0;
  bool verifies = true;

  @override
  Future<List<AuditEvent>> fetchAuditEvents({
    int? beforeEventId,
    int limit = 100,
    bool includeAccessEvents = false,
    AuditEventFilter filter = const AuditEventFilter(),
  }) async {
    fetches.add(_Fetch(beforeEventId, filter));
    return pages.removeAt(0)();
  }

  @override
  Future<AuditExportFile?> exportAuditEvents({
    AuditEventFilter filter = const AuditEventFilter(),
  }) async {
    exportCalls++;
    return exports.removeAt(0)();
  }

  @override
  Future<bool> verifyStepUpPassword(String password) async => verifies;
}
