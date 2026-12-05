import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/features/residents/view_models/residents_controller.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/person_directory_models.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

class _FakeResidentsRepository implements ResidentsRepository {
  List<HomeOwnerItem> directory = [];
  String? requestedSiteId;

  @override
  Future<List<HomeOwnerItem>> homeOwners(String siteId) async {
    requestedSiteId = siteId;
    return directory;
  }

  @override
  Future<List<DuplicateCandidate>> findPossibleDuplicates({
    required String fullName,
    required String email,
    required String phone,
  }) async => const [];
}

HomeOwnerItem _homeOwner({String block = 'A', int unitNo = 1}) => HomeOwnerItem(
  unitId: '$block-$unitNo',
  siteId: 'site-1',
  block: block,
  unitNo: unitNo,
  floor: 1,
  ownerFullName: 'Ada Lovelace',
  email: 'ada@example.com',
  phone: '0555 123 4567',
  landShare: '1/24',
  monthlyDues: Decimal.zero,
  isResident: true,
  mustChangePassword: false,
  createdAt: DateTime(2026),
);

void main() {
  test('loads the site directory through its repository', () async {
    final repository = _FakeResidentsRepository()..directory = [_homeOwner()];
    final controller = ResidentsController(
      repository: repository,
      isTestModeProvider: () => false,
      canReadDirectoryProvider: () => true,
      siteIdProvider: () => 'site-current',
      fallbackSiteIdProvider: () => null,
      fallbackFlatsProvider: () => const [],
      requestIsCurrent: (_) => true,
    );
    addTearDown(controller.dispose);

    await controller.fetchHomeOwners();

    expect(repository.requestedSiteId, 'site-current');
    expect(controller.homeOwners.single.ownerFullName, 'Ada Lovelace');
    expect(controller.isLoadingHomeOwners, isFalse);
    expect(controller.homeOwnersError, isNull);
  });

  test(
    'finds test-mode duplicates by normalized email, phone and name',
    () async {
      final controller = ResidentsController(
        repository: _FakeResidentsRepository()..directory = [_homeOwner()],
        isTestModeProvider: () => true,
        canReadDirectoryProvider: () => true,
        siteIdProvider: () => null,
        fallbackSiteIdProvider: () => 'site-1',
        fallbackFlatsProvider: () => const [],
        requestIsCurrent: (_) => true,
      )..homeOwners = [_homeOwner()];
      addTearDown(controller.dispose);

      final duplicates = await controller.findPossibleDuplicates(
        fullName: 'Lovelace Ada',
        email: 'ADA@example.com',
        phone: '+90 555 123 4567',
      );

      expect(duplicates.single.reasons, [
        'SAME_EMAIL',
        'SAME_PHONE',
        'SIMILAR_NAME',
      ]);
    },
  );
}
