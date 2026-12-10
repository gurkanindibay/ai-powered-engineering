import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/dues_period_lifecycle.dart';

DuesPeriodItem _period(String id, int month, String status) => DuesPeriodItem(
  id: id,
  siteId: 's1',
  periodName: '2026-$month',
  dueDate: DateTime(2026, month, 10),
  status: status,
);

void main() {
  final sep = _period('sep', 9, 'CLOSED');
  final oct = _period('oct', 10, 'CLOSED');
  final nov = _period('nov', 11, 'OPEN');
  final dec = _period('dec', 12, 'OPEN');
  final jan = _period('jan', 1, 'DRAFT');

  // covers: SC-07-12-35
  test('when months are closed then only the newest closed month can be '
      'asked to reopen', () {
    final lifecycle = DuesPeriodLifecycle([dec, sep, oct, nov]);

    expect(lifecycle.canRequestReopen(oct), isTrue);
    expect(lifecycle.canRequestReopen(sep), isFalse);
    expect(lifecycle.laterClosedPeriod(sep), oct);
    expect(lifecycle.guidance(sep), contains('önce 2026-10 yeniden açılmalı'));
    expect(lifecycle.canRequestReopen(nov), isFalse);
  });

  test('when a reopen request is pending then another cannot be started', () {
    final lifecycle = DuesPeriodLifecycle(
      [sep, oct],
      pendingReopenPeriodIds: {'oct'},
    );

    expect(lifecycle.canRequestReopen(oct), isFalse);
    expect(lifecycle.guidance(oct), contains('onay bekliyor'));
  });

  // covers: SC-07-12-36
  test(
    'when earlier months are open then closing a later month names them',
    () {
      final lifecycle = DuesPeriodLifecycle([oct, nov, dec]);

      expect(lifecycle.earlierOpenPeriods(nov), isEmpty);
      expect(lifecycle.earlierOpenPeriods(dec), [nov]);
      expect(lifecycle.canClose(dec), isTrue);
      expect(lifecycle.guidance(dec), contains('önce 2026-11 kapatılır'));
    },
  );

  test('when a month is a draft then it cannot close and is not counted as '
      'an earlier open month', () {
    final draftDec = _period('dec', 12, 'DRAFT');
    final lifecycle = DuesPeriodLifecycle([jan, nov, draftDec]);

    expect(lifecycle.canClose(draftDec), isFalse);
    expect(lifecycle.earlierOpenPeriods(nov), isEmpty);
    expect(lifecycle.chronological.map((p) => p.id), ['jan', 'nov', 'dec']);
  });

  // covers: SC-07-12-99
  test(
    'reopened months stay open and locked or unknown months cannot change',
    () {
      final reopened = _period('reopened', 8, 'REOPENED');
      final locked = _period('locked', 9, 'LOCKED');
      final unknown = _period('unknown', 10, 'FUTURE_STATE');
      final lifecycle = DuesPeriodLifecycle([reopened, locked, unknown, nov]);

      expect(reopened.periodStatus, DuesPeriodStatus.reopened);
      expect(lifecycle.canClose(reopened), isTrue);
      expect(lifecycle.earlierOpenPeriods(nov), contains(reopened));
      expect(locked.periodStatus, DuesPeriodStatus.locked);
      expect(locked.canAccrue, isFalse);
      expect(lifecycle.canClose(locked), isFalse);
      expect(lifecycle.canRequestReopen(locked), isFalse);
      expect(unknown.periodStatus, DuesPeriodStatus.unknown);
      expect(unknown.canAccrue, isFalse);
      expect(lifecycle.canClose(unknown), isFalse);
      expect(lifecycle.canRequestReopen(unknown), isFalse);
      final earlier = DuesPeriodLifecycle([
        sep,
        _period('later', 10, 'REOPENED'),
      ]);
      expect(earlier.canRequestReopen(sep), isFalse);
    },
  );
}
