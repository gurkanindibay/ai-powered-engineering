import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/audit_labels.dart';
import 'package:sitepulse/ui/components/sp_effective_date_field.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';

void main() {
  testWidgets('the date field shows dd.MM.yyyy, not the wire format (#2002)', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SpEffectiveDateField(
            label: 'Taşınma Tarihi',
            value: DateTime(2026, 11, 19),
            onChanged: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('19.11.2026'), findsOneWidget);
    expect(find.text('2026-11-19'), findsNothing);
  });

  test('a denial names the refused page, never its path (#2002)', () {
    const denial = AuditEvent(
      eventId: 1,
      action: 'AUTHZ_DENIED',
      resourceType: 'http_request',
      resourceId: '/api/v1/dues/periods/{id}',
    );

    expect(auditResourceLabel(denial), 'Aidat');
  });
}
