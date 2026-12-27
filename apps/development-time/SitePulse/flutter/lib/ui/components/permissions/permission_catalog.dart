import 'package:flutter/material.dart';
import 'package:sitepulse_domain/domain/models/auth_models.dart';

/// Task areas the permissions page groups by, in display order.
enum PermissionGroup {
  platform('Platform yönetimi', Icons.apartment_outlined),
  site('Site ve duyurular', Icons.campaign_outlined),
  people('Kişiler ve daireler', Icons.people_outline),
  payments('Aidat ve ödemeler', Icons.payments_outlined),
  accounting('Muhasebe ve onaylar', Icons.fact_check_outlined),
  security('Güvenlik ve roller', Icons.shield_outlined),
  other('Diğer', Icons.more_horiz);

  final String label;
  final IconData icon;
  const PermissionGroup(this.label, this.icon);
}

/// How one server permission code is shown to the user.
class PermissionInfo {
  final PermissionGroup group;
  final String label;

  /// The server asks for the password again before the action (step-up).
  final bool needsStepUp;

  const PermissionInfo(this.group, this.label, {this.needsStepUp = false});
}

/// Shown for a code this app version does not know, never the code itself.
const unknownPermissionInfo =
    PermissionInfo(PermissionGroup.other, 'Diğer yetki');

/// Every code of the backend `Permission` enum. `permissions_page_test.dart`
/// compares it with `backend/src/models/permissions.rs`.
const permissionCatalog = <String, PermissionInfo>{
  'TENANT_MANAGE':
      PermissionInfo(PermissionGroup.platform, 'Siteleri ve abonelikleri yönetme'),
  'PLATFORM_INTEGRATION_CONFIGURE': PermissionInfo(
    PermissionGroup.platform,
    'Platform banka bağlantısını ayarlama',
    needsStepUp: true,
  ),
  'SUPPORT_ACCESS': PermissionInfo(
    PermissionGroup.platform,
    'Destek erişimi isteme ve onaylama',
    needsStepUp: true,
  ),
  'SITE_MANAGE':
      PermissionInfo(PermissionGroup.site, 'Site, blok, daire ve personel yönetimi'),
  'ANNOUNCEMENT_BROADCAST':
      PermissionInfo(PermissionGroup.site, 'Duyuru ve bildirim gönderme'),
  'GOVERNANCE_MANAGE':
      PermissionInfo(PermissionGroup.site, 'Genel kurul ve karar defterini yönetme'),
  'PORTFOLIO_READ':
      PermissionInfo(PermissionGroup.site, 'Yönetilen siteleri toplu görüntüleme'),
  'PERSON_READ':
      PermissionInfo(PermissionGroup.people, 'Malik ve sakinleri görüntüleme'),
  'PERSON_MANAGE':
      PermissionInfo(PermissionGroup.people, 'Kişi ve iletişim bilgilerini düzenleme'),
  'PERSON_IDENTITY_MANAGE': PermissionInfo(
    PermissionGroup.people,
    'Kişinin giriş e-postasını değiştirme',
    needsStepUp: true,
  ),
  'PERSON_EXPORT': PermissionInfo(
    PermissionGroup.people,
    'Kişi listesini dışa aktarma',
    needsStepUp: true,
  ),
  'OCCUPANCY_MANAGE':
      PermissionInfo(PermissionGroup.people, 'Taşınma ve malik değişikliği kaydetme'),
  'RESIDENT_INVITE_SITE':
      PermissionInfo(PermissionGroup.people, 'Site kayıt bağlantısı oluşturma'),
  'RESIDENT_APPROVE':
      PermissionInfo(PermissionGroup.people, 'Sakin başvurularını onaylama'),
  'UNIT_INVITE_CO_RESIDENT':
      PermissionInfo(PermissionGroup.people, 'Hane üyesi davet etme'),
  'UNIT_MANAGE_HOUSEHOLD':
      PermissionInfo(PermissionGroup.people, 'Hane üyelerini yönetme'),
  'UNIT_READ':
      PermissionInfo(PermissionGroup.payments, 'Daire aidatlarını ve makbuzları görüntüleme'),
  'UNIT_PAY': PermissionInfo(PermissionGroup.payments, 'Aidatı çevrimiçi ödeme'),
  'UNIT_PAYMENT_PROFILE_MANAGE':
      PermissionInfo(PermissionGroup.payments, 'Dairenin ödeyen IBAN ve adlarını yönetme'),
  'LEDGER_MANAGE_ALL':
      PermissionInfo(PermissionGroup.payments, 'Tüm dairelerin borç ve gecikme tazminatını yönetme'),
  'PAYMENT_RECORD_MANUAL':
      PermissionInfo(PermissionGroup.payments, 'Elden veya havale ödemesi kaydetme'),
  'PAYMENT_REVERSE': PermissionInfo(
    PermissionGroup.payments,
    'Ödemeyi geri alma',
    needsStepUp: true,
  ),
  'PAYMENT_REASSIGNMENT_APPROVE': PermissionInfo(
    PermissionGroup.payments,
    'Ödeme aktarımını onaylama',
    needsStepUp: true,
  ),
  'BANK_ACCOUNT_MANAGE': PermissionInfo(
    PermissionGroup.payments,
    'Site banka hesaplarını yönetme',
    needsStepUp: true,
  ),
  'RECONCILIATION_CONFIRM':
      PermissionInfo(PermissionGroup.payments, 'Banka eşleştirmelerini onaylama'),
  'FINANCE_READ':
      PermissionInfo(PermissionGroup.accounting, 'Defter, rapor ve tahsilatları görüntüleme'),
  'FINANCE_EXPORT':
      PermissionInfo(PermissionGroup.accounting, 'Finansal raporları dışa aktarma'),
  'FINANCE_MANAGE':
      PermissionInfo(PermissionGroup.accounting, 'Gider, yevmiye ve icra takibini yönetme'),
  'PERIOD_READ':
      PermissionInfo(PermissionGroup.accounting, 'Aidat dönemlerini görüntüleme'),
  'PERIOD_CLOSE':
      PermissionInfo(PermissionGroup.accounting, 'Ay ve yıl kapanışı yapma'),
  'PERIOD_REVIEW':
      PermissionInfo(PermissionGroup.accounting, 'Kapanan ayları inceleme'),
  'PERIOD_REOPEN_APPROVE':
      PermissionInfo(PermissionGroup.accounting, 'Dönemi yeniden açma isteklerini onaylama'),
  'YEAR_AUDIT_SIGN':
      PermissionInfo(PermissionGroup.accounting, 'Yıllık denetim raporunu imzalama'),
  'ADJUSTMENT_POST':
      PermissionInfo(PermissionGroup.accounting, 'Geçmiş dönem düzeltmesi kaydetme'),
  'ADJUSTMENT_APPROVE':
      PermissionInfo(PermissionGroup.accounting, 'Tazminat affı ve borç silmeyi onaylama'),
  'EXPENSE_APPROVE':
      PermissionInfo(PermissionGroup.accounting, 'Gider faturalarını onaylama'),
  'ROLE_GRANT': PermissionInfo(
    PermissionGroup.security,
    'Kullanıcı rollerini yönetme',
    needsStepUp: true,
  ),
  'AUDIT_LOG_READ':
      PermissionInfo(PermissionGroup.security, 'Denetim kayıtlarını görüntüleme'),
  'AUDIT_LOG_EXPORT': PermissionInfo(
    PermissionGroup.security,
    'Denetim kayıtlarını dışa aktarma',
    needsStepUp: true,
  ),
};

/// Granted [permissions] by group, in display order; empty groups are left out.
Map<PermissionGroup, List<PermissionInfo>> groupPermissions(
  Iterable<PermissionScope> permissions,
) {
  final granted = {
    for (final p in permissions)
      if (p.isGranted) p.code,
  };
  final infos = [
    for (final entry in permissionCatalog.entries)
      if (granted.contains(entry.key)) entry.value,
    // Several unknown codes would only repeat the same words.
    if (granted.any((code) => !permissionCatalog.containsKey(code)))
      unknownPermissionInfo,
  ];
  return {
    for (final group in PermissionGroup.values)
      if (infos.any((i) => i.group == group))
        group: [
          for (final info in infos)
            if (info.group == group) info,
        ],
  };
}

/// One sentence for the profile row: what [role] is for.
String permissionSummaryFor(UserRole role) => switch (role) {
  UserRole.saasAdmin => 'Siteleri ve platform ayarlarını yönetebilirsiniz',
  UserRole.siteManager => 'Siteyi, kişileri ve finansı yönetebilirsiniz',
  UserRole.homeOwner => 'Aidatınızı ödeyebilir, hanenizi yönetebilirsiniz',
  UserRole.homeResident => 'Dairenizin aidatlarını görüp ödeyebilirsiniz',
  UserRole.auditor => 'Defterleri inceleyebilir, giderleri onaylayabilirsiniz',
  UserRole.accountant => 'Dönem kapatabilir, düzeltme kaydedebilirsiniz',
};

/// What [role] cannot do, or null when there is nothing worth saying.
String? permissionLimitFor(UserRole role) => switch (role) {
  UserRole.homeOwner ||
  UserRole.homeResident => 'Diğer dairelerin bilgilerini göremezsiniz.',
  UserRole.auditor => 'Defter kayıtlarını değiştiremezsiniz.',
  UserRole.accountant =>
    'Site ayarlarını ve kişi kayıtlarını değiştiremezsiniz.',
  UserRole.siteManager || UserRole.saasAdmin => null,
};

/// Where the permissions of [session] apply.
String permissionAreaFor(UserSession session) => switch (session.role) {
  UserRole.saasAdmin => 'Tüm platform',
  UserRole.siteManager =>
    session.siteName.isEmpty ? 'Yönettiğiniz site' : session.siteName,
  UserRole.auditor || UserRole.accountant => 'Görevli olduğunuz site',
  UserRole.homeOwner || UserRole.homeResident => session.unitName,
};
