import '../models/accrual_schedule.dart';

/// Repository contract for site-level dues proration policy and accrual schedule
/// settings (`STORY-07-09` / `STORY-07-10`).
abstract interface class AccrualSettingsRepository {
  Future<bool> prorationPolicy({String? siteId});

  Future<bool> setProrationPolicy(bool enabled, {String? siteId});

  Future<AccrualSchedule> accrualSchedule();

  Future<AccrualSchedule> updateAccrualSchedule(AccrualSchedule schedule);
}
