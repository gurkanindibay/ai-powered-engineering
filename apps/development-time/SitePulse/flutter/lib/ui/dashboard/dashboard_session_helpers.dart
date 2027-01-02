import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import '../../l10n/app_strings.dart';

/// Pure helpers extracted from the dashboard controller (no controller state).

/// Units listed under a dues status filter (`ALL`, `PAID`, `OVERDUE`). The
/// filter chips count with this too, so a chip always matches its rows.
List<FlatPaymentStatus> filterFlats(
  List<FlatPaymentStatus> list,
  String filter,
) => switch (filter) {
  'OVERDUE' => list.where((f) => f.isOverdue).toList(),
  // Every row marked "BORÇ YOK" (or settled) counts under Borcu Kalmayan,
  // before or after the first accrual.
  'PAID' => list.where((f) => f.isDebtFree).toList(),
  _ => list,
};

/// Aggregates per-flat payment status into a collection summary.
ComplexCollectionSummary summarizeFlats(List<FlatPaymentStatus> list) {
  var billed = Decimal.zero;
  var collected = Decimal.zero;
  var remaining = Decimal.zero;
  var advance = Decimal.zero;
  var olderDebtTotal = Decimal.zero;
  var otherDebtTotal = Decimal.zero;
  var paid = 0;
  var unpaid = 0;
  var totalDebtUnits = 0;
  for (final flat in list) {
    billed += flat.billedAmount;
    collected += flat.collectedAmount;
    advance += flat.advanceBalance;
    olderDebtTotal += flat.olderDebt;
    otherDebtTotal += flat.otherOpenDebt;
    final owesThisPeriod = !flat.isPaid && flat.billedAmount > Decimal.zero;
    if (flat.isPaid && flat.billedAmount > Decimal.zero) paid++;
    if (owesThisPeriod) {
      unpaid++;
      remaining += flat.amountDue;
    }
    if (owesThisPeriod ||
        flat.hasOlderDebt ||
        flat.otherOpenDebt > Decimal.zero) {
      totalDebtUnits++;
    }
  }
  return ComplexCollectionSummary(
    totalExpected: billed,
    totalCollected: collected,
    totalOverdueWithInterest: remaining,
    totalAdvanceBalance: advance,
    olderDebtTotal: olderDebtTotal,
    otherDebtTotal: otherDebtTotal,
    paidUnitsCount: paid,
    // The same rule as the "Geciken" chip: past due, or owing from earlier.
    overdueUnitsCount: filterFlats(list, 'OVERDUE').length,
    unpaidUnitsCount: unpaid,
    totalDebtUnitsCount: totalDebtUnits,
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

/// Extracts a user-friendly, localized error message from an HTTP response
/// body, parsing the standard `{"error": {"code": "...", "message": "..."}}` envelope.
String extractErrorMessageFromBody(
  int statusCode,
  List<int> bodyBytes, {
  String? fallback,
}) {
  final bodyText = utf8.decode(bodyBytes);
  try {
    final decoded = json.decode(bodyText);
    if (decoded is Map<String, dynamic>) {
      if (decoded['error'] is Map<String, dynamic>) {
        final err = decoded['error'] as Map<String, dynamic>;
        final code = err['code']?.toString();
        final serverMsg = err['message']?.toString();
        return AppStrings.localizedErrorMessage(
          code,
          fallback: serverMsg ?? fallback,
        );
      } else if (decoded['error'] is String) {
        return AppStrings.localizeBackendMessage(decoded['error'] as String);
      } else if (decoded['message'] != null) {
        return AppStrings.localizeBackendMessage(decoded['message'].toString());
      }
    }
  } catch (_) {
    // Not a valid JSON envelope, fallback below.
  }
  final trimmed = bodyText.trim();
  if (trimmed.isNotEmpty &&
      !trimmed.startsWith('{') &&
      !trimmed.startsWith('[')) {
    return AppStrings.localizeBackendMessage(trimmed);
  }
  return fallback ?? 'İşlem başarısız oldu (HTTP $statusCode)';
}

/// Whether a bulk-accrual response recorded or confirmed a billing period.
bool didAccrualRecordPeriod(Map<String, dynamic> data) {
  final raw = data['newly_accrued_units_count'];
  final count = raw is int ? raw : int.tryParse(raw?.toString() ?? '') ?? 0;
  return count > 0 || data['already_accrued'] == true;
}

/// Parses quick-login users, ignoring incomplete development accounts.
List<DevQuickUser> parseDevQuickUsers(List<dynamic> data) => data
    .whereType<Map<String, dynamic>>()
    .map((item) {
      try {
        return DevQuickUser.fromJson(item);
      } catch (_) {
        return null;
      }
    })
    .whereType<DevQuickUser>()
    .where((user) => user.email.isNotEmpty)
    .toList(growable: false);

/// Clears the displayed ledger after a response contains no dues.
List<FlatPaymentStatus> zeroFlatLedger(List<FlatPaymentStatus> flats) => flats
    .map((flat) => flat.copyWith(
      amountDue: Decimal.zero,
      billedAmount: Decimal.zero,
      collectedAmount: Decimal.zero,
      isPaid: true,
      daysOverdue: 0,
      paidDateStr: null,
    ))
    .toList();
