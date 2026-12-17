import 'package:sitepulse_domain/domain/models/management_term_models.dart';
import 'package:sitepulse_domain/domain/repositories/management_term_repository.dart';

import '../datasources/payments_phase3_remote_datasource.dart';
import '../datasources/sitepulse_api_client.dart';

/// Concrete [ManagementTermRepository] over the finance remote datasource.
class ApiManagementTermRepository implements ManagementTermRepository {
  final PaymentsPhase3RemoteDatasource _datasource;

  ApiManagementTermRepository({SitePulseApiClient? client})
    : _datasource = PaymentsPhase3RemoteDatasource(client: client);

  @override
  Future<ManagementOverview> overview() => _datasource.managementOverview();

  @override
  Future<ElectionOptions> electionOptions() => _datasource.electionOptions();

  @override
  Future<void> recordElection({
    required int decisionId,
    required List<String> managerUserIds,
    required List<String> auditorUserIds,
    int? handoverDays,
  }) => _datasource.recordElection(
    decisionId: decisionId,
    managerUserIds: managerUserIds,
    auditorUserIds: auditorUserIds,
    handoverDays: handoverDays,
  );

  @override
  Future<ManagementOverview> completeHandover({String? targetUserId}) =>
      _datasource.completeHandover(targetUserId: targetUserId);

  @override
  Future<void> setTermYears(int years) =>
      _datasource.setManagementTermYears(years);

  @override
  Future<void> setAssemblySchedule({int? month, String? article}) =>
      _datasource.setAssemblySchedule(month: month, article: article);
}
