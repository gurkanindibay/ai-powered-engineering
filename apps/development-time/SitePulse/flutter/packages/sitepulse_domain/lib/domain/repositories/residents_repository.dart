import '../models/dues_models.dart';
import '../models/person_directory_models.dart';

/// Persistence boundary for the site resident directory.
abstract interface class ResidentsRepository {
  Future<List<HomeOwnerItem>> homeOwners(String siteId);

  Future<List<DuplicateCandidate>> findPossibleDuplicates({
    required String fullName,
    required String email,
    required String phone,
  });
}
