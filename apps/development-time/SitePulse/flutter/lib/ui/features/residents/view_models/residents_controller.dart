import 'package:flutter/foundation.dart';
import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/household_relationship.dart';
import 'package:sitepulse_domain/domain/models/person_directory_models.dart';
import 'package:sitepulse_domain/domain/models/person_ref.dart';
import 'package:sitepulse_domain/domain/models/unit_state.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import '../../../components/tr_formats.dart';

part 'residents_controller_occupancy.dart';
part 'residents_controller_registration.dart';
part 'residents_controller_household.dart';

class ApprovedRegistrationRequest {
  const ApprovedRegistrationRequest({
    required this.request,
    required this.temporaryPassword,
  });

  final RegistrationRequestItem request;
  final String temporaryPassword;
}

/// Owns resident directory state and its repository-backed lookups.
class ResidentsController extends ChangeNotifier {
  ResidentsController({
    required ResidentsRepository repository,
    required this.isTestModeProvider,
    required this.canReadDirectoryProvider,
    required this.isManagerMyFlatOwnerProvider,
    required this.isSiteManagerProvider,
    required this.siteIdProvider,
    required this.activeUnitIdProvider,
    required this.fallbackUnitNumberProvider,
    required this.fallbackSiteIdProvider,
    required this.fallbackFlatsProvider,
    required this.requestIsCurrent,
  }) : _repository = repository;

  final ResidentsRepository _repository;

  // Short-circuits empty IDs for live UI calls while still letting test-mode
  // callers hit their fake repository; ApiResidentsRepository guards HTTP URLs.
  Future<UnitTenant?> unitTenant(String unitId) async =>
      unitId.trim().isEmpty && !isTestModeProvider()
      ? null
      : _repository.unitTenant(unitId);
  final bool Function() isTestModeProvider;
  final bool Function() canReadDirectoryProvider;
  final bool Function() isManagerMyFlatOwnerProvider;
  final bool Function() isSiteManagerProvider;
  final String? Function() siteIdProvider;
  final String? Function() activeUnitIdProvider;
  final String? Function() fallbackUnitNumberProvider;
  final String? Function() fallbackSiteIdProvider;
  final List<FlatPaymentStatus> Function() fallbackFlatsProvider;
  final bool Function(int?) requestIsCurrent;

  List<HomeOwnerItem> homeOwners = [];
  List<UnitResidentMember> unitResidents = [];
  List<UnitResidentMember> managerResidents = [];
  bool isLoadingHomeOwners = false;
  Object? homeOwnersError;
  List<RegistrationRequestItem> pendingRegistrations = [];
  UnitInviteInfo? unitInviteInfo;
  String? inviteErrorMessage;
  String? lastDeleteHomeOwnerError;
  final Map<String, List<OccupancyHistoryItem>> localOccupancyHistory = {};

  String resolveSiteId([String? siteId]) => _resolveSiteId(siteId);

  void publishChanges() => notifyListeners();

  Future<bool> generateUnitInviteLink({
    required String unitId,
    required String unitLabel,
  }) async {
    inviteErrorMessage = null;
    if (isTestModeProvider()) {
      const token = 'SP-HANE-test-token';
      unitInviteInfo = UnitInviteInfo(
        inviteUrl:
            'https://sitepulse.app/join/begonya-sitesi/units/$unitId?token=$token',
        token: token,
        unitLabel: unitLabel,
        expiresAtStr: '7 gün geçerli',
        securityNotice:
            'Bu link sadece $unitLabel bağımsız bölümüne erişim yetkisi verir. Diğer daire veya yönetim yetkileri kapalıdır.',
      );
      notifyListeners();
      return true;
    }
    if (unitId.isEmpty) {
      inviteErrorMessage =
          'Davet bağlantısı oluşturulamadı. Lütfen tekrar deneyin.';
      notifyListeners();
      return false;
    }
    try {
      final invite = await _repository.unitInviteLink(unitId);
      unitInviteInfo = UnitInviteInfo(
        inviteUrl: invite.url,
        token: invite.token,
        unitLabel: invite.scopeName,
        siteName: invite.siteName,
        expiresAtStr: _expiryLabel(invite.expiresAt) ?? '',
        securityNotice: invite.securityNotice,
      );
      notifyListeners();
      return true;
    } catch (error) {
      AppLogger.warn(
        'Could not generate unit invitation',
        tag: 'ResidentsController',
        error: error,
      );
      inviteErrorMessage =
          'Davet bağlantısı oluşturulamadı. Lütfen tekrar deneyin.';
      notifyListeners();
      return false;
    }
  }

  static String? _expiryLabel(DateTime? expiresAt) => expiresAt == null
      ? null
      : 'Geçerlilik: ${trDay(expiresAt.toLocal().toIso8601String())}';

  /// Creates a site registration invitation for the caller to display directly.
  Future<UnitInviteInfo?> createSiteInviteInfo({String? siteId}) async {
    inviteErrorMessage = null;
    if (isTestModeProvider()) {
      const token = 'SP-INV-E2ETEST';
      return const UnitInviteInfo(
        inviteUrl: 'https://sitepulse.app/join/begonya-sitesi?token=$token',
        token: token,
        unitLabel: 'Begonya Sitesi',
        siteName: 'Begonya Sitesi',
        expiresAtStr: '7 gün geçerli',
        securityNotice: 'Bu bağlantı siteye kayıt başvurusu oluşturur ve 7 gün içinde geçerliliğini yitirir.',
        title: 'Site Sakinlerini Davet Et',
      );
    }
    final effectiveSiteId = siteId ?? siteIdProvider();
    if (effectiveSiteId == null || effectiveSiteId.isEmpty) {
      inviteErrorMessage = 'Davet bağlantısı oluşturmak için yönetilen bir site seçin.';
      return null;
    }
    try {
      final invite = await _repository.siteInviteLink(effectiveSiteId);
      return UnitInviteInfo(
        inviteUrl: invite.url,
        token: invite.token,
        unitLabel: invite.scopeName,
        siteName: invite.siteName,
        expiresAtStr: _expiryLabel(invite.expiresAt) ?? '7 gün geçerli',
        securityNotice: invite.securityNotice,
        title: 'Site Sakinlerini Davet Et',
      );
    } catch (error) {
      AppLogger.warn('Could not generate site invitation',
          tag: 'ResidentsController', error: error);
      inviteErrorMessage = error is ApiException
          ? AppStrings.localizedErrorMessage(error.code, fallback: error.message)
          : 'Davet bağlantısı alınamadı. Bağlantınızı kontrol edip tekrar deneyin.';
      return null;
    }
  }

  Future<bool> generateSiteInviteLink({String? siteId}) async {
    final invite = await createSiteInviteInfo(siteId: siteId);
    unitInviteInfo = invite;
    // A listener may consume and clear [unitInviteInfo] during this call.
    notifyListeners();
    return invite != null;
  }

  void clearInviteInfo() {
    unitInviteInfo = null;
    notifyListeners();
  }

  Future<bool> setPrimaryResponsibleResident({
    required String unitId,
    required String residentName,
    required String role,
    String? phone,
    String? email,
    String? siteId,
    String? memberId,
    int? personId,
  }) async {
    final index = homeOwners.indexWhere((owner) => owner.unitId == unitId);
    if (index < 0) return false;
    var contact = PrimaryResponsibleContact(
      name: residentName,
      role: role,
      phone: phone,
      email: email,
      memberId: memberId,
    );
    if (!isTestModeProvider()) {
      try {
        final saved = await _repository.setPrimaryResponsibleResident(
          unitId: unitId,
          siteId: _resolveSiteId(siteId ?? homeOwners[index].siteId),
          residentName: residentName,
          role: role,
          memberId: memberId,
          personId: personId,
        );
        if (saved == null) return false;
        contact = saved;
      } catch (error) {
        AppLogger.warn(
          'Responsible contact save failed',
          tag: 'ResidentsController',
          error: error,
        );
        return false;
      }
    }
    final currentIndex = homeOwners.indexWhere(
      (owner) => owner.unitId == unitId,
    );
    if (currentIndex < 0) return false;
    homeOwners[currentIndex] = homeOwners[currentIndex]
        .copyWith(clearPrimaryResponsible: true)
        .copyWith(
          primaryResponsibleName: contact.name,
          primaryResponsibleRole: contact.role,
          primaryResponsiblePhone: contact.phone,
          primaryResponsibleEmail: contact.email,
          primaryResponsibleMemberId: contact.memberId,
        );
    notifyListeners();
    return true;
  }

  Future<bool> deleteHomeOwner({required String unitId, String? siteId}) async {
    lastDeleteHomeOwnerError = null;
    if (!isTestModeProvider()) {
      try {
        final result = await _repository.deleteHomeOwner(
          unitId: unitId,
          siteId: _resolveSiteId(siteId),
        );
        if (!result.deleted) {
          lastDeleteHomeOwnerError = result.error;
          return false;
        }
        await fetchHomeOwners(siteId: _knownSiteId(siteId));
        return true;
      } catch (error) {
        AppLogger.warn(
          'Home owner deletion failed',
          tag: 'ResidentsController',
          error: error,
        );
        return false;
      }
    }
    homeOwners = homeOwners.where((owner) => owner.unitId != unitId).toList();
    notifyListeners();
    return true;
  }

  Future<Map<String, dynamic>> transferUnitOwnership({
    required String unitId,
    required String newOwnerName,
    String? newOwnerPhone,
    String? newOwnerEmail,
    String? notes,
    String? siteId,
    bool newOwnerMovesIn = false,
    PersonRef? newOwner,
    String? sellerPaysOverrideReason,
    DateTime? transferDate,
  }) async {
    if (isTestModeProvider()) {
      return {
        'success': true,
        'message':
            'Mülk tapu devri başarıyla tamamlandı. Yeni malik ($newOwnerName) kaydedildi.',
        'new_owner_name': newOwnerName,
        'old_owner_exit_balance': '0.00',
      };
    }
    final effectiveSiteId = siteId ?? siteIdProvider() ?? '';
    try {
      final result = await _repository.transferUnitOwnership(
        unitId: unitId,
        siteId: effectiveSiteId,
        newOwnerName: newOwnerName,
        newOwnerPhone: newOwnerPhone,
        newOwnerEmail: newOwnerEmail,
        notes: notes,
        newOwnerMovesIn: newOwnerMovesIn,
        newOwnerPersonId: newOwner?.personId,
        sellerPaysOverrideReason: sellerPaysOverrideReason,
        transferDate: transferDate,
      );
      if (result['success'] == true) {
        await fetchHomeOwners(siteId: effectiveSiteId);
      }
      return result;
    } catch (error) {
      AppLogger.warn(
        'Unit ownership transfer failed',
        tag: 'ResidentsController',
        error: error,
      );
      return {'success': false, 'message': AppStrings.userErrorMessage(error)};
    }
  }

  Future<void> fetchHouseholdMembers([String? unitId]) async {
    final effectiveUnitId = unitId ?? activeUnitIdProvider();
    if (effectiveUnitId == null ||
        effectiveUnitId.isEmpty ||
        isTestModeProvider()) {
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

  int _queueLoadsInFlight = 0;
  int _queueLoadSequence = 0;

  Future<void> fetchPendingRegistrations({
    String? siteId,
    int? requestGeneration,
  }) async {
    _queueLoadSequence++;
    _queueLoadsInFlight++;
    try {
      await _loadPendingRegistrations(
        siteId,
        () => requestIsCurrent(requestGeneration),
      );
    } finally {
      _queueLoadsInFlight--;
    }
  }

  /// Refreshes the queue of the site on screen when its home is shown again.
  /// Overview loads win: they may already be fetching another site's queue.
  Future<void> reloadPendingRegistrations(String? siteId) async {
    // Without a site yet, the overview request loads the queue.
    if (siteId == null || siteId.isEmpty || _queueLoadsInFlight > 0) return;
    final sequence = _queueLoadSequence;
    final shown = pendingRegistrations;
    await _loadPendingRegistrations(
      siteId,
      // Approving or rejecting replaces the list: an older answer would bring
      // the request back. The site changes on a switch and on sign-out.
      () =>
          sequence == _queueLoadSequence &&
          identical(pendingRegistrations, shown) &&
          isSiteManagerProvider() &&
          siteIdProvider() == siteId,
    );
  }

  Future<List<RegistrationDecisionItem>> registrationHistory(String? siteId) =>
      _repository.registrationHistory(siteId);

  Future<void> _loadPendingRegistrations(
    String? siteId,
    bool Function() isCurrent,
  ) async {
    if (isTestModeProvider() || !isSiteManagerProvider()) return;
    if (!isCurrent()) return;
    try {
      final requests = await _repository.pendingRegistrations(siteId);
      if (!isCurrent()) return;
      pendingRegistrations = requests;
      notifyListeners();
    } catch (error) {
      if (!isCurrent()) return;
      AppLogger.warn(
        'Pending registration fetch failed',
        tag: 'ResidentsController',
        error: error,
      );
    }
  }

  /// Rejects a registration request. `rejected` is true only when the request
  /// was rejected; `error` is a user-readable message when the server refused
  /// it (for example a 400 validation error).
  Future<({bool rejected, String? error})> rejectRegistration(
    String requestId, {
    String? reason,
  }) async {
    if (!isTestModeProvider()) {
      try {
        if (!await _repository.rejectRegistration(requestId, reason: reason)) {
          return (rejected: false, error: null);
        }
      } catch (error) {
        AppLogger.warn(
          'Registration rejection failed',
          tag: 'ResidentsController',
          error: error,
        );
        return (rejected: false, error: AppStrings.userErrorMessage(error));
      }
    }
    pendingRegistrations = pendingRegistrations
        .where((request) => request.id != requestId)
        .toList();
    notifyListeners();
    return (rejected: true, error: null);
  }

  Future<ApprovedRegistrationRequest?> approveRegistration(
    String requestId, {
    DateTime? moveInDate,
  }) async {
    final index = pendingRegistrations.indexWhere(
      (request) => request.id == requestId,
    );
    if (index < 0) return null;
    final request = pendingRegistrations[index];
    var temporaryPassword = isTestModeProvider()
        ? 'SP-SAKIN-${DateTime.now().millisecondsSinceEpoch.toString().substring(9)}'
        : '';
    if (!isTestModeProvider()) {
      try {
        final result = await _repository.approveRegistration(
          requestId,
          effectiveDate: moveInDate?.toIso8601String().split('T').first,
        );
        if (!result.approved) return null;
        if (result.temporaryPassword?.isNotEmpty ?? false) {
          temporaryPassword = result.temporaryPassword!;
        }
      } catch (error) {
        AppLogger.warn(
          'Registration approval failed',
          tag: 'ResidentsController',
          traceId: error is AppException ? error.traceId : null,
          error: error,
        );
        rethrow;
      }
    }
    pendingRegistrations = pendingRegistrations
        .where((item) => item.id != requestId)
        .toList();
    notifyListeners();
    return ApprovedRegistrationRequest(
      request: request,
      temporaryPassword: temporaryPassword,
    );
  }

  String _resolveUnitId(String? unitId) =>
      unitId ?? activeUnitIdProvider() ?? fallbackUnitNumberProvider() ?? '1';

  /// The site the session is known to belong to, or null when none is attached.
  String? _knownSiteId([String? siteId]) =>
      siteId ?? siteIdProvider() ?? fallbackSiteIdProvider();

  String _resolveSiteId([String? siteId]) => _knownSiteId(siteId) ?? '1';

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

    final resolvedSiteId =
        siteId ?? siteIdProvider() ?? fallbackSiteIdProvider();
    // Against the real backend only the session's own site may be asked for:
    // a guessed default site answers 404 for a manager of another site (#1406).
    // The site overview loads the directory once the site is attached.
    if (!isTestMode && resolvedSiteId == null) {
      AppLogger.debug(
        'Resident directory skipped: no site attached to the session',
        tag: 'ResidentsController',
      );
      return;
    }
    final effectiveSiteId = resolvedSiteId ?? '1';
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
          email: flat.hasResident
              ? '${flat.residentName.toLowerCase().replaceAll(' ', '.')}@example.com'
              : '',
          phone: '0555 123 4567',
          landShare: '1',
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
