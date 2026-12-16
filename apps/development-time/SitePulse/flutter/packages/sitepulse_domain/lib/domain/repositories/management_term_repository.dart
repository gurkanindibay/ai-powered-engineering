import '../models/management_term_models.dart';

/// The site's elected management and the recording of elections (TM-2).
abstract class ManagementTermRepository {
  Future<ManagementOverview> overview();

  Future<ElectionOptions> electionOptions();

  Future<void> recordElection({
    required int decisionId,
    required List<String> managerUserIds,
    required List<String> auditorUserIds,
    int? handoverDays,
  });

  Future<ManagementOverview> completeHandover({String? targetUserId});

  Future<void> setTermYears(int years);
  Future<void> setAssemblySchedule({int? month, String? article});
}
