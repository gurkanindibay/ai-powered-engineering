import 'package:sitepulse_domain/domain/models/accrual_schedule.dart';
import 'package:sitepulse_domain/domain/repositories/accrual_settings_repository.dart';

import '../datasources/accrual_settings_remote_datasource.dart';
import '../datasources/sitepulse_api_client.dart';

/// Concrete [AccrualSettingsRepository] backed by [AccrualSettingsRemoteDatasource].
class ApiAccrualSettingsRepository implements AccrualSettingsRepository {
  final AccrualSettingsRemoteDatasource _datasource;

  ApiAccrualSettingsRepository({
    SitePulseApiClient? client,
    AccrualSettingsRemoteDatasource? datasource,
  }) : _datasource =
           datasource ?? AccrualSettingsRemoteDatasource(client: client);

  @override
  Future<bool> prorationPolicy({String? siteId}) =>
      _datasource.prorationPolicy(siteId: siteId);

  @override
  Future<bool> setProrationPolicy(bool enabled, {String? siteId}) =>
      _datasource.setProrationPolicy(enabled, siteId: siteId);

  @override
  Future<AccrualSchedule> accrualSchedule() => _datasource.accrualSchedule();

  @override
  Future<AccrualSchedule> updateAccrualSchedule(AccrualSchedule schedule) =>
      _datasource.updateAccrualSchedule(schedule);
}
