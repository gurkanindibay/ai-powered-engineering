import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/audit_event_tile.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';
import 'package:sitepulse_domain/domain/models/audit_event_filter.dart';

void main() {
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

    expect(find.text('Lale Sitesi (#14)'), findsOneWidget);
    expect(
      const AuditEventFilter(siteId: '14').toQueryParameters(),
      {'scope_site_id': '14'},
    );
  });
}
