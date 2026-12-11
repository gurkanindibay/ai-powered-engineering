import '../models/auth_models.dart';
import '../models/professional_models.dart';

/// A site's accountant and auditor accounts, and the signed-in account's profiles.
abstract class ProfessionalRepository {
  Future<List<ProfessionalAccount>> list();

  /// Invites [email] as [role]; returns false when the e-mail could not be sent.
  Future<bool> invite({
    required String email,
    required String fullName,
    required UserRole role,
    DataAgreement? agreement,
  });

  /// Sends a new activation link; returns false when it could not be sent.
  Future<bool> resend(String userId, UserRole role);

  Future<void> remove(String userId, UserRole role);

  Future<void> recordAgreement(String userId, DataAgreement agreement);

  Future<List<AccountProfile>> profiles();

  /// Makes this profile the session's; read the signed-in user again afterwards.
  Future<void> switchProfile(String siteId, UserRole role);

  /// The signed-in user as the session's profile sees it.
  Future<Map<String, dynamic>> currentUser();
}
