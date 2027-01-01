@Tags(['auth'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/audit_event_tile.dart';
import 'package:sitepulse/ui/components/audit_labels.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';

AuditEvent _event(Map<String, dynamic> over) => AuditEvent.tryParse({
  'event_id': 9,
  'occurred_at': '2026-12-19T10:00:00Z',
  'actor_kind': 'USER',
  'actor_id': '7f1c2d3e-aaaa-bbbb-cccc-1234567890ab',
  'actor_name': 'Ayşe Demir',
  'action': 'PAYMENT_REVERSED',
  'resource_type': 'payment_entries',
  'resource_id': '15',
  'outcome': 'SUCCESS',
  ...over,
})!;

void main() {
  group('action labels', () {
    test('maps catalog actions', () {
      expect(auditActionLabel('PAYMENT_REVERSED'), 'Ödeme geri alındı');
      expect(auditActionLabel('AUDIT_LOG_READ'), 'Denetim kaydı görüntülendi');
      expect(
        auditActionLabel('SITE_MANAGER_EMAIL_CHANGED'),
        'Yönetici e-postası değiştirildi',
      );
    });

    test('maps table.OPERATION secondary actions', () {
      expect(
        auditActionLabel('payment_entries.UPDATE'),
        'Ödeme kaydı güncellendi',
      );
      expect(auditActionLabel('units.DELETE'), 'Birim silindi');
    });

    // covers: SC-07-25-16
    test('maps dues period review events and resource names', () {
      expect(
        auditActionLabel('DUES_PERIOD_REVIEWED'),
        'Aidat dönemi incelendi',
      );
      expect(
        auditActionLabel('DUES_PERIOD_REVIEW_VOTED'),
        'Aidat dönemi incelemesine oy verildi',
      );
      expect(
        auditResourceLabel(
          _event({'resource_type': 'dues_period', 'resource_id': '38'}),
        ),
        'Aidat dönemi',
      );
      expect(
        auditResourceLabel(
          _event({
            'resource_type': 'http_request',
            'resource_id': '/api/v1/auth/login',
          }),
        ),
        isNull,
      );
      expect(auditActionLabel('AUTH_SESSION_CREATED'), 'Oturum açıldı');
      expect(
        auditResourceLabel(
          _event({
            'resource_type': 'dues_period',
            'resource_id': '38',
            'resource_name': '2026-09',
          }),
        ),
        'Aidat dönemi: Eylül 2026',
      );
    });

    test('maps role, status and review status codes to Turkish', () {
      expect(auditEnumLabel('AUDITOR'), 'Denetçi');
      expect(auditEnumLabel('ACTIVE'), 'Aktif');
      expect(auditEnumLabel('DELETED'), 'Silindi');
      expect(auditEnumLabel('FINDING_RAISED'), 'Bulgu kaydedildi');
      expect(auditEnumLabel('SOMETHING_NEW'), 'SOMETHING_NEW');
      expect(auditFieldLabel('review_status'), 'İnceleme durumu');
      expect(auditValueText('DELETED', field: 'status'), 'Silindi');
      expect(auditValueText('DELETED', field: 'note'), 'DELETED');
      expect(
        auditValueText('REVIEWED', field: 'target_status'),
        'İncelendi',
      );
      expect(auditValueText('2026-09', field: 'period_key'), 'Eylül 2026');
      expect(
        auditValueText('2026-12-23T18:26:18.30069+00:00', field: 'voted_at'),
        matches(RegExp(r'^\d{2}\.12\.2026 \d{2}:\d{2}$')),
      );
    });

    test('site status change to DELETED reads as a deletion', () {
      final deleted = _event({
        'action': 'sites.UPDATE',
        'resource_type': 'sites',
        'resource_id': '14',
        'changes': {
          'status': {'before': 'ACTIVE', 'after': 'DELETED'},
        },
      });
      expect(auditEventActionLabel(deleted), 'Site silindi');
      final renamed = _event({
        'action': 'sites.UPDATE',
        'resource_type': 'sites',
        'changes': {
          'name': {'before': 'A', 'after': 'B'},
        },
      });
      expect(auditEventActionLabel(renamed), 'Site güncellendi');
    });

    test('falls back to readable text for unknown codes', () {
      expect(auditActionLabel('SOMETHING_NEW_HAPPENED'), 'Bilinmeyen işlem');
      expect(auditActionLabel('units.ARCHIVE'), 'Bilinmeyen işlem');
      expect(auditActionLabel(''), 'Bilinmeyen işlem');
    });
  });

  group('time and actor labels', () {
    final now = DateTime.utc(2026, 12, 19, 10, 30);
    test('relative for recent, absolute otherwise', () {
      expect(
        auditTimeLabel(DateTime.utc(2026, 12, 19, 10, 29, 40), now: now),
        'Az önce',
      );
      expect(
        auditTimeLabel(DateTime.utc(2026, 12, 19, 10, 0), now: now),
        '30 dk önce',
      );
      expect(
        auditTimeLabel(DateTime.utc(2026, 12, 19, 7, 30), now: now),
        '3 sa önce',
      );
      expect(
        auditTimeLabel(DateTime.utc(2026, 1, 2, 12), now: now),
        contains('2026'),
      );
      expect(
        auditTimeLabel(DateTime.utc(2026, 12, 19, 11), now: now),
        'Az önce',
      );
      expect(auditTimeLabel(null, now: now), 'Zaman bilinmiyor');
    });

    test('actor is a name, never an id', () {
      expect(auditActorLabel(_event({})), 'Ayşe Demir');
      expect(
        auditActorLabel(_event({'actor_name': null})),
        'Bilinmeyen kullanıcı',
      );
      expect(
        auditActorLabel(_event({'actor_name': null, 'actor_kind': 'SERVICE'})),
        'Sistem',
      );
    });
  });

  group('outcome semantics', () {
    test('each outcome has a distinct tone and icon', () {
      expect(auditOutcomeStyle(AuditOutcome.success).$1, SpTone.success);
      expect(auditOutcomeStyle(AuditOutcome.denied).$1, SpTone.warning);
      expect(auditOutcomeStyle(AuditOutcome.failure).$1, SpTone.danger);
      expect(auditOutcomeStyle(AuditOutcome.unknown).$1, SpTone.neutral);
      final icons = AuditOutcome.values
          .map((o) => auditOutcomeStyle(o).$2)
          .toSet();
      expect(icons.length, AuditOutcome.values.length);
    });

    testWidgets('row shows readable parts and a labelled outcome', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AuditEventTile(
              event: _event({'outcome': 'DENIED'}),
              now: DateTime.utc(2026, 12, 19, 10, 30),
            ),
          ),
        ),
      );
      expect(find.text('Ödeme geri alındı'), findsOneWidget);
      expect(find.textContaining('30 dk önce'), findsOneWidget);
      expect(find.text('Ayşe Demir'), findsOneWidget);
      expect(find.text('Ödeme kaydı'), findsOneWidget);
      expect(find.text('Reddedildi'), findsOneWidget);
      expect(find.byIcon(Icons.block), findsOneWidget);
      expect(find.text('PAYMENT_REVERSED'), findsNothing);
      expect(find.textContaining('7f1c2d3e'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Sonuç: Reddedildi',
        ),
        findsOneWidget,
      );
      handle.dispose();
    });
  });
}
