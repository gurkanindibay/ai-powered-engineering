import 'package:sitepulse_domain/domain/models/auth_models.dart';

/// What the role panel lists for the signed-in [role].
List<PermissionScope> permissionScopesFor(UserRole role) {
  switch (role) {
    case UserRole.saasAdmin:
      return const [
        PermissionScope(
          code: 'TENANT_MANAGE',
          title: 'Site & Abonelik Yönetimi',
          isGranted: true,
          isolationNote: 'Platform geneli tüm kiracılar',
        ),
        PermissionScope(
          code: 'SITE_MANAGE',
          title: 'Site Altyapı Denetimi',
          isGranted: true,
          isolationNote: 'Tüm siteleri yapılandırma',
        ),
        PermissionScope(
          code: 'ANNOUNCEMENT_BROADCAST',
          title: 'Global Duyuru',
          isGranted: true,
          isolationNote: 'Tüm platform duyuruları',
        ),
        PermissionScope(
          code: 'AUDIT_LOG_READ',
          title: 'Erişim Kaydı',
          isGranted: true,
          isolationNote: 'Platform geneli denetim kayıtları',
        ),
      ];
    case UserRole.siteManager:
      return const [
        PermissionScope(
          code: 'SITE_MANAGE',
          title: 'Site Yönetimi',
          isGranted: true,
          isolationNote: 'Blok, daire ve personel yönetimi',
        ),
        PermissionScope(
          code: 'RESIDENT_INVITE_SITE',
          title: 'Site Kayıt Linki Üretme',
          isGranted: true,
          isolationNote: 'Site geneli self-registration',
        ),
        PermissionScope(
          code: 'RESIDENT_APPROVE',
          title: 'Sakin Başvuru Onayı',
          isGranted: true,
          isolationNote: 'Onay kuyruğu ve şifre üretimi',
        ),
        PermissionScope(
          code: 'LEDGER_MANAGE_ALL',
          title: 'Aidat & Finans Yönetimi',
          isGranted: true,
          isolationNote: 'Tüm dairelerin borç ve faiz takibi',
        ),
        PermissionScope(
          code: 'ANNOUNCEMENT_BROADCAST',
          title: 'Site Geneli Duyuru',
          isGranted: true,
          isolationNote: 'Tüm dairelere SMS/bildirim',
        ),
        PermissionScope(
          code: 'AUDIT_LOG_READ',
          title: 'Erişim Kaydı',
          isGranted: true,
          isolationNote: 'Site kapsamındaki denetim kayıtları',
        ),
        PermissionScope(
          code: 'PERSON_READ',
          title: 'Kişi Dizini Görüntüleme',
          isGranted: true,
          isolationNote: 'Site kişi kayıtlarını görüntüleme',
        ),
        PermissionScope(
          code: 'PERSON_MANAGE',
          title: 'Kişi ve Giriş Hesabı Yönetimi',
          isGranted: true,
          isolationNote: 'Kişi düzenleme, giriş hesabı açma ve kaldırma',
        ),
      ];
    case UserRole.homeOwner:
      return const [
        PermissionScope(
          code: 'UNIT_READ',
          title: 'Daire Aidat & Makbuz Görüntüleme',
          isGranted: true,
          isolationNote: 'Sadece yetkili bağımsız bölüm',
        ),
        PermissionScope(
          code: 'UNIT_PAY',
          title: 'Online Aidat Ödeme (Kredi Kartı)',
          isGranted: true,
          isolationNote: 'Sadece yetkili bağımsız bölüm',
        ),
        PermissionScope(
          code: 'UNIT_INVITE_CO_RESIDENT',
          title: 'Hane Sakini Davet Linki Üretme',
          isGranted: true,
          isolationNote: 'Sadece yetkili bağımsız bölüm',
        ),
        PermissionScope(
          code: 'UNIT_MANAGE_HOUSEHOLD',
          title: 'Hane Sakinlerini Listeleme/Ekleme',
          isGranted: true,
          isolationNote: 'Sadece yetkili bağımsız bölüm',
        ),
        PermissionScope(
          code: 'LEDGER_MANAGE_ALL',
          title: 'Site Finansını Yönetme',
          isGranted: false,
          isolationNote: 'Engelli: Kat malikleri diğer daireleri göremez',
        ),
      ];
    case UserRole.homeResident:
      return const [
        PermissionScope(
          code: 'UNIT_READ',
          title: 'Daire Aidat & Makbuz Görüntüleme',
          isGranted: true,
          isolationNote: 'Sadece yetkili bağımsız bölüm',
        ),
        PermissionScope(
          code: 'UNIT_PAY',
          title: 'Online Aidat Ödeme',
          isGranted: true,
          isolationNote: 'Sadece yetkili bağımsız bölüm',
        ),
        PermissionScope(
          code: 'UNIT_INVITE_CO_RESIDENT',
          title: 'Hane Sakini Davet Linki Üretme',
          isGranted: true,
          isolationNote: 'Sadece yetkili bağımsız bölüm',
        ),
        PermissionScope(
          code: 'UNIT_MANAGE_HOUSEHOLD',
          title: 'Hane Sakinlerini Listeleme/Ekleme',
          isGranted: true,
          isolationNote: 'Sadece yetkili bağımsız bölüm',
        ),
        PermissionScope(
          code: 'LEDGER_MANAGE_ALL',
          title: 'Site Finansını Yönetme',
          isGranted: false,
          isolationNote: 'Engelli: Site yönetimi yetkisi yok',
        ),
      ];
    case UserRole.auditor:
      return const [
        PermissionScope(
          code: 'FINANCE_READ',
          title: 'Defter, Rapor ve Tahsilat Görüntüleme',
          isGranted: true,
          isolationNote: 'Yalnızca kendi sitesi, salt okunur',
        ),
        PermissionScope(
          code: 'EXPENSE_APPROVE',
          title: 'Limit Üstü Gider Onayı',
          isGranted: true,
          isolationNote: 'Kaydeden kişiden farklı onaycı',
        ),
        PermissionScope(
          code: 'AUDIT_LOG_READ',
          title: 'Erişim Kaydı',
          isGranted: true,
          isolationNote: 'Finansal veri erişimleri',
        ),
        PermissionScope(
          code: 'LEDGER_MANAGE_ALL',
          title: 'Site Finansını Yönetme',
          isGranted: false,
          isolationNote: 'Engelli: Denetçi değişiklik yapmaz',
        ),
      ];
    case UserRole.accountant:
      return const [
        PermissionScope(
          code: 'PERIOD_CLOSE',
          title: 'Ay ve Yıl Kapanışı',
          isGranted: true,
          isolationNote: 'Yalnızca atandığı siteler',
        ),
        PermissionScope(
          code: 'FINANCE_READ',
          title: 'Finans Görüntüleme',
          isGranted: true,
          isolationNote: 'Sakin iletişim bilgileri gizli',
        ),
        PermissionScope(
          code: 'LEDGER_MANAGE_ALL',
          title: 'Site Altyapısını Yönetme',
          isGranted: false,
          isolationNote: 'Engelli: Site ayarları yöneticidedir',
        ),
      ];
  }
}
