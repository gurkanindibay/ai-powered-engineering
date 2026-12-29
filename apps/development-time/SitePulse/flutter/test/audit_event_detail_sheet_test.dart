@Tags(['auth'])
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/audit_event_tile.dart';
import 'package:sitepulse/ui/components/audit_labels.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';

AuditEvent _event(Map<String, dynamic> over) => AuditEvent.tryParse({
  'event_id': 9,
  'occurred_at': '2026-12-19T10:00:00Z',
  'actor_kind': 'USER',
  'actor_name': 'Ayşe Demir',
  'actor_role': 'MANAGER',
  'action': 'PAYMENT_REVERSED',
  'resource_type': 'payment_entries',
  'resource_id': '15',
  'outcome': 'SUCCESS',
  'request_id': 'req-abc-123',
  'changes': {
    'amount': {'before': '100.00', 'after': '90.00'},
  },
  ...over,
})!;

Future<void> _pump(WidgetTester tester, AuditEvent e) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(body: AuditEventTile(event: e)),
  ),
);

void main() {
  // covers: SC-03-02-99
  test('site address audit changes have a visible label and both values', () {
    final changes = auditFieldChanges({
      'before': {'address': 'Old address'},
      'after': {'address': 'New address'},
    });
    expect(changes.single.field, 'address');
    expect(auditFieldVisible('address'), isTrue);
    expect(auditFieldLabel('address'), 'Adres');
    expect(changes.single.before, 'Old address');
    expect(changes.single.after, 'New address');
  });

  group('auditFieldChanges', () {
    test('handles per-field, top-level, plain and non-map shapes', () {
      final perField = auditFieldChanges({
        'a': {'old': 1, 'new': 2},
      });
      expect(perField.single.before, 1);
      expect(perField.single.after, 2);
      final top = auditFieldChanges({
        'before': {'a': 1},
        'after': {'a': 2, 'b': 3},
      });
      expect(top.map((c) => c.field), ['a', 'b']);
      final plain = auditFieldChanges({'a': 'x'});
      expect(plain.single.hasBefore, isFalse);
      final nested = auditFieldChanges({
        'address': {'current': 'x', 'city': 'y'},
      });
      expect(nested.single.hasBefore, isFalse);
      expect(nested.single.after, isA<Map>());
      expect(auditFieldChanges('nope'), isEmpty);
      expect(auditFieldChanges(null), isEmpty);
      expect(auditValueText(null), auditDetailEmptyValue);
    });
  });

  // covers: SC-06-08-06
  testWidgets('tap opens the sheet with diff, actor, role and request id', (
    tester,
  ) async {
    await _pump(tester, _event({}));
    expect(find.text(auditSupportGrantBadge), findsNothing);
    await tester.tap(find.byKey(const Key('audit_event_9')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('audit_detail_sheet')), findsOneWidget);
    expect(find.text('Tutar'), findsOneWidget);
    expect(find.text('Önce: 100.00'), findsOneWidget);
    expect(find.text('Sonra: 90.00'), findsOneWidget);
    expect(find.text('Ayşe Demir'), findsOneWidget);
    expect(find.text('MANAGER'), findsOneWidget);
    expect(find.text('req-abc-123'), findsOneWidget);
  });

  testWidgets('audit changes show Turkish labels and hide internal ids', (
    tester,
  ) async {
    for (final width in [375.0, 1280.0]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _pump(
        tester,
        _event({
          'changes': {
            'auth_provider': 'LOCAL',
            'is_active': true,
            'person_id': 20,
            'site_id': 4,
            'auth_version': 1,
          },
        }),
      );
      await tester.tap(find.byKey(const Key('audit_event_9')));
      await tester.pumpAndSettle();
      expect(find.text('Giriş yöntemi'), findsOneWidget);
      expect(find.text('Yerel hesap'), findsOneWidget);
      expect(find.text('Etkin'), findsOneWidget);
      expect(find.text('Evet'), findsOneWidget);
      expect(find.text('person_id'), findsNothing);
      expect(find.text('site_id'), findsNothing);
      expect(find.text('auth_version'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('copy action writes the request id to the clipboard', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _pump(tester, _event({}));
    await tester.tap(find.byKey(const Key('audit_event_9')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('audit_detail_copy_request_id')));
    await tester.pump();
    expect(copied, 'req-abc-123');
  });

  testWidgets('support-grant events are marked in list and detail', (
    tester,
  ) async {
    await _pump(tester, _event({'support_grant_id': 'grant-1'}));
    expect(find.text(auditSupportGrantBadge), findsOneWidget);
    await tester.tap(find.byKey(const Key('audit_event_9')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('audit_detail_support_grant')), findsOneWidget);
    expect(find.text('grant-1'), findsOneWidget);
  });

  testWidgets('missing changes and request id render gracefully', (
    tester,
  ) async {
    await _pump(tester, _event({'changes': 'oops', 'request_id': null}));
    await tester.tap(find.byKey(const Key('audit_event_9')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('audit_detail_no_changes')), findsOneWidget);
    expect(find.text(auditDetailRequestIdNone), findsOneWidget);
    expect(find.byKey(const Key('audit_detail_copy_request_id')), findsNothing);
  });

  testWidgets('row is activatable from the keyboard', (tester) async {
    await _pump(tester, _event({}));
    final handle = tester.ensureSemantics();
    final node = tester.getSemantics(find.byKey(const Key('audit_event_9')));
    expect(node, containsSemantics(isButton: true, hasTapAction: true));
    expect(node.label, contains('Ödeme geri alındı'));
    handle.dispose();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('audit_detail_sheet')), findsOneWidget);
  });
}
