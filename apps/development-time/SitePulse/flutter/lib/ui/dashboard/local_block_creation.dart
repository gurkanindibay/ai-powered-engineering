part of 'dashboard_controller.dart';

/// Offline simulation of the structure commands for widget tests.
void _addBlockWithUnitsLocally({
  required List<String> blocks,
  required List<HouseTypeTariff> houseTypes,
  required List<HomeOwnerItem> homeOwners,
  required String siteId,
  required String blockName,
  required int startUnit,
  required int unitCount,
  required String? houseType,
  required Decimal? monthlyDues,
  required bool createTariff,
}) {
  final existingBlockIdx = blocks.indexWhere(
    (b) => b.toLowerCase() == blockName.toLowerCase(),
  );
  if (existingBlockIdx == -1) {
    blocks.add(blockName);
  }
  if (createTariff && monthlyDues != null && houseType != null) {
    houseTypes.add(
      HouseTypeTariff(
        id: '${houseTypes.length + 1}',
        siteId: siteId,
        typeName: houseType,
        duesAmount: monthlyDues,
        description: 'Blok oluşturulurken tanımlandı',
      ),
    );
  }
  final existingKeys = {
    for (final unit in homeOwners)
      '${unit.block.toLowerCase().trim()}-${unit.unitNo}',
  };
  for (var offset = 0; offset < unitCount; offset++) {
    final unitNo = startUnit + offset;
    if (!existingKeys.add('${blockName.toLowerCase()}-$unitNo')) {
      continue;
    }
    homeOwners.add(
      HomeOwnerItem(
        unitId: 'local-${blockName.toLowerCase()}-$unitNo',
        siteId: siteId,
        block: blockName,
        unitNo: unitNo,
        floor: ((unitNo - 1) ~/ 4) + 1,
        ownerFullName: '',
        email: '',
        phone: '',
        landShare: '1',
        monthlyDues: monthlyDues ?? Decimal.zero,
        houseType: houseType,
        isResident: false,
        mustChangePassword: false,
        createdAt: DateTime.now(),
        occupancyStatus: 'VACANT',
      ),
    );
  }
}
