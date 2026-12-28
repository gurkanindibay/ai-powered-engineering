import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/audit_event_tile.dart';
import 'package:sitepulse/ui/components/audit_labels.dart';
import 'package:sitepulse/ui/components/security_center_page.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/repositories/auth_security_repository.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';
import 'package:sitepulse_domain/domain/models/audit_event_filter.dart';

class _SameNameSites extends Fake implements AuthSecurityRepository {
  @override
  Future<List<AuditEvent>> fetchAuditEvents({
    int? beforeEventId,
    int limit = 100,
    bool includeAccessEvents = false,
    AuditEventFilter filter = const AuditEventFilter(),
  }) async => [
    for (final site in const [14, 15])
      AuditEvent.tryParse({
        'event_id': site,
        'scope_site_id': site,
        'site_name': 'Lale Sitesi',
      })!,
  ];
}

void main() {
  // covers: SC-07-25-20
  test('when a site was deleted then its label says so', () {
    final event = AuditEvent.tryParse({
      'event_id': 2,
      'scope_site_id': 5,
      'site_name': 'Çınar Sitesi',
      'site_deleted': true,
    })!;
    expect(auditSiteLabel(event), 'Çınar Sitesi (silinmiş)');
  });

  // covers: SC-07-25-21
  test('a raised or resolved finding never reads as a review', () {
    String label(String action, String field, String status) =>
        auditEventActionLabel(
          AuditEvent.tryParse({
            'event_id': 3,
            'action': action,
            'changes': {field: status},
          })!,
        );
    expect(
      label('DUES_PERIOD_REVIEWED', 'review_status', 'FINDING_RAISED'),
      'Bulgu bildirildi',
    );
    expect(
      label('DUES_PERIOD_REVIEWED', 'review_status', 'FINDING_RESOLVED'),
      'Bulgu çözüldü',
    );
    expect(
      label('DUES_PERIOD_REVIEWED', 'review_status', 'REVIEWED'),
      'Dönem incelendi',
    );
    expect(
      label('DUES_PERIOD_REVIEW_VOTED', 'target_status', 'FINDING_RAISED'),
      'Bulgu bildirimine oy verildi',
    );
  });

  // covers: SC-07-25-22
  test('a record shows its date and time beside the relative time', () {
    final now = DateTime(2026, 12, 25, 12);
    expect(
      auditTimestampLabel(DateTime(2026, 12, 25, 11, 58), now: now),
      '25.12.2026 11:58 · 2 dk önce',
    );
    expect(
      auditTimestampLabel(DateTime(2026, 1, 2, 9, 5), now: now),
      '02.01.2026 09:05',
    );
  });

  // covers: SC-07-25-26
  testWidgets('when two sites share a name then both choices are told apart', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SecurityCenterPage(
          session: const UserSession(
            id: '1',
            fullName: 'Manager',
            email: 'manager@example.com',
            phone: '',
            role: UserRole.siteManager,
            siteName: 'Site',
            unitName: 'Unit',
            authProvider: AuthProvider.local,
            permissions: [PermissionScope(code: 'AUDIT_LOG_READ')],
          ),
          repository: _SameNameSites(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The filters share one wrap instead of a row each.
    expect(
      tester.getTopLeft(find.byKey(const Key('security_filter_site'))).dy,
      tester.getTopLeft(find.byKey(const Key('security_filter_outcome'))).dy,
    );
    await tester.ensureVisible(find.byKey(const Key('security_filter_site')));
    await tester.tap(find.byKey(const Key('security_filter_site')));
    await tester.pumpAndSettle();

    expect(find.text('Lale Sitesi (#14)'), findsOneWidget);
    expect(find.text('Lale Sitesi (#15)'), findsOneWidget);
  });

  testWidgets('when an event belongs to a site then the row names it', (
    tester,
  ) async {
    final event = AuditEvent.tryParse({
      'event_id': 1,
      'action': 'ROLE_GRANTED',
      'site_id': null,
      'scope_site_id': 14,
      'site_name': 'Lale Sitesi',
    })!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AuditEventTile(event: event)),
      ),
    );

    expect(find.text('Lale Sitesi'), findsOneWidget);
    expect(const AuditEventFilter(siteId: '14').toQueryParameters(), {
      'scope_site_id': '14',
    });
  });
}
