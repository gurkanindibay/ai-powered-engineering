import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/components/dues/dues_accrual_dialog.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

FlatPaymentStatus _flat(int unitNo, {bool hasOwner = false, String name = ''}) =>
    FlatPaymentStatus(
      id: '$unitNo',
      block: 'B',
      unitNo: unitNo,
      residentName: name,
      hasOwner: hasOwner,
      amountDue: Decimal.zero,
      daysOverdue: 0,
      isPaid: true,
    );

void main() {
  test('the accrual dialog names only the flats with nobody to bill', () {
    final warning = accrualOwnerlessWarning([
      _flat(1, hasOwner: true),
      _flat(2, name: 'Tenant'),
      _flat(3),
    ]);

    expect(warning, startsWith('1 dairede'));
    expect(warning, contains('3'));
    expect(accrualOwnerlessWarning([_flat(1, hasOwner: true)]), isNull);

    final prorated = accrualOwnerlessWarning([
      _flat(2, name: 'Tenant'),
    ], prorationEnabled: true);
    expect(prorated, startsWith('1 dairede kayıtlı malik yok'));
  });
}
