part of 'residents_controller.dart';

/// The type and due a registration leaves on a flat, for the offline simulation:
/// an omitted type keeps the flat's own, as on the server.
({String houseType, Decimal dues}) registrationTerms(
  List<HomeOwnerItem> owners,
  List<HouseTypeTariff> tariffs,
  String block,
  int unitNo,
  String? houseType,
) {
  String blockKey(String value) => value
      .toUpperCase()
      .replaceAll('BLOK', '')
      .replaceAll(RegExp(r'[^A-Z0-9]'), '');
  final existing = owners
      .where((h) => h.unitNo == unitNo && blockKey(h.block) == blockKey(block))
      .firstOrNull;
  final effective = houseType ?? existing?.houseType ?? '2+1';
  final tariff = tariffs
      .where((t) => t.typeName.toLowerCase() == effective.toLowerCase())
      .firstOrNull;
  final kept = houseType == null || houseType == existing?.houseType;
  return (
    houseType: effective,
    dues:
        (kept ? existing?.monthlyDues : null) ??
        tariff?.duesAmount ??
        Decimal.parse('1400.00'),
  );
}

extension ResidentsRegistrationController on ResidentsController {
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
  }) => _repository.updateHomeOwner(
    unitId: unitId,
    siteId: siteId,
    fullName: fullName,
    email: email,
    phone: phone,
    tenantFullName: tenantFullName,
    tenantEmail: tenantEmail,
    tenantPhone: tenantPhone,
    removeTenant: removeTenant,
    houseType: houseType,
    monthlyDues: monthlyDues,
    landShare: landShare,
    isResident: isResident,
  );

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
  }) => _repository.registerHomeOwner(
    siteId: siteId,
    block: block,
    unitNo: unitNo,
    houseType: houseType,
    isResident: isResident,
    role: role,
    owner: owner,
    tenant: tenant,
    members: members,
    ownerName: ownerName,
    email: email,
    phone: phone,
    tenantFullName: tenantFullName,
    tenantEmail: tenantEmail,
    tenantPhone: tenantPhone,
    landShare: landShare,
    monthlyDues: monthlyDues,
  );
}
