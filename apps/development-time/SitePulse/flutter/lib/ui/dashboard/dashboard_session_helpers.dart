import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

/// Pure helpers extracted from the dashboard controller (no controller state).

/// Aggregates per-flat payment status into a collection summary.
ComplexCollectionSummary summarizeFlats(List<FlatPaymentStatus> list) {
  var billed = Decimal.zero;
  var collected = Decimal.zero;
  var remaining = Decimal.zero;
  var advance = Decimal.zero;
  var paid = 0;
  var overdue = 0;
  for (final flat in list) {
    billed += flat.billedAmount;
    collected += flat.collectedAmount;
    advance += flat.advanceBalance;
    if (flat.isPaid && flat.billedAmount > Decimal.zero) paid++;
    if (!flat.isPaid && flat.billedAmount > Decimal.zero) {
      overdue++;
      remaining += flat.amountDue;
    }
  }
  return ComplexCollectionSummary(
    totalExpected: billed,
    totalCollected: collected,
    totalOverdueWithInterest: remaining,
    totalAdvanceBalance: advance,
    paidUnitsCount: paid,
    overdueUnitsCount: overdue,
    totalUnitsCount: list.length,
  );
}

/// Whether decoding the failed response reports a step-up requirement.
bool isStepUpRequired(void Function() decodeResponse) {
  try {
    decodeResponse();
    return false;
  } on ApiException catch (error) {
    return error.code == 'STEP_UP_REQUIRED';
  } catch (_) {
    return false;
  }
}

/// Role guessed from the e-mail address for local / test-mode logins.
UserRole inferRoleFromEmail(String email) {
  if (email.contains('admin')) return UserRole.saasAdmin;
  if (email.contains('yonetim') ||
      email.contains('yonetici') ||
      email.contains('manager') ||
      email.contains('mehmet')) {
    return UserRole.siteManager;
  }
  if (email.contains('sakin') || email.contains('zeynep')) {
    return UserRole.homeResident;
  }
  return UserRole.homeOwner;
}

/// Whether a login error body reports invalid credentials.
bool isInvalidCredentialsBody(String body) =>
    body.contains('Invalid email or password') ||
    body.contains('kullanıcı adı veya şifre hatalı');

/// Home owner whose owner or tenant e-mail matches [email] (case-insensitive).
HomeOwnerItem? findHomeOwnerByEmail(List<HomeOwnerItem> owners, String email) {
  final needle = email.toLowerCase();
  for (final h in owners) {
    if (h.email.toLowerCase() == needle ||
        h.tenantEmail?.toLowerCase() == needle) {
      return h;
    }
  }
  return null;
}

/// Site whose manager e-mail matches [email] (case-insensitive).
TenantSiteItem? findSiteByAdminEmail(List<TenantSiteItem> sites, String email) {
  final needle = email.toLowerCase();
  for (final s in sites) {
    if (s.adminEmail.toLowerCase() == needle) return s;
  }
  return null;
}
