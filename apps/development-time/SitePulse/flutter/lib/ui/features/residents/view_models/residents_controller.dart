import 'package:flutter/foundation.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/person_directory_models.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';
import 'package:sitepulse_data/logging/app_logger.dart';

/// Owns resident directory state and its repository-backed lookups.
class ResidentsController extends ChangeNotifier {
  ResidentsController({
    required ResidentsRepository repository,
    required this.isTestModeProvider,
    required this.canReadDirectoryProvider,
    required this.isManagerMyFlatOwnerProvider,
    required this.siteIdProvider,
    required this.activeUnitIdProvider,
    required this.fallbackSiteIdProvider,
    required this.fallbackFlatsProvider,
    required this.requestIsCurrent,
  }) : _repository = repository;

  final ResidentsRepository _repository;
  final bool Function() isTestModeProvider;
  final bool Function() canReadDirectoryProvider;
  final bool Function() isManagerMyFlatOwnerProvider;
  final String? Function() siteIdProvider;
  final String? Function() activeUnitIdProvider;
  final String? Function() fallbackSiteIdProvider;
  final List<FlatPaymentStatus> Function() fallbackFlatsProvider;
  final bool Function(int?) requestIsCurrent;

  List<HomeOwnerItem> homeOwners = [];
  List<UnitResidentMember> unitResidents = [];
  List<UnitResidentMember> managerResidents = [];
  bool isLoadingHomeOwners = false;
  Object? homeOwnersError;

  Future<void> fetchHouseholdMembers([String? unitId]) async {
    final effectiveUnitId = unitId ?? activeUnitIdProvider();
    if (effectiveUnitId == null || effectiveUnitId.isEmpty || isTestModeProvider()) {
      return;
    }
    try {
      final members = await _repository.householdMembers(effectiveUnitId);
      unitResidents = members;
      if (isManagerMyFlatOwnerProvider()) managerResidents = members;
      notifyListeners();
    } catch (error) {
      AppLogger.warn(
        'Fetch household members failed',
        tag: 'ResidentsController',
        error: error,
      );
    }
  }

  Future<List<DuplicateCandidate>> findPossibleDuplicates({
    required String fullName,
    required String email,
    required String phone,
  }) async {
    if (!isTestModeProvider()) {
      try {
        return await _repository.findPossibleDuplicates(
          fullName: fullName,
          email: email,
          phone: phone,
        );
      } catch (error) {
        AppLogger.warn(
          'Duplicate check did not reach the server',
          tag: 'ResidentsController',
          error: error,
        );
        return const [];
      }
    }

    String digits(String value) {
      final onlyDigits = value.replaceAll(RegExp(r'\D'), '');
      return onlyDigits.length >= 10
          ? onlyDigits.substring(onlyDigits.length - 10)
          : '';
    }

    String normalizedName(String value) =>
        (value.toLowerCase().split(RegExp(r'\s+'))..sort()).join(' ').trim();

    return [
      for (final item in homeOwners)
        if (_duplicateReasons(
          item,
          fullName: fullName,
          email: email,
          phone: phone,
          digits: digits,
          normalizedName: normalizedName,
        ).isNotEmpty)
          DuplicateCandidate(
            person: PersonSummary(
              personId: 0,
              fullName: item.ownerFullName,
              email: item.email,
              phone: item.phone,
              role: 'HOME_OWNER',
              ownedUnits: 1,
              occupiedUnits: item.isResident ? 1 : 0,
              login: PersonLogin.fromCode(
                item.activationStatus == null ? 'ACTIVE' : 'PENDING',
              ),
            ),
            reasons: _duplicateReasons(
              item,
              fullName: fullName,
              email: email,
              phone: phone,
              digits: digits,
              normalizedName: normalizedName,
            ),
          ),
    ];
  }

  List<String> _duplicateReasons(
    HomeOwnerItem item, {
    required String fullName,
    required String email,
    required String phone,
    required String Function(String) digits,
    required String Function(String) normalizedName,
  }) => [
    if (email.trim().isNotEmpty &&
        item.email.toLowerCase() == email.trim().toLowerCase())
      'SAME_EMAIL',
    if (digits(phone).isNotEmpty && digits(item.phone) == digits(phone))
      'SAME_PHONE',
    if (normalizedName(fullName).isNotEmpty &&
        normalizedName(item.ownerFullName) == normalizedName(fullName))
      'SIMILAR_NAME',
  ];

  void applyPersonUpdate(
    int personId, {
    required String fullName,
    required String phone,
    required String email,
  }) {
    var changed = false;
    homeOwners = [
      for (final item in homeOwners)
        () {
          final isOwner = item.ownerPersonId == personId;
          final isTenant = item.tenantPersonId == personId;
          final hasMember = item.householdResidents.any(
            (member) => member.personId == personId,
          );
          if (!isOwner && !isTenant && !hasMember) return item;
          changed = true;
          return item.copyWith(
            ownerFullName: isOwner ? fullName : null,
            email: isOwner ? email : null,
            phone: isOwner ? phone : null,
            tenantFullName: isTenant ? fullName : null,
            tenantEmail: isTenant ? email : null,
            tenantPhone: isTenant ? phone : null,
            householdResidents: hasMember
                ? [
                    for (final member in item.householdResidents)
                      member.personId == personId
                          ? member.copyWith(
                              fullName: fullName,
                              phone: phone,
                              email: email,
                            )
                          : member,
                  ]
                : null,
          );
        }(),
    ];
    if (changed) notifyListeners();
  }

  Future<void> fetchHomeOwners({String? siteId, int? requestGeneration}) async {
    final isTestMode = isTestModeProvider();
    if (!isTestMode && !canReadDirectoryProvider()) return;
    if (!requestIsCurrent(requestGeneration)) return;

    final effectiveSiteId =
        siteId ?? siteIdProvider() ?? fallbackSiteIdProvider() ?? '1';
    isLoadingHomeOwners = true;
    notifyListeners();

    if (!isTestMode) {
      try {
        final loadedHomeOwners = await _repository.homeOwners(effectiveSiteId);
        if (!requestIsCurrent(requestGeneration)) return;
        homeOwners = loadedHomeOwners;
        homeOwnersError = null;
      } catch (error) {
        if (!requestIsCurrent(requestGeneration)) return;
        AppLogger.warn(
          'Resident directory request failed',
          tag: 'ResidentsController',
          error: error,
        );
        homeOwnersError = error;
        isLoadingHomeOwners = false;
        notifyListeners();
        return;
      }
    }

    if (isTestMode && homeOwners.isEmpty) {
      homeOwners = _buildFallbackHomeOwners(effectiveSiteId);
    }
    isLoadingHomeOwners = false;
    notifyListeners();
  }

  List<HomeOwnerItem> _buildFallbackHomeOwners(String siteId) {
    final seenKeys = <String>{};
    final result = <HomeOwnerItem>[];
    for (final flat in fallbackFlatsProvider()) {
      final block = flat.block
          .toUpperCase()
          .replaceAll('BLOK', '')
          .replaceAll(RegExp(r'[^A-Z0-9]'), '')
          .trim();
      final key = '$block-${flat.unitNo}';
      if ((block.isNotEmpty && flat.unitNo > 0) && !seenKeys.add(key)) {
        continue;
      }
      result.add(
        HomeOwnerItem(
          unitId: flat.id,
          siteId: siteId,
          block: flat.block,
          unitNo: flat.unitNo,
          floor: ((flat.unitNo - 1) ~/ 4) + 1,
          ownerFullName: flat.residentName,
          email:
              '${flat.residentName.toLowerCase().replaceAll(' ', '.')}@example.com',
          phone: '0555 123 4567',
          landShare: '1/24',
          monthlyDues: flat.amountDue,
          houseType: flat.houseType,
          isResident: true,
          mustChangePassword: false,
          createdAt: DateTime.now(),
        ),
      );
    }
    return result;
  }
}
