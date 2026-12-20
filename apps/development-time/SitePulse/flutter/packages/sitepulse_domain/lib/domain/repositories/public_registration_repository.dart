import '../models/public_registration_models.dart';

/// Persistence boundary for public invitation-based resident registration.
abstract interface class PublicRegistrationRepository {
  /// Submits a site-level self-registration request awaiting manager approval.
  Future<PendingSelfRegistrationResult> submitSiteRegistration(
    SiteSelfRegistrationRequest request,
  );

  /// Completes unit-scoped co-resident registration using a unit invite token.
  Future<UnitResidentRegistrationResult> registerUnitResident(
    UnitResidentRegistrationRequest request,
  );
}
