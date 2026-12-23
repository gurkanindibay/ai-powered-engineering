import 'package:sitepulse_domain/domain/models/public_registration_models.dart';
import 'package:sitepulse_domain/domain/repositories/public_registration_repository.dart';

import '../datasources/public_registration_remote_datasource.dart';
import '../datasources/sitepulse_api_client.dart';

/// Concrete [PublicRegistrationRepository] backed by [PublicRegistrationRemoteDatasource].
class ApiPublicRegistrationRepository implements PublicRegistrationRepository {
  ApiPublicRegistrationRepository({
    SitePulseApiClient? client,
    PublicRegistrationRemoteDatasource? datasource,
  }) : _datasource =
           datasource ?? PublicRegistrationRemoteDatasource(client: client);

  final PublicRegistrationRemoteDatasource _datasource;

  @override
  Future<InvitationPreview> checkInvitation(
    PublicRegistrationRouteTarget target,
  ) => _datasource.checkInvitation(target);

  @override
  Future<PendingSelfRegistrationResult> submitSiteRegistration(
    SiteSelfRegistrationRequest request,
  ) => _datasource.submitSiteRegistration(request);

  @override
  Future<UnitResidentRegistrationResult> registerUnitResident(
    UnitResidentRegistrationRequest request,
  ) => _datasource.registerUnitResident(request);
}
