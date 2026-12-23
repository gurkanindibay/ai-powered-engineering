import '../models/public_registration_models.dart';

/// Persistence boundary for public invitation-based resident registration.
abstract interface class PublicRegistrationRepository {
  /// Checks the link's token without consuming it. Fails with the API's
  /// `INVALID_INVITATION` error when the link no longer works.
  Future<InvitationPreview> checkInvitation(
    PublicRegistrationRouteTarget target,
  );

  /// Submits a site-level self-registration request awaiting manager approval.
  Future<PendingSelfRegistrationResult> submitSiteRegistration(
    SiteSelfRegistrationRequest request,
  );

  /// Completes unit-scoped co-resident registration using a unit invite token.
  Future<UnitResidentRegistrationResult> registerUnitResident(
    UnitResidentRegistrationRequest request,
  );
}
