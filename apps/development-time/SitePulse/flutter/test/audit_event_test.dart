@Tags(['auth'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sitepulse_data/data/datasources/auth_security_remote_datasource.dart';
import 'package:sitepulse_data/data/datasources/sitepulse_api_client.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';

void main() {
  group('AuditEvent.tryParse', () {
    test('parses a full row', () {
      final e = AuditEvent.tryParse({
        'event_id': 42,
        'occurred_at': '2026-01-02T03:04:05Z',
        'actor_kind': 'user',
        'actor_id': 'u1',
        'actor_name': 'Ada',
        'actor_role': 'ADMIN',
        'action': 'LOGIN',
        'resource_type': 'session',
        'resource_id': 's1',
        'outcome': 'SUCCESS',
        'support_grant_id': 'g1',
        'request_id': 'r1',
        'changes': {'a': 1},
        'extra': 'kept',
      })!;
      expect(e.eventId, 42);
      expect(e.occurredAt, DateTime.utc(2026, 1, 2, 3, 4, 5));
      expect(e.actorName, 'Ada');
      expect(e.role, 'ADMIN');
      expect(e.outcome, AuditOutcome.success);
      expect(e.supportGrantId, 'g1');
      expect(e.requestId, 'r1');
      expect(e.changes, {'a': 1});
      expect(e.occurredAtText, '2026-01-02T03:04:05Z');
      expect(e.toJson()['extra'], 'kept');
    });

    test('maps unknown outcome and keeps raw value', () {
      final e = AuditEvent.tryParse({'event_id': 1, 'outcome': 'WEIRD'})!;
      expect(e.outcome, AuditOutcome.unknown);
      expect(e.rawOutcome, 'WEIRD');
    });

    test('tolerates missing optional fields and bad types', () {
      final e = AuditEvent.tryParse({
        'event_id': '7',
        'occurred_at': 5,
        'changes': 'nope',
        'actor_id': null,
      })!;
      expect(e.eventId, 7);
      expect(e.occurredAt, isNull);
      expect(e.actorId, isNull);
      expect(e.actorName, isNull);
      expect(e.supportGrantId, isNull);
      expect(e.changes, isEmpty);
      expect(e.outcome, AuditOutcome.unknown);
    });

    test('returns null without a usable event id', () {
      expect(AuditEvent.tryParse({'action': 'X'}), isNull);
      expect(AuditEvent.tryParse('junk'), isNull);
    });
  });

  test('datasource skips malformed rows and survives odd bodies', () async {
    AuthSecurityRemoteDatasource ds(String body) =>
        AuthSecurityRemoteDatasource(
          client: SitePulseApiClient(
            baseUrlOverride: 'https://sitepulse.test',
            transport: MockClient((_) async => http.Response(body, 200)),
          ),
        );
    final ok = await ds(
      jsonEncode({
        'events': [
          {'event_id': 2, 'outcome': 'DENIED'},
          'bad',
          {'no_id': true},
        ],
      }),
    ).fetchAuditEvents();
    expect(ok.map((e) => e.eventId), [2]);
    expect(ok.single.outcome, AuditOutcome.denied);
    expect(await ds('{}').fetchAuditEvents(), isEmpty);
    expect(await ds('[]').fetchAuditEvents(), isEmpty);
  });
}
