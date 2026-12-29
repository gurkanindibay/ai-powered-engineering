/// A flat the resident has left but still has their own payment history on.
class PastUnit {
  const PastUnit({required this.unitId, required this.unitLabel});

  final String unitId;
  final String unitLabel;

  factory PastUnit.fromJson(Map<String, dynamic> json) => PastUnit(
    unitId: json['unit_id']?.toString() ?? '',
    unitLabel: json['unit_label']?.toString() ?? '',
  );
}

abstract interface class PastUnitRepository {
  Future<List<PastUnit>> pastUnits();
}
