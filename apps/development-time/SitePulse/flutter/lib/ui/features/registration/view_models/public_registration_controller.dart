import 'package:flutter/foundation.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/household_relationship.dart';
import 'package:sitepulse_domain/domain/models/public_registration_models.dart';
import 'package:sitepulse_domain/domain/repositories/public_registration_repository.dart';

/// Current lifecycle stage of the public self-registration flow.
enum PublicRegistrationStage {
  form,
  submittedPending,
  completedUnitResident,
  invalidToken,
}

/// ViewModel driving public site and unit-scoped resident self-registration.
class PublicRegistrationViewModel extends ChangeNotifier {
  PublicRegistrationViewModel({
    required this.target,
    required PublicRegistrationRepository repository,
  }) : _repository = repository {
    _relationship = HouseholdRelationship.fromValue(target.relationship).code;
    if (!target.hasValidLinkStructure) {
      _stage = PublicRegistrationStage.invalidToken;
      _errorMessage = AppStrings.registrationIncompleteLink;
    } else {
      _stage = PublicRegistrationStage.form;
      if (target.token.trim().isNotEmpty) _checkInvitation();
    }
  }

  final PublicRegistrationRouteTarget target;
  final PublicRegistrationRepository _repository;

  late PublicRegistrationStage _stage;
  PublicRegistrationStage get stage => _stage;

  bool _isSubmitting = false;
  bool get isSubmitting => _isSubmitting;
  bool _disposed = false;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  RegistrationOccupancyRole _occupancyRole = RegistrationOccupancyRole.owner;
  RegistrationOccupancyRole get occupancyRole => _occupancyRole;

  late String _relationship;
  String get relationship => _relationship;

  PendingSelfRegistrationResult? _pendingResult;
  PendingSelfRegistrationResult? get pendingResult => _pendingResult;

  UnitResidentRegistrationResult? _unitResult;
  UnitResidentRegistrationResult? get unitResult => _unitResult;

  InvitationPreview? _preview;
  InvitationPreview? get preview => _preview;

  bool _retriedToken = false;

  /// The token is only shown to the applicant when the link cannot supply it.
  bool get showTokenField => _retriedToken || target.token.trim().isEmpty;

  /// Reports a dead link before the form is filled in. Any other failure is
  /// ignored: submitting still validates the token.
  Future<void> _checkInvitation() async {
    try {
      final preview = await _repository.checkInvitation(target);
      if (_disposed || _stage != PublicRegistrationStage.form) return;
      _preview = preview;
      _notifyIfActive();
    } on ApiException catch (error) {
      if (_disposed || _stage != PublicRegistrationStage.form) return;
      if (_isInvalidOrExpiredTokenError(error)) _showInvalidLink();
    } catch (error, stack) {
      AppLogger.warn(
        'Invitation check failed',
        tag: 'PublicRegistration',
        error: error,
        stackTrace: stack,
      );
    }
  }

  void _showInvalidLink() {
    _stage = PublicRegistrationStage.invalidToken;
    _errorMessage = target.isUnitInvite
        ? AppStrings.registrationInvalidUnitLink
        : AppStrings.registrationInvalidSiteLink;
    _notifyIfActive();
  }

  bool get canRetryWithAnotherToken => target.hasValidLinkStructure;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notifyIfActive() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void setOccupancyRole(RegistrationOccupancyRole role) {
    if (_occupancyRole == role) return;
    _occupancyRole = role;
    _notifyIfActive();
  }

  void setRelationship(String code) {
    final normalized = HouseholdRelationship.fromValue(code).code;
    if (_relationship == normalized) return;
    _relationship = normalized;
    _notifyIfActive();
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    _notifyIfActive();
  }

  void retryWithAnotherToken() {
    if (!canRetryWithAnotherToken) return;
    _retriedToken = true;
    _stage = PublicRegistrationStage.form;
    _errorMessage = null;
    _notifyIfActive();
  }

  Future<bool> submitSiteRegistration({
    required String token,
    required String block,
    required int unitNo,
    required int floor,
    required String fullName,
    required String email,
    required String phone,
  }) async {
    if (_isSubmitting || _disposed) return false;
    _isSubmitting = true;
    _errorMessage = null;
    _notifyIfActive();

    try {
      final result = await _repository.submitSiteRegistration(
        SiteSelfRegistrationRequest(
          siteSlug: target.siteSlug,
          token: token.trim(),
          block: block.trim(),
          unitNo: unitNo,
          floor: floor,
          fullName: fullName.trim(),
          email: email.trim(),
          phone: phone.trim(),
          isResident: _occupancyRole.isResident,
        ),
      );
      if (_disposed) return false;
      _pendingResult = result;
      _stage = PublicRegistrationStage.submittedPending;
      _isSubmitting = false;
      _notifyIfActive();
      return true;
    } on AppException catch (error) {
      if (_disposed) return false;
      _handleAppException(error);
      return false;
    } catch (error, stack) {
      AppLogger.warn(
        'Public site registration submission failed',
        tag: 'PublicRegistration',
        error: error,
        stackTrace: stack,
      );
      if (_disposed) return false;
      _isSubmitting = false;
      _errorMessage = AppStrings.registrationNetworkError;
      _notifyIfActive();
      return false;
    }
  }

  Future<bool> submitUnitRegistration({
    required String token,
    required String fullName,
    required String email,
    String? phone,
  }) async {
    if (_isSubmitting || _disposed) return false;
    _isSubmitting = true;
    _errorMessage = null;
    _notifyIfActive();

    final trimmedPhone = phone?.trim() ?? '';
    try {
      final result = await _repository.registerUnitResident(
        UnitResidentRegistrationRequest(
          token: token.trim(),
          fullName: fullName.trim(),
          email: email.trim(),
          phone: trimmedPhone.isEmpty ? null : trimmedPhone,
          relationship: _relationship,
        ),
      );
      if (_disposed) return false;
      _unitResult = result;
      _stage = PublicRegistrationStage.completedUnitResident;
      _isSubmitting = false;
      _notifyIfActive();
      return true;
    } on AppException catch (error) {
      if (_disposed) return false;
      _handleAppException(error);
      return false;
    } catch (error, stack) {
      AppLogger.warn(
        'Public unit resident registration failed',
        tag: 'PublicRegistration',
        error: error,
        stackTrace: stack,
      );
      if (_disposed) return false;
      _isSubmitting = false;
      _errorMessage = AppStrings.registrationNetworkError;
      _notifyIfActive();
      return false;
    }
  }

  void _handleAppException(AppException error) {
    if (_disposed) return;
    _isSubmitting = false;
    if (error is ApiException) {
      if (_isInvalidOrExpiredTokenError(error)) {
        _showInvalidLink();
        return;
      }
      if (error.isConflict) {
        final fallback = error.message.trim().isEmpty
            ? AppStrings.registrationFailure
            : error.message.trim();
        _errorMessage = switch (error.code) {
          'REGISTRATION_PENDING' => AppStrings.registrationPending,
          'ACCOUNT_EXISTS' => AppStrings.registrationConflict,
          'NO_ACTIVE_HOUSEHOLD' => AppStrings.registrationNoActiveHousehold,
          _ => AppStrings.localizedErrorMessage(error.code, fallback: fallback),
        };
        _notifyIfActive();
        return;
      }
      final fallback = error.message.trim().isNotEmpty
          ? error.message.trim()
          : AppStrings.registrationFailure;
      _errorMessage = AppStrings.localizedErrorMessage(
        error.code,
        fallback: fallback,
      );
      _notifyIfActive();
      return;
    }
    _errorMessage = AppStrings.userErrorMessage(error);
    _notifyIfActive();
  }

  static bool _isInvalidOrExpiredTokenError(ApiException error) =>
      error.statusCode == 400 && error.code == 'INVALID_INVITATION';
}
