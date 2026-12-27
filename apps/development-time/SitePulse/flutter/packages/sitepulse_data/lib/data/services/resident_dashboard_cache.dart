import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/formatting/json_decimal.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

import 'platform_env.dart';

/// Stores the last successful resident dashboard response for offline startup.
class ResidentDashboardCache {
  static const _key = 'resident_dashboard_cache_v1';

  static void clear() => writePreference(_key, null);

  /// Keeps the live answer for the offline view of this resident's flat.
  static void remember(
    UserSession session,
    ApartmentUnit unit,
    Map<String, dynamic> data,
  ) => save(
    email: session.email,
    residentId: session.id,
    role: session.role.name,
    siteId: unit.siteId,
    unitId: unit.id,
    data: data,
    fullName: session.fullName,
    siteName: unit.siteName,
    unitName: unit.displayLabel,
  );

  static void save({
    required String email,
    required String residentId,
    required String role,
    required String siteId,
    required String unitId,
    required Map<String, dynamic> data,
    String? fullName,
    String? siteName,
    String? unitName,
  }) {
    final scope = _scope(email, residentId, role, siteId, unitId);
    if (scope == null) {
      return;
    }
    try {
      final envelope = <String, dynamic>{
        'scope': scope,
        'data': data,
        if (fullName != null || siteName != null || unitName != null)
          'display': {
            'full_name': ?fullName,
            'site_name': ?siteName,
            'unit_name': ?unitName,
          },
      };
      writePreference(_key, json.encode(envelope));
    } catch (_) {
      // A blocked or full browser store must not fail a successful live sync.
    }
  }

  /// Restores the last authorized resident session and dashboard snapshot
  /// from local storage for offline startup (`SC-01-06-01`).
  static CachedResidentSession? readAuthorizedOfflineSession() {
    try {
      final raw = readPreference(_key);
      if (raw == null) {
        return null;
      }
      final envelope = json.decode(raw) as Map<String, dynamic>;
      final scope = envelope['scope'];
      final data = envelope['data'];
      if (scope is! Map || data is! Map) {
        return null;
      }
      final email = scope['email']?.toString().trim().toLowerCase() ?? '';
      final residentId = scope['resident_id']?.toString() ?? '';
      final roleName = scope['role']?.toString() ?? '';
      final siteId = scope['site_id']?.toString() ?? '';
      final unitId = scope['unit_id']?.toString() ?? '';
      if (email.isEmpty ||
          residentId.isEmpty ||
          siteId.isEmpty ||
          unitId.isEmpty) {
        return null;
      }
      final role = UserRole.values.cast<UserRole?>().firstWhere(
        (r) =>
            r != null &&
            r.name == roleName &&
            (r == UserRole.homeOwner || r == UserRole.homeResident),
        orElse: () => null,
      );
      if (role == null) {
        return null;
      }
      final display = envelope['display'] is Map
          ? Map<String, dynamic>.from(envelope['display'] as Map)
          : const <String, dynamic>{};
      final snapshot = ResidentDashboardSnapshot.fromJson(
        Map<String, dynamic>.from(data),
        unitId,
      );
      return CachedResidentSession(
        email: email,
        residentId: residentId,
        role: role,
        siteId: siteId,
        unitId: unitId,
        fullName: display['full_name']?.toString() ?? '',
        siteName: display['site_name']?.toString() ?? '',
        unitName: display['unit_name']?.toString() ?? '',
        snapshot: snapshot,
      );
    } catch (_) {
      return null;
    }
  }

  /// [read] for the signed-in user, parsed.
  static ResidentDashboardSnapshot? readSnapshot(
    UserSession session, {
    required String siteId,
    required String unitId,
  }) {
    final data = read(
      email: session.email,
      residentId: session.id,
      role: session.role.name,
      siteId: siteId,
      unitId: unitId,
    );
    return data == null
        ? null
        : ResidentDashboardSnapshot.fromJson(data, unitId);
  }

  static Map<String, dynamic>? read({
    required String email,
    required String residentId,
    required String role,
    required String siteId,
    required String unitId,
  }) {
    final expectedScope = _scope(email, residentId, role, siteId, unitId);
    if (expectedScope == null) {
      return null;
    }
    try {
      final raw = readPreference(_key);
      if (raw == null) {
        return null;
      }
      final envelope = json.decode(raw) as Map<String, dynamic>;
      if (json.encode(envelope['scope']) != json.encode(expectedScope)) {
        return null;
      }
      return Map<String, dynamic>.from(envelope['data'] as Map);
    } catch (_) {
      return null;
    }
  }

  static Map<String, String>? _scope(
    String email,
    String residentId,
    String role,
    String siteId,
    String unitId,
  ) {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty ||
        residentId.isEmpty ||
        siteId.isEmpty ||
        unitId.isEmpty) {
      return null;
    }
    return {
      'email': normalizedEmail,
      'resident_id': residentId,
      'role': role,
      'site_id': siteId,
      'unit_id': unitId,
    };
  }
}

/// Authorized non-secret resident session metadata paired with a cached snapshot.
class CachedResidentSession {
  final String email;
  final String residentId;
  final UserRole role;
  final String siteId;
  final String unitId;
  final String fullName;
  final String siteName;
  final String unitName;
  final ResidentDashboardSnapshot snapshot;

  const CachedResidentSession({
    required this.email,
    required this.residentId,
    required this.role,
    required this.siteId,
    required this.unitId,
    required this.fullName,
    required this.siteName,
    required this.unitName,
    required this.snapshot,
  });

  /// Apartment unit rebuilt from this cached offline session.
  ApartmentUnit toApartmentUnit() {
    final name = fullName.isNotEmpty ? fullName : email;
    return ApartmentUnit(
      id: unitId,
      siteId: siteId,
      siteName: siteName,
      block: '',
      unitNo: 0,
      floor: 0,
      landShare: 1,
      ownerName: name,
      tenantName: '',
      virtualIban: snapshot.virtualIban ?? '',
      advancePayment: snapshot.advancePayment,
      jointlyLiableTotal: snapshot.jointlyLiableTotal,
    );
  }
}

/// Typed resident dashboard values parsed from the live or cached API payload.
class ResidentDashboardSnapshot {
  final String? siteTitle;
  final List<CapitalDuesSummary> capitalDues;
  final List<MyUnit> myUnits;
  final String? virtualIban;
  final Decimal advancePayment;

  /// Tenant charges the resident is jointly liable for (KMK 22).
  final Decimal jointlyLiableTotal;
  final String? announcementTitle;
  final String? announcementContent;
  final int announcementCount;
  final List<DuesLiability> dues;
  final List<AccountTransactionItem>? transactions;

  const ResidentDashboardSnapshot({
    this.siteTitle,
    required this.capitalDues,
    this.myUnits = const [],
    required this.virtualIban,
    required this.advancePayment,
    required this.jointlyLiableTotal,
    required this.announcementTitle,
    required this.announcementContent,
    this.announcementCount = 0,
    required this.dues,
    required this.transactions,
  });

  ApartmentUnit applyToUnit(ApartmentUnit unit) {
    final title = siteTitle;
    final separator = title?.lastIndexOf(' • ') ?? -1;
    final unitLabel = separator >= 0 ? title!.substring(separator + 3) : '';
    final match = RegExp(r'^(.*) D:(\d+)$').firstMatch(unitLabel);
    return unit.copyWith(
      siteName: separator >= 0 ? title!.substring(0, separator) : null,
      block: match?.group(1),
      unitNo: match == null ? null : int.tryParse(match.group(2)!),
      virtualIban: virtualIban ?? unit.virtualIban,
      advancePayment: advancePayment,
      jointlyLiableTotal: jointlyLiableTotal,
    );
  }

  factory ResidentDashboardSnapshot.fromJson(
    Map<String, dynamic> data,
    String unitId,
  ) {
    // A paid project stays listed at zero, so it remains reachable (#1782).
    final capitalDues = (data['capital_dues'] as List<dynamic>? ?? const [])
        .map(
          (item) => CapitalDuesSummary.fromJson(item as Map<String, dynamic>),
        )
        .toList();
    final myUnits = (data['my_units'] as List<dynamic>? ?? const [])
        .map((item) => MyUnit.fromJson(item as Map<String, dynamic>))
        .toList();
    final dues = (data['dues'] as List<dynamic>? ?? const []).map((raw) {
      final item = raw as Map<String, dynamic>;
      final isPaid = item['status'] == 'PAID';
      final dueDate =
          DateTime.tryParse(item['due_date']?.toString() ?? '') ??
          DateTime.now();
      final today = DateTime.now().toUtc();
      final daysOverdue = isPaid
          ? 0
          : (item['days_overdue'] as num?)?.toInt() ??
                DateTime.utc(today.year, today.month, today.day)
                    .difference(
                      DateTime.utc(dueDate.year, dueDate.month, dueDate.day),
                    )
                    .inDays
                    .clamp(0, 1 << 31)
                    .toInt();
      return DuesLiability(
        id: item['id'] as String? ?? '',
        unitId: unitId,
        period: item['period'] as String? ?? '',
        periodStatus: item['period_status'] as String?,
        debtorType: DebtorType.fromCode(item['debtor_type'] as String?),
        principalAmount: readDecimal(item, 'principal_amount'),
        delayPenalty: isPaid
            ? Decimal.zero
            : readDecimal(item, 'delay_penalty'),
        paidPenalty: item['paid_penalty'] == null
            ? null
            : readDecimal(item, 'paid_penalty'),
        totalAmount: isPaid ? Decimal.zero : readDecimal(item, 'total_amount'),
        dueDate: dueDate,
        daysOverdue: daysOverdue,
        status: isPaid
            ? DebtStatus.paid
            : (data['is_overdue'] == true
                  ? DebtStatus.overdue
                  : DebtStatus.pending),
      );
    }).toList();
    final txList = data['transactions'] as List<dynamic>?;
    return ResidentDashboardSnapshot(
      siteTitle: data['site_title'] as String?,
      capitalDues: capitalDues,
      myUnits: myUnits,
      virtualIban: data['virtual_iban'] as String?,
      advancePayment: readDecimal(data, 'advance_payment'),
      jointlyLiableTotal: readDecimal(data, 'jointly_liable_total'),
      announcementTitle: data['announcement_title'] as String?,
      announcementContent: data['announcement_content'] as String?,
      announcementCount: (data['announcement_count'] as num?)?.toInt() ?? 0,
      dues: dues,
      transactions: txList
          ?.map(
            (item) =>
                AccountTransactionItem.fromJson(item as Map<String, dynamic>),
          )
          .toList(),
    );
  }
}
