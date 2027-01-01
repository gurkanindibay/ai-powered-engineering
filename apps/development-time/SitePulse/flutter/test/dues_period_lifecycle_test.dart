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

  // covers: SC-07-19-08
  test('when later months are plainly closed then the month can be requested '
      'together with them', () {
    final lifecycle = DuesPeriodLifecycle([sep, oct, nov]);

    expect(lifecycle.canRequestReopenTogether(sep), isTrue);
    expect(lifecycle.laterClosedPeriods(sep), [oct]);
    expect(lifecycle.canRequestReopenTogether(oct), isFalse);
    expect(lifecycle.guidance(sep), contains('İkisini tek talepte'));
  });

  test('when a later month is locked then it cannot be requested together', () {
    final locked = _period('oct', 10, 'LOCKED');
    final lifecycle = DuesPeriodLifecycle([sep, locked]);

    expect(lifecycle.canRequestReopenTogether(sep), isFalse);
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

  // covers: SC-07-21-01
  test('UX-1 every month names one next step and its owner', () {
    final draft = _period('jan', 1, 'DRAFT');
    final reviewed = DuesPeriodItem(
      id: 'aug',
      siteId: 's1',
      periodName: '2026-8',
      dueDate: DateTime(2026, 8, 10),
      status: 'CLOSED',
      reviewStatus: 'REVIEWED',
    );
    final reopened = _period('sep', 9, 'REOPENED');
    final locked = _period('feb', 2, 'LOCKED');
    final lifecycle = DuesPeriodLifecycle([draft, reviewed, reopened, locked]);

    expect(lifecycle.nextStep(draft).action, 'Aidatı tahakkuk ettirin');
    expect(lifecycle.nextStep(draft).owner, 'Yönetici');
    expect(lifecycle.nextStep(oct).action, 'Kapanan ayı inceleyin');
    expect(lifecycle.nextStep(oct).owner, 'Denetçi');
    expect(lifecycle.nextStep(reviewed).owner, isNull);
    expect(lifecycle.nextStep(reopened).action, 'Düzeltip yeniden kapatın');
    expect(lifecycle.nextStep(nov).action, 'Ay bitince kapatın');
    expect(lifecycle.nextStep(locked).owner, isNull);
  });

  // covers: SC-07-21-01
  test('UX-1 a pending reopen request waits for its approver', () {
    final lifecycle = DuesPeriodLifecycle(
      [oct],
      pendingReopenPeriodIds: {'oct'},
    );

    expect(lifecycle.nextStep(oct).action, 'Yeniden açma isteğine karar verin');
    expect(lifecycle.nextStep(oct).owner, 'Denetçi veya ikinci yönetici');
  });

  // covers: SC-07-21-02
  test('UX-2 an unavailable action says why and what to do instead', () {
    final draft = _period('jan', 1, 'DRAFT');
    final lifecycle = DuesPeriodLifecycle([draft, sep, oct]);

    expect(lifecycle.unavailableReasons(draft), [
      'Kapatma: önce aidatı tahakkuk ettirin.',
    ]);
    expect(lifecycle.unavailableReasons(sep), [
      'Tahakkuk: kapalı döneme borç eklenmez; düzeltmeyi açık ayda yapın.',
      'Yeniden açma: önce 2026-10 yeniden açılmalı; düzeltmeyi açık ayda yapın.',
    ]);
    expect(lifecycle.unavailableReasons(nov), [
      'Yeniden açma: yalnızca kapalı dönem için istenir.',
    ]);
  });

  // covers: SC-07-21-03
  test('SM-4 only the simple labels are shown and a draft has none', () {
    expect(DuesPeriodLifecycle.stateLabel(DuesPeriodStatus.draft), isNull);
    expect(DuesPeriodLifecycle.stateLabel(DuesPeriodStatus.active), 'Ay açık');
    expect(DuesPeriodLifecycle.stateLabel(DuesPeriodStatus.closed), 'Ay kapalı');
    expect(DuesPeriodLifecycle.stateLabel(DuesPeriodStatus.locked), 'KİLİTLİ');
    expect(
      DuesPeriodLifecycle.stateLabel(DuesPeriodStatus.reopened),
      'DÜZELTİLİYOR',
    );
  });

  // covers: SC-07-21-07
  test('CL-3 with an accountant assigned the manager is not offered close', () {
    final open = DuesPeriodItem(
      id: 'a',
      siteId: 's1',
      periodName: '2026-11',
      dueDate: DateTime(2026, 11, 10),
      status: 'OPEN',
      accountantCloses: true,
    );
    final lifecycle = DuesPeriodLifecycle([open]);

    expect(lifecycle.canClose(open), isFalse);
    expect(lifecycle.nextStep(open).owner, 'Muhasebeci');
    expect(
      lifecycle.unavailableReasons(open),
      contains('Kapatma: bu sitede dönemleri atanmış muhasebeci kapatır.'),
    );
    expect(lifecycle.guidance(open), contains('muhasebeci'));
  });
}
