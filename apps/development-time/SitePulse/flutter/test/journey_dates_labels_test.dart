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
  test(
    'audit details localize values and omit internal identifiers (#2002)',
    () {
      expect(auditFieldLabel('auth_provider'), 'Giriş yöntemi');
      expect(auditValueText('LOCAL', field: 'auth_provider'), 'Yerel hesap');
      expect(auditValueText('PENDING', field: 'status'), 'Onay bekliyor');
      expect(auditValueText('APPROVED', field: 'target_status'), 'Onaylandı');
      expect(auditValueText('CLOSED', field: 'status'), 'Kapalı');
      expect(auditValueText('REOPENED', field: 'status'), 'Yeniden açıldı');
      expect(auditValueText(true, field: 'is_active'), 'Evet');
      expect(
        auditValueText('(redacted)', field: 'must_change_password'),
        'Gizlendi',
      );
      expect(auditFieldVisible('person_id'), isFalse);
      expect(auditFieldVisible('site_id'), isFalse);
      expect(auditFieldVisible('auth_version'), isFalse);
      expect(auditFieldVisible('unexpected_field'), isFalse);
      expect(auditFieldVisible('comment'), isTrue);
      expect(auditFieldLabel('comment'), 'Yorum');
      expect(auditFieldLabel('description'), 'Açıklama');
      expect(auditFieldLabel('unexpected_field'), 'Diğer alan');
      expect(
        auditValueText('raw value', field: 'unexpected_field'),
        'Gizlendi',
      );
      expect(auditValueText('2026-11-19', field: 'payment_date'), '19.11.2026');
      expect(
        accessActorLabel('user:2 <manager@example.com>'),
        auditActorUnknown,
      );
      expect(accessActorLabel('Journey Manager'), 'Journey Manager');
    },
  );
}
