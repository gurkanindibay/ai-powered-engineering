import 'dart:convert';

import 'package:decimal/decimal.dart';
import 'package:sitepulse_domain/domain/formatting/unit_label.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/models/household_relationship.dart';
import 'package:sitepulse_domain/domain/models/person_ref.dart';
import 'package:sitepulse_domain/domain/models/unit_state.dart';
import 'package:sitepulse_domain/domain/repositories/person_repository.dart';
import 'package:sitepulse_domain/domain/repositories/residents_repository.dart';

import '../datasources/sitepulse_api_client.dart';

/// API-backed resident directory repository.
class ApiResidentsRepository implements ResidentsRepository {
  ApiResidentsRepository({
    SitePulseApiClient? client,
    required PersonDirectoryGateway personDirectory,
  }) : _client = client ?? SitePulseApiClient.shared,
       _personDirectory = personDirectory;

  final SitePulseApiClient _client;
  final PersonDirectoryGateway _personDirectory;

  @override
  Future<List<HomeOwnerItem>> homeOwners(String siteId) async {
    final response = await _client
        .get(_client.uri('/api/v1/site-admin/home-owners', {'site_id': siteId}))
        .timeout(const Duration(seconds: 4));
    final data = _client.decode(response) as List<dynamic>;
    final seenKeys = <String>{};
    return data
        .whereType<Map<String, dynamic>>()
        .map(HomeOwnerItem.fromJson)
        .where((item) {
          final block = item.block
              .toUpperCase()
              .replaceAll('BLOK', '')
              .replaceAll(RegExp(r'[^A-Z0-9]'), '')
              .trim();
          return seenKeys.add('$block-${item.unitNo}');
        })
        .toList();
  }

  @override
  Future<List<RegistrationRequestItem>> pendingRegistrations(
    String? siteId,
  ) async {
    final response = await _client
        .get(
          _client.uri('/api/v1/registration/pending', {
            if (siteId != null && siteId.isNotEmpty) 'site_id': siteId,
          }),
        )
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) {
      throw StateError(
        'Pending registration request returned ${response.statusCode}',
      );
    }
    final data = jsonDecode(response.body) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .where(
          (item) =>
              (item['status'] as String? ?? 'PENDING').toUpperCase() ==
              'PENDING',
        )
        .map(
          (item) => RegistrationRequestItem(
            id: item['request_id'] as String? ?? '',
            block: item['block'] as String? ?? '',
            unitNo: (item['unit_no'] as num?)?.toInt() ?? 0,
            floor: (item['floor'] as num?)?.toInt() ?? 0,
            fullName: item['full_name'] as String? ?? '',
            email: item['email'] as String? ?? '',
            phone: item['phone'] as String? ?? '',
            isResident: item['is_resident'] as bool? ?? false,
            duesAmount: Decimal.zero,
            timeAgoStr: item['submitted_at'] as String? ?? '',
          ),
        )
        .toList();
  }

  @override
  Future<List<RegistrationDecisionItem>> registrationHistory(
    String? siteId,
  ) async {
    final response = await _client
        .get(
          _client.uri('/api/v1/registration/history', {
            if (siteId != null && siteId.isNotEmpty) 'site_id': siteId,
          }),
        )
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) {
      throw StateError(
        'Registration history request returned ${response.statusCode}',
      );
    }
    final data = jsonDecode(response.body) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(
          (item) => RegistrationDecisionItem(
            id: item['request_id'] as String? ?? '',
            block: item['block'] as String? ?? '',
            unitNo: (item['unit_no'] as num?)?.toInt() ?? 0,
            fullName: item['full_name'] as String? ?? '',
            isResident: item['is_resident'] as bool? ?? false,
            approved:
                (item['status'] as String? ?? '').toUpperCase() == 'APPROVED',
            decidedAt: DateTime.tryParse(item['decided_at'] as String? ?? ''),
            decidedByName: item['decided_by_name'] as String?,
            rejectionReason: item['rejection_reason'] as String?,
          ),
        )
        .toList();
  }

  @override
  Future<bool> rejectRegistration(String requestId, {String? reason}) async {
    final trimmed = reason?.trim();
    final response = await _client
        .post(
          _client.uri('/api/v1/registration/reject/$requestId'),
          headers: (trimmed == null || trimmed.isEmpty)
              ? null
              : const {'Content-Type': 'application/json'},
          body: (trimmed == null || trimmed.isEmpty)
              ? null
              : jsonEncode({'reason': trimmed}),
        )
        .timeout(const Duration(seconds: 4));
    return response.statusCode == 200;
  }

  @override
  Future<RegistrationApprovalResult> approveRegistration(
    String requestId, {
    String? effectiveDate,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/registration/approve/$requestId'),
          headers: effectiveDate == null
              ? null
              : const {'Content-Type': 'application/json'},
          body: effectiveDate == null
              ? null
              : jsonEncode({'effective_date': effectiveDate}),
        )
        .timeout(const Duration(seconds: 4));
    final data = _client.decodeMap(response);
    final temporaryPassword = data['temporary_password']?.toString();
    return RegistrationApprovalResult(
      approved: true,
      temporaryPassword: temporaryPassword,
    );
  }

  @override
  Future<ResidentInviteLink> unitInviteLink(String unitId) async {
    final response = await _client
        .get(_client.uri('/api/v1/home-residents/invite-link/$unitId'))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw StateError('Unit invite endpoint returned ${response.statusCode}');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return ResidentInviteLink(
      url: data['invite_url'] as String,
      token: data['token'] as String,
      scopeName: unitLabel('${data['building']}', '${data['unit_number']}'),
      siteName: data['site_name']?.toString() ?? '',
      expiresAt: DateTime.parse(data['expires_at'] as String).toLocal(),
      securityNotice: data['security_notice'] as String,
    );
  }

  @override
  Future<ResidentInviteLink> siteInviteLink(String siteId) async {
    final response = await _client
        .get(
          _client.uri('/api/v1/registration/invite-link', {'site_id': siteId}),
        )
        .timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) {
      _client.decode(response);
      throw StateError('Site invite endpoint returned ${response.statusCode}');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final url = data['join_url']?.toString() ?? '';
    final token = data['token']?.toString() ?? '';
    final siteName = data['site_name']?.toString() ?? '';
    if (url.isEmpty || token.isEmpty || siteName.isEmpty) {
      throw const FormatException('The invitation response is incomplete.');
    }
    return ResidentInviteLink(
      url: url,
      token: token,
      scopeName: siteName,
      siteName: siteName,
      expiresAt: DateTime.tryParse(data['expires_at']?.toString() ?? '')
          ?.toLocal(),
      securityNotice:
          'Bu bağlantı $siteName için kayıt başvurusu oluşturur ve 7 gün içinde geçerliliğini yitirir.',
    );
  }

  @override
  Future<Map<String, dynamic>> transferUnitOwnership({
    required String unitId,
    required String siteId,
    required String newOwnerName,
    String? newOwnerPhone,
    String? newOwnerEmail,
    String? notes,
    required bool newOwnerMovesIn,
    int? newOwnerPersonId,
    String? sellerPaysOverrideReason,
    DateTime? transferDate,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/site-admin/units/$unitId/transfer-ownership'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            if (sellerPaysOverrideReason != null &&
                sellerPaysOverrideReason.isNotEmpty)
              'seller_pays_override_reason': sellerPaysOverrideReason,
            'new_owner_moves_in': newOwnerMovesIn,
            if (transferDate != null)
              'transfer_date': transferDate.toIso8601String().substring(0, 10),
            if (newOwnerPersonId != null)
              'new_owner_person_id': newOwnerPersonId,
            'site_id': siteId,
            'unit_id': unitId,
            'new_owner_name': newOwnerName,
            'new_owner_phone': newOwnerPhone,
            'new_owner_email': newOwnerEmail,
            'notes': notes,
          }),
        )
        .timeout(const Duration(seconds: 4));
    if (response.statusCode == 200) {
      return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    }
    final body = utf8.decode(response.bodyBytes);
    return {
      'success': false,
      'needs_step_up':
          response.statusCode == 403 && body.contains('STEP_UP_REQUIRED'),
      'message': _errorMessage(body) ?? body,
    };
  }

  @override
  Future<HomeOwnerItem> registerHomeOwner({
    required String siteId,
    required String block,
    required int unitNo,
    String? houseType,
    required bool isResident,
    required String role,
    PersonRef? owner,
    PersonRef? tenant,
    List<RegistrationMember> members = const [],
    String? ownerName,
    String? email,
    String? phone,
    String? tenantFullName,
    String? tenantEmail,
    String? tenantPhone,
    int? landShare,
    Decimal? monthlyDues,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/site-admin/home-owners', {'site_id': siteId}),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'block': block,
            'unit_no': unitNo,
            'floor': ((unitNo - 1) ~/ 4) + 1,
            if (owner != null) 'owner': owner.toJson(),
            if (tenant != null) 'tenant': tenant.toJson(),
            if (members.isNotEmpty)
              'members': [
                for (final member in members)
                  {
                    'person': member.person.toJson(),
                    'relationship': member.relationship,
                  },
              ],
            if (owner == null) 'owner_full_name': ownerName,
            if (owner == null) 'email': email,
            if (owner == null) 'phone': phone,
            if (tenant == null) 'tenant_full_name': tenantFullName,
            if (tenant == null) 'tenant_email': tenantEmail,
            if (tenant == null) 'tenant_phone': tenantPhone,
            if (landShare != null) 'land_share': '$landShare',
            if (monthlyDues != null) 'monthly_dues': monthlyDues.toString(),
            if (houseType != null) 'house_type': houseType,
            'is_resident': isResident,
            'role': role,
          }),
        )
        .timeout(const Duration(seconds: 15));
    final data = _client.decodeMap(response);
    return HomeOwnerItem.fromJson(data);
  }

  @override
  Future<List<String>> updateHomeOwner({
    required String unitId,
    required String siteId,
    String? fullName,
    String? email,
    String? phone,
    String? tenantFullName,
    String? tenantEmail,
    String? tenantPhone,
    bool? removeTenant,
    String? houseType,
    Decimal? monthlyDues,
    String? landShare,
    bool? isResident,
  }) async {
    final response = await _client
        .put(
          _client.uri('/api/v1/site-admin/home-owners/$unitId', {
            'site_id': siteId,
          }),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            if (fullName != null) 'owner_full_name': fullName,
            if (email != null) 'email': email,
            if (phone != null) 'phone': phone,
            if (tenantFullName != null) 'tenant_full_name': tenantFullName,
            if (tenantEmail != null) 'tenant_email': tenantEmail,
            if (tenantPhone != null) 'tenant_phone': tenantPhone,
            if (removeTenant != null) 'remove_tenant': removeTenant,
            if (houseType != null) 'house_type': houseType,
            if (monthlyDues != null) 'monthly_dues': monthlyDues.toString(),
            if (landShare != null) 'land_share': landShare,
            if (isResident != null) 'is_resident': isResident,
          }),
        )
        .timeout(const Duration(seconds: 4));
    final data = _client.decodeMap(response);
    final pending = data['pending_email_changes'];
    if (pending is! List) return const [];
    return pending
        .whereType<Map<String, dynamic>>()
        .map((change) => change['new_email']?.toString() ?? '')
        .where((value) => value.isNotEmpty)
        .toList();
  }

  @override
  Future<List<UnitResidentMember>> householdMembers(String unitId) async {
    final response = await _client
        .get(_client.uri('/api/v1/home-residents/members/$unitId'))
        .timeout(const Duration(seconds: 3));
    final data = _client.decode(response) as List<dynamic>;
    return data
        .whereType<Map<String, dynamic>>()
        .map(UnitResidentMember.fromJson)
        .toList();
  }

  @override
  Future<UnitTenant?> unitTenant(String unitId) async {
    // Prevents malformed `/residents//tenant` HTTP URLs from any caller.
    if (unitId.trim().isEmpty) return null;
    final response = await _client
        .get(_client.uri('/api/v1/residents/$unitId/tenant'))
        .timeout(const Duration(seconds: 3));
    final tenant = _client.decodeMap(response)['tenant'];
    return tenant is Map<String, dynamic> ? UnitTenant.fromJson(tenant) : null;
  }

  @override
  Future<bool> addHouseholdMember({
    required String unitId,
    required String siteId,
    required PersonRef person,
    required String relationship,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/home-residents/members/$unitId', {
            'site_id': siteId,
          }),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'person': person.toJson(),
            'relationship': relationship,
          }),
        )
        .timeout(const Duration(seconds: 4));
    return response.statusCode == 200 || response.statusCode == 201;
  }

  @override
  Future<bool> updateHouseholdMember({
    required String unitId,
    required String siteId,
    required String residentId,
    required String fullName,
    required String phone,
    required String email,
    required String relationship,
  }) async {
    final response = await _client
        .put(
          _client.uri('/api/v1/home-residents/members/$unitId/$residentId', {
            'site_id': siteId,
          }),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'full_name': fullName,
            'phone': phone,
            'email': email,
            'relationship': relationship,
          }),
        )
        .timeout(const Duration(seconds: 4));
    return response.statusCode == 200 || response.statusCode == 204;
  }

  @override
  Future<bool> deleteHouseholdMember({
    required String unitId,
    required String siteId,
    required String residentId,
  }) async {
    final response = await _client
        .delete(
          _client.uri('/api/v1/home-residents/members/$unitId/$residentId', {
            'site_id': siteId,
          }),
        )
        .timeout(const Duration(seconds: 4));
    return response.statusCode == 200 || response.statusCode == 204;
  }

  @override
  Future<List<DuplicateCandidate>> findPossibleDuplicates({
    required String fullName,
    required String email,
    required String phone,
  }) => _personDirectory.findDuplicates(
    fullName: fullName,
    email: email,
    phone: phone,
  );

  @override
  Future<OccupancyTransitionResult> applyOccupancyTransition({
    required String unitId,
    required String siteId,
    required OccupancyCommand command,
    int? personId,
    String? fullName,
    String? email,
    String? phone,
    int? ownerPersonId,
    PersonRef? person,
    String? notes,
    String? effectiveDate,
  }) async {
    final response = await _client
        .post(
          _client.uri(
            '/api/v1/site-admin/units/$unitId/occupancy-transitions',
            {'site_id': siteId},
          ),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'command': command.code,
            if (person != null) 'person': person.toJson(),
            if (personId != null) 'person_id': personId,
            if (fullName != null) 'full_name': fullName,
            if (email != null) 'email': email,
            if (phone != null) 'phone': phone,
            if (ownerPersonId != null) 'owner_person_id': ownerPersonId,
            if (notes != null) 'notes': notes,
            if (effectiveDate != null) 'effective_date': effectiveDate,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode == 200)
      return const OccupancyTransitionResult.success();
    return OccupancyTransitionResult.failure(
      _errorMessage(response.body) ?? 'İşlem kaydedilemedi.',
    );
  }

  /// The server's message of a JSON error body, or null for any other body.
  static String? _errorMessage(String responseBody) {
    try {
      final body = jsonDecode(responseBody);
      if (body is Map<String, dynamic>) {
        final error = body['error'];
        return error is Map<String, dynamic>
            ? error['message']?.toString()
            : error?.toString() ?? body['message']?.toString();
      }
    } on FormatException {
      // Not a JSON envelope.
    }
    return null;
  }

  @override
  Future<UnitOccupancyState?> occupancyState({
    required String unitId,
    required String siteId,
  }) async {
    final response = await _client
        .get(
          _client.uri('/api/v1/site-admin/units/$unitId/occupancy-state', {
            'site_id': siteId,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return null;
    final body = jsonDecode(response.body);
    return body is Map<String, dynamic>
        ? UnitOccupancyState.fromJson(body)
        : null;
  }

  @override
  Future<OccupancyTransitionResult> moveOutResident({
    required String unitId,
    required String siteId,
    String? notes,
    required String endDate,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/site-admin/units/$unitId/move-out', {
            'site_id': siteId,
          }),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({'notes': notes, 'end_date': endDate}),
        )
        .timeout(const Duration(seconds: 4));
    if (response.statusCode == 200) {
      return const OccupancyTransitionResult.success();
    }
    return OccupancyTransitionResult.failure(_errorMessage(response.body));
  }

  @override
  Future<bool> moveInResident({
    required String unitId,
    required String siteId,
    required String role,
    required String fullName,
    required String email,
    String? phone,
    String? notes,
    int? personId,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/site-admin/units/$unitId/move-in', {
            'site_id': siteId,
          }),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'role': role,
            'person_id': ?personId,
            'full_name': fullName,
            'email': email,
            'phone': phone,
            'notes': notes,
          }),
        )
        .timeout(const Duration(seconds: 4));
    return response.statusCode == 200;
  }

  @override
  Future<List<OccupancyHistoryItem>> occupancyHistory({
    required String unitId,
    required String siteId,
  }) async {
    final response = await _client
        .get(
          _client.uri('/api/v1/site-admin/units/$unitId/occupancy-history', {
            'site_id': siteId,
          }),
        )
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) return const [];
    final body = jsonDecode(response.body);
    return body is List
        ? body
              .whereType<Map<String, dynamic>>()
              .map(OccupancyHistoryItem.fromJson)
              .toList()
        : const [];
  }

  @override
  Future<PrimaryResponsibleContact?> setPrimaryResponsibleResident({
    required String unitId,
    required String siteId,
    required String residentName,
    required String role,
    String? memberId,
    int? personId,
  }) async {
    final response = await _client
        .put(
          _client.uri('/api/v1/site-admin/units/$unitId/responsible-contact', {
            'site_id': siteId,
          }),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            if (personId != null) 'person_id': personId,
            'role': role,
            'resident_name': residentName,
            if (memberId != null) 'member_id': memberId,
          }),
        )
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) return null;
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return PrimaryResponsibleContact(
      name: data['primary_responsible_name']?.toString() ?? residentName,
      role: data['primary_responsible_role']?.toString() ?? role,
      phone: data['primary_responsible_phone']?.toString(),
      email: data['primary_responsible_email']?.toString(),
      memberId: data['primary_responsible_member_id']?.toString(),
    );
  }

  @override
  Future<HomeOwnerDeleteResult> deleteHomeOwner({
    required String unitId,
    required String siteId,
  }) async {
    final response = await _client
        .delete(
          _client.uri('/api/v1/site-admin/home-owners/$unitId', {
            'site_id': siteId,
          }),
        )
        .timeout(const Duration(seconds: 4));
    final deleted = response.statusCode == 200 || response.statusCode == 204;
    return HomeOwnerDeleteResult(
      deleted: deleted,
      error: deleted || response.body.trim().isEmpty
          ? null
          : response.body.trim(),
    );
  }

  @override
  Future<void> requestContactAccess({
    required String siteId,
    required String reason,
    String? unitId,
  }) async {
    final response = await _client
        .post(
          _client.uri('/api/v1/accountant/contact-access-requests'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'site_id': siteId,
            'reason': reason,
            if (unitId != null && unitId.isNotEmpty) 'unit_id': unitId,
          }),
        )
        .timeout(const Duration(seconds: 6));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'Contact access request failed with status ${response.statusCode}',
      );
    }
  }
}
