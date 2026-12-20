@Tags(['ui', 'core'])
library;

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse/ui/dashboard/dashboard_session_helpers.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';

HomeOwnerItem _owner(String id, String email, {String? tenantEmail}) =>
    HomeOwnerItem(
      unitId: id,
      siteId: 's1',
      block: 'A',
      unitNo: 1,
      floor: 1,
      ownerFullName: 'Owner $id',
      email: email,
      phone: '5550000001',
      landShare: '10',
      monthlyDues: Decimal.parse('1000.00'),
      isResident: true,
      mustChangePassword: false,
      createdAt: DateTime(2026, 1, 1),
      tenantEmail: tenantEmail,
    );

TenantSiteItem _site(String id, String adminEmail) => TenantSiteItem(
      id: id,
      name: 'Site $id',
      city: 'Istanbul',
      address: 'Addr',
      status: 'ACTIVE',
      planType: 'STANDARD',
      totalUnits: 10,
      monthlyCollectionVolume: Decimal.zero,
      adminName: 'Admin',
      adminEmail: adminEmail,
      adminPhone: '5550000002',
    );

FlatPaymentStatus _flat(
  String id, {
  required String due,
  String billed = '0',
  String collected = '0',
  String advance = '0',
  required bool paid,
}) =>
    FlatPaymentStatus(
      id: id,
      block: 'A',
      unitNo: 1,
      residentName: 'R$id',
      amountDue: Decimal.parse(due),
      billedAmount: Decimal.parse(billed),
      collectedAmount: Decimal.parse(collected),
      advanceBalance: Decimal.parse(advance),
      daysOverdue: paid ? 0 : 3,
      isPaid: paid,
    );

void main() {
  group('inferRoleFromEmail', () {
    const cases = <String, UserRole>{
      'admin@x.com': UserRole.saasAdmin,
      'yonetim@x.com': UserRole.siteManager,
      'yonetici@x.com': UserRole.siteManager,
      'manager@x.com': UserRole.siteManager,
      'mehmet@x.com': UserRole.siteManager,
      'sakin@x.com': UserRole.homeResident,
      'zeynep@x.com': UserRole.homeResident,
      'someone@x.com': UserRole.homeOwner,
      // Substring order: admin wins over manager, manager over resident.
      'admin.manager@x.com': UserRole.saasAdmin,
      'manager.sakin@x.com': UserRole.siteManager,
    };
    cases.forEach((email, role) {
      test('$email -> $role', () => expect(inferRoleFromEmail(email), role));
    });
  });

  group('summarizeFlats', () {
    test('empty list yields zero summary', () {
      final s = summarizeFlats(const []);
      expect(s.totalExpected, Decimal.zero);
      expect(s.totalUnitsCount, 0);
      expect(s.paidUnitsCount, 0);
      expect(s.overdueUnitsCount, 0);
    });

    test('sums paid, overdue and zero-billed units with Decimal precision', () {
      final s = summarizeFlats([
        _flat('1', due: '0', billed: '1817.50', collected: '1817.50', paid: true),
        _flat('2',
            due: '600.10',
            billed: '1000.20',
            collected: '400.10',
            advance: '5.05',
            paid: false),
        // Zero-billed units are counted in the total only.
        _flat('3', due: '50', paid: true),
        _flat('4', due: '70', advance: '0.01', paid: false),
      ]);
      expect(s.totalExpected, Decimal.parse('2817.70'));
      expect(s.totalCollected, Decimal.parse('2217.60'));
      expect(s.totalOverdueWithInterest, Decimal.parse('600.10'));
      expect(s.totalAdvanceBalance, Decimal.parse('5.06'));
      expect(s.paidUnitsCount, 1);
      expect(s.overdueUnitsCount, 1);
      expect(s.totalUnitsCount, 4);
    });
  });

  group('findSiteByAdminEmail', () {
    final sites = [_site('a', 'One@X.com'), _site('b', 'one@x.com')];

    test('matches case-insensitively and the first match wins', () {
      expect(findSiteByAdminEmail(sites, 'ONE@x.COM')?.id, 'a');
    });

    test('returns null when nothing matches', () {
      expect(findSiteByAdminEmail(sites, 'none@x.com'), isNull);
      expect(findSiteByAdminEmail(const [], 'one@x.com'), isNull);
    });
  });

  group('findHomeOwnerByEmail', () {
    final owners = [
      _owner('u1', 'Owner@X.com'),
      _owner('u2', 'other@x.com', tenantEmail: 'Tenant@X.com'),
      _owner('u3', 'owner@x.com'),
    ];

    test('matches owner email case-insensitively, first match wins', () {
      expect(findHomeOwnerByEmail(owners, 'OWNER@x.com')?.unitId, 'u1');
    });

    test('matches tenant email and tolerates null tenantEmail', () {
      expect(findHomeOwnerByEmail(owners, 'tenant@x.com')?.unitId, 'u2');
      expect(findHomeOwnerByEmail(owners, 'missing@x.com'), isNull);
    });
  });

  group('isInvalidCredentialsBody', () {
    const cases = <String, bool>{
      '{"error":"Invalid email or password"}': true,
      'kullanıcı adı veya şifre hatalı': true,
      'Service unavailable': false,
      '': false,
    };
    cases.forEach((body, expected) {
      test('"$body" -> $expected',
          () => expect(isInvalidCredentialsBody(body), expected));
    });
  });

  group('isStepUpRequired', () {
    test('true for STEP_UP_REQUIRED api exception', () {
      expect(
        isStepUpRequired(() => throw const ApiException(
            message: 'x', statusCode: 403, code: 'STEP_UP_REQUIRED')),
        isTrue,
      );
    });

    test('false for other api exception codes', () {
      expect(
        isStepUpRequired(() => throw const ApiException(
            message: 'x', statusCode: 403, code: 'FORBIDDEN')),
        isFalse,
      );
    });

    test('false when decode succeeds', () {
      expect(isStepUpRequired(() {}), isFalse);
    });

    test('false when decode throws an unrelated error', () {
      expect(isStepUpRequired(() => throw StateError('boom')), isFalse);
    });
  });
}
