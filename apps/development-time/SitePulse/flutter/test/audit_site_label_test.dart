import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/audit_event_tile.dart';
import 'package:sitepulse/ui/components/audit_labels.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';
import 'package:sitepulse_domain/domain/models/audit_event_filter.dart';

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
