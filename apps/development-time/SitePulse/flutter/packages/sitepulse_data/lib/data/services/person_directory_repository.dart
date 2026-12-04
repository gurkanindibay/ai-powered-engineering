import '../../data/repositories/api_person_repository.dart';
import 'package:sitepulse_domain/domain/models/person_ref.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';

/// Legacy compatibility adapter forwarding to [ApiPersonRepository].
class PersonDirectoryRepository implements PersonRepository {
  const PersonDirectoryRepository();

  ApiPersonRepository get _delegate => ApiPersonRepository();

  @override
  PersonRef referenceFor(PersonSearchResult result) =>
      _delegate.referenceFor(result);

  @override
  Future<PersonSearchPage> search({
    String query = '',
    String? context,
    String? unitId,
    int page = 1,
    int pageSize = 50,
  }) => _delegate.search(
    query: query,
    context: context,
    unitId: unitId,
    page: page,
    pageSize: pageSize,
  );

  @override
  Future<List<DuplicateCandidate>> findDuplicates({
    required String fullName,
    String? email,
    String? phone,
    int? excludePersonId,
  }) => _delegate.findDuplicates(
    fullName: fullName,
    email: email,
    phone: phone,
    excludePersonId: excludePersonId,
  );

  @override
  Future<PersonSummary> create({
    required String fullName,
    String? phone,
    String? email,
    bool confirmDistinct = false,
  }) => _delegate.create(
    fullName: fullName,
    phone: phone,
    email: email,
    confirmDistinct: confirmDistinct,
  );

  @override
  Future<PersonSummary> update(
    int personId, {
    required int version,
    required String fullName,
    String? phone,
    String? email,
  }) => _delegate.update(
    personId,
    version: version,
    fullName: fullName,
    phone: phone,
    email: email,
  );

  @override
  Future<PersonSummary?> getById(int personId) => _delegate.getById(personId);
}
