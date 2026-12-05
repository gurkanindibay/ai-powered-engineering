import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

import '../datasources/sitepulse_api_client.dart';

/// API-backed resident directory repository.
class ApiResidentsRepository implements ResidentsRepository {
  ApiResidentsRepository({
    SitePulseApiClient? client,
    required PersonDirectoryGateway personDirectory,
  }) : _client = client ?? SitePulseApiClient.shared,
       _personDirectory = personDirectory;

  final SitePulseApiClient _client;
  final PersonDirectoryGateway _personDirectory;

  @override
  Future<List<HomeOwnerItem>> homeOwners(String siteId) async {
    final response = await _client
        .get(_client.uri('/api/v1/site-admin/home-owners', {'site_id': siteId}))
        .timeout(const Duration(seconds: 4));
    final data = _client.decode(response) as List<dynamic>;
    final seenKeys = <String>{};
    return data
        .whereType<Map<String, dynamic>>()
        .map(HomeOwnerItem.fromJson)
        .where((item) {
          final block = item.block
              .toUpperCase()
              .replaceAll('BLOK', '')
              .replaceAll(RegExp(r'[^A-Z0-9]'), '')
              .trim();
          return seenKeys.add('$block-${item.unitNo}');
        })
        .toList();
  }

  @override
  Future<List<UnitResidentMember>> householdMembers(String unitId) async {
    final response = await _client
        .get(_client.uri('/api/v1/home-residents/members/$unitId'))
        .timeout(const Duration(seconds: 3));
    final data = _client.decode(response) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(UnitResidentMember.fromJson)
        .toList();
  }

  @override
  Future<List<DuplicateCandidate>> findPossibleDuplicates({
    required String fullName,
    required String email,
    required String phone,
  }) => _personDirectory.findDuplicates(
    fullName: fullName,
    email: email,
    phone: phone,
  );
}
