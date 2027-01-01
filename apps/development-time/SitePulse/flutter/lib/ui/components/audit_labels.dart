import 'package:intl/intl.dart';
import 'package:sitepulse_domain/domain/models/audit_event.dart';

import 'tr_formats.dart';

/// Every user-facing string of the audit screens lives in this file (Turkish,
/// inline like the neighbouring screens; identifiers and server codes stay English).

/// Readable labels for the event-catalog actions (architecture report 6.5) and
/// the access events the page already knows. Keys are the stable server codes.
const Map<String, String> auditActionLabels = {
  'AUTH_LOGIN_SUCCEEDED': 'Giriş yapıldı',
  'AUTH_LOGIN_FAILED': 'Giriş başarısız',
  'AUTH_SESSION_CREATED': 'Oturum açıldı',
  'AUTH_SESSION_REVOKED': 'Oturum sonlandırıldı',
  'AUTH_PASSWORD_CHANGED': 'Şifre değiştirildi',
  'AUTH_PASSWORD_RESET_BY_ADMIN': 'Şifre yönetici tarafından sıfırlandı',
  'AUTHZ_DENIED': 'Erişim reddedildi',
  'REGISTRATION_APPROVED': 'Kayıt onaylandı',
  'REGISTRATION_REJECTED': 'Kayıt reddedildi',
  'ROLE_GRANTED': 'Rol verildi',
  'ROLE_REVOKED': 'Rol alındı',
  'HOUSEHOLD_MEMBER_ADDED': 'Hane üyesi eklendi',
  'HOUSEHOLD_MEMBER_REMOVED': 'Hane üyesi çıkarıldı',
  'UNIT_OWNERSHIP_TRANSFERRED': 'Birim mülkiyeti devredildi',
  'UNIT_MOVE_IN': 'Taşınma kaydedildi',
  'UNIT_MOVE_OUT': 'Taşınma çıkışı kaydedildi',
  'PAYMENT_RECORDED_MANUAL': 'Ödeme elle kaydedildi',
  'PAYMENT_RECORDED': 'Ödeme kaydedildi',
  'PAYMENT_CREATED': 'Ödeme oluşturuldu',
  'PAYMENT_REVERSED': 'Ödeme geri alındı',
  'LEDGER_TRANSFER': 'Defter transferi',
  'RECONCILIATION_CONFIRMED': 'Banka eşleşmesi onaylandı',
  'BANK_ACCOUNT_CHANGED': 'Banka hesabı değiştirildi',
  'BANK_INTEGRATION_CONFIGURED': 'Banka entegrasyonu yapılandırıldı',
  'SITE_CREATED': 'Site oluşturuldu',
  'SITE_MANAGER_EMAIL_CHANGED': 'Yönetici e-postası değiştirildi',
  'SITE_SUSPENDED': 'Site askıya alındı',
  'SUBSCRIPTION_CHANGED': 'Abonelik değiştirildi',
  'SUPPORT_GRANT_CREATED': 'Destek erişimi verildi',
  'SUPPORT_GRANT_USED': 'Destek erişimi kullanıldı',
  'SUPPORT_GRANT_REVOKED': 'Destek erişimi iptal edildi',
  'AUDIT_LOG_READ': 'Denetim kaydı görüntülendi',
  'AUDIT_LOG_EXPORTED': 'Denetim kaydı dışa aktarıldı',
  'DUES_PERIOD_REVIEWED': 'Aidat dönemi incelendi',
  'DUES_PERIOD_REVIEW_VOTED': 'Aidat dönemi incelemesine oy verildi',
  'DUES_PERIOD_OPENED': 'Aidat dönemi açıldı',
  'DUES_PERIOD_CLOSED': 'Aidat dönemi kapatıldı',
  'DUES_PERIOD_CLOSE_BLOCKED': 'Aidat dönemi kapatma engellendi',
  'DUES_PERIOD_LOCKED': 'Aidat dönemi kilitlendi',
  'DUES_PERIOD_REOPEN_REQUESTED': 'Aidat dönemini yeniden açma istendi',
  'DUES_PERIOD_REOPEN_WITHDRAWN': 'Yeniden açma isteği geri çekildi',
  'DUES_PERIOD_REOPEN_DECIDED': 'Yeniden açma isteği karara bağlandı',
  'DUES_PERIOD_REOPENED': 'Aidat dönemi yeniden açıldı',
  'DUES_DEFAULTED': 'Aidat gecikmeye düştü',
  'FISCAL_YEAR_CLOSING_STARTED': 'Yıl kapanışı başlatıldı',
  'FISCAL_YEAR_AUDITED': 'Mali yıl denetlendi',
  'FISCAL_YEAR_CLOSED': 'Mali yıl kapatıldı',
  'FISCAL_YEAR_LOCKED': 'Mali yıl kilitlendi',
  'FISCAL_YEAR_REJECTED': 'Mali yıl reddedildi',
  'FISCAL_YEAR_ASSEMBLY_REJECTED': 'Mali yıl genel kurulda reddedildi',
  'FISCAL_YEAR_REOPENED': 'Mali yıl yeniden açıldı',
  'AUDIT_BOARD_SETTINGS_UPDATED': 'Denetim kurulu ayarları güncellendi',
  'AUDIT_LOG_EXPORT': 'Denetim kaydı dışa aktarıldı',
  'SITE_MODE_CHANGED': 'Site çalışma biçimi değiştirildi',
  'SUPPORT_GRANT_APPROVED': 'Destek erişimi onaylandı',
  'PERSON_DIRECTORY_EXPORTED': 'Kişi listesi dışa aktarıldı',
  'PERSON_IMPORT_COMMITTED': 'Kişiler içe aktarıldı',
  'PERSON_MERGED': 'Kişi kayıtları birleştirildi',
  'PERSON_NATIONAL_ID_SET': 'Kimlik numarası kaydedildi',
  'PERSON_NATIONAL_ID_CLEARED': 'Kimlik numarası silindi',
  'ACCOUNTANT_AGREEMENT_RECORDED': 'Muhasebeci sözleşmesi kaydedildi',
  'ACCOUNTANT_CONTACT_ACCESS_GRANTED': 'Muhasebeciye iletişim erişimi verildi',
  'ACCOUNTANT_CONTACT_ACCESS_REVOKED': 'Muhasebeci iletişim erişimi kaldırıldı',
  'ACCOUNTANT_SITE_SWITCHED': 'Muhasebeci site değiştirdi',
};

/// Past-tense wording for the `table.OPERATION` secondary actions.
const Map<String, String> auditOperationLabels = {
  'INSERT': 'oluşturuldu',
  'CREATE': 'oluşturuldu',
  'UPDATE': 'güncellendi',
  'DELETE': 'silindi',
};

const String auditActorSystem = 'Sistem';
const String auditActorUnknown = 'Bilinmeyen kullanıcı';
const String auditTimeUnknown = 'Zaman bilinmiyor';
const String auditOutcomePrefix = 'Sonuç';

/// Turkish names for the audited tables; unmapped tables get a neutral word.
const Map<String, String> auditTableLabels = {
  'payment_entries': 'Ödeme kaydı',
  'units': 'Birim',
  'blocks': 'Blok',
  'sites': 'Site',
  'users': 'Kullanıcı',
  'bank_accounts': 'Banka hesabı',
  'dues_period': 'Aidat dönemi',
  'dues_periods': 'Aidat dönemi',
  'dues_liabilities': 'Borç kaydı',
  'payment_receipts': 'Makbuz',
  'site_bank_accounts': 'Banka hesabı',
  'auth_sessions': 'Oturum',
  'persons': 'Kişi',
  'unit_occupancies': 'İkamet kaydı',
  'unit_ownerships': 'Mülkiyet kaydı',
  'registration_requests': 'Kayıt başvurusu',
  'support_grants': 'Destek yetkisi',
};

const String auditTableFallback = 'Kayıt';

/// Turkish words for server role codes and enum values shown in the audit
/// detail; unmapped values keep their raw text.
const Map<String, String> auditEnumLabels = {
  'LOCAL': 'Yerel hesap',
  'GOOGLE': 'Google',
  'AUDITOR': 'Denetçi',
  'ACTIVE': 'Aktif',
  'SUSPENDED': 'Askıya alındı',
  'DELETED': 'Silindi',
  'FINDING_RAISED': 'Bulgu kaydedildi',
  'AWAITING_REVIEW': 'İnceleme bekliyor',
  'REVIEWED': 'İncelendi',
  'FINDING_RESOLVED': 'Bulgu çözüldü',
  'HOME_OWNER': 'Kat maliki',
  'HOME_RESIDENT': 'Ev sakini',
  'SITE_MANAGER': 'Site yöneticisi',
  'SAAS_ADMIN': 'Platform yöneticisi',
  'ACCOUNTANT': 'Muhasebeci',
};

/// Turkish field names for the changed-field rows of the audit detail.
const Map<String, String> auditFieldLabels = {
  'amount': 'Tutar',
  'address': 'Adres',
  'name': 'Ad',
  'full_name': 'Ad soyad',
  'email': 'E-posta',
  'is_active': 'Etkin',
  'auth_provider': 'Giriş yöntemi',
  'must_change_password': 'Şifre değişikliği gerekli',
  'payment_date': 'Tahsilat tarihi',
  'value_date': 'Valör tarihi',
  'created_at': 'Oluşturulma zamanı',
  'updated_at': 'Güncellenme zamanı',
  'description': 'Açıklama',
  'status': 'Durum',
  'review_status': 'İnceleme durumu',
  'role': 'Rol',
  'target_status': 'Hedef durum',
  'comment': 'Yorum',
  'note': 'Not',
  'reason': 'Gerekçe',
  'reviewed_at': 'İnceleme zamanı',
  'voted_at': 'Oy zamanı',
  'votes': 'Oylar',
  'period_key': 'Dönem',
  'snapshot_version': 'Sürüm',
};

/// Turkish words for the financial data access log (action and resource codes).
const Map<String, String> accessActionLabels = {
  'VIEW': 'Görüntüleme',
  'EXPORT': 'Dışa aktarma',
  'BLOCKED': 'Engellendi',
};

const Map<String, String> accessResourceLabels = {
  'ACCOUNT_REPORT': 'Hesap raporu',
  'CLOSING_PACK': 'Kapanış paketi',
  'DEBTOR_EXPORT': 'Borçlu listesi',
  'EVIDENCE_PACK': 'Delil paketi',
  'GENERAL_LEDGER': 'Genel defter',
  'IHTARNAME': 'İhtarname',
  'RECEIPT_PDF': 'Makbuz (PDF)',
  'RENT_CERTIFICATE': 'Kira belgesi',
  'STATEMENT': 'Hesap ekstresi',
  'YEAR_AUDIT_REPORT': 'Yıllık denetim raporu',
  'YEAR_END_PACK': 'Yıl sonu paketi',
  'YEAR_UNIT_STATEMENT': 'Daire yıllık ekstresi',
  'YEAR_UNIT_STATEMENTS': 'Daire yıllık ekstreleri',
};

String accessActionLabel(String code) => accessActionLabels[code] ?? 'İşlem';

String accessResourceLabel(String code) =>
    accessResourceLabels[code] ?? auditTableFallback;

/// A server-resolved actor name, with a safe fallback for old actor references.
String accessActorLabel(String actor) {
  final value = actor.trim();
  if (value == 'system') return auditActorSystem;
  if (value.isEmpty ||
      value.startsWith('user:') ||
      value.contains('@') ||
      RegExp(r'^\d+$').hasMatch(value)) {
    return auditActorUnknown;
  }
  return value;
}

/// Turkish words for the record status and outcome codes of finance lists.
const Map<String, String> recordStatusLabels = {
  'ACCEPTED': 'Kabul edildi',
  'ACTIVE': 'Aktif',
  'APPROVED': 'Onaylandı',
  'CANCELLED': 'İptal edildi',
  'CLOSED': 'Kapalı',
  'DELETED': 'Silindi',
  'EXPIRED': 'Süresi doldu',
  'INACTIVE': 'Pasif',
  'OPEN': 'Açık',
  'PAID': 'Ödendi',
  'PARTIALLY_PAID': 'Kısmen ödendi',
  'PENDING': 'Onay bekliyor',
  'PENDING_APPROVAL': 'Onay bekliyor',
  'REJECTED': 'Reddedildi',
  'REOPENED': 'Yeniden açıldı',
  'REVOKED': 'İptal edildi',
  'SUSPENDED': 'Askıda',
  'WITHDRAWN': 'Geri çekildi',
};

String recordStatusLabel(String code) =>
    recordStatusLabels[code] ?? 'Bilinmiyor';

const Map<String, String> riskTierLabels = {
  'HIGH': 'Yüksek',
  'MEDIUM': 'Orta',
  'LOW': 'Düşük',
};

String riskTierLabel(String tier) => riskTierLabels[tier] ?? 'Bilinmiyor';

/// Which party of a unit owes: finance rows carry OWNER or TENANT.
String debtorLabel(String code) => switch (code) {
  'OWNER' => 'Kat maliki',
  'TENANT' => 'Kiracı',
  _ => 'Bilinmiyor',
};

/// Delivery result of a reminder.
String reminderOutcomeLabel(String code) => switch (code) {
  'SENT' => 'Gönderildi',
  'BLOCKED' => 'Engellendi (KVKK)',
  'FAILED' => 'Gönderilemedi',
  'PENDING' || 'QUEUED' => 'Sırada',
  _ => 'Bilinmiyor',
};

const Map<String, String> yearCheckLabels = {
  'YC1': 'Yılın bütün ayları kapalı olmalı.',
  'YC2': 'Bekleyen yeniden açma isteği olmamalı.',
  'YC3': 'Yıl sonu banka bakiyeleri ekstre ile tutmalı.',
  'YC4': 'Yedek akçe ve proje bakiyeleri defterle tutmalı.',
  'YC5': 'Her inceleme döneminin denetçi incelemesi tamamlanmalı.',
  'YC6': 'Gelecek yılın işletme projesi hazır olmalı.',
};

/// Text of a year-end finding: year checks carry fixed server wording, other
/// findings carry the comment the auditor typed.
String yearFindingLabel(String checkId, String message) =>
    yearCheckLabels[checkId] ??
    (message.trim().isEmpty ? 'Denetim bulgusu' : message);

String auditEnumLabel(String code) =>
    auditEnumLabels[code.trim().toUpperCase()] ?? code;

String auditFieldLabel(String field) => auditFieldLabels[field] ?? 'Diğer alan';

/// Internal identifiers and authentication bookkeeping do not describe a
/// change to the person reading the audit record. Unlabelled fields are also
/// omitted until a safe display label is available.
bool auditFieldVisible(String field) =>
    auditFieldLabels.containsKey(field) &&
    !field.endsWith('_id') &&
    field != 'id' &&
    field != 'auth_version' &&
    field != 'password_hash';

String _tableLabel(String table) =>
    auditTableLabels[table.trim().toLowerCase()] ?? auditTableFallback;

/// Human label for an action code; unknown codes get a readable fallback.
String auditActionLabel(String action) {
  final code = action.trim();
  if (code.isEmpty) return 'Bilinmeyen işlem';
  final known = auditActionLabels[code.toUpperCase()];
  if (known != null) return known;
  final dot = code.indexOf('.');
  if (dot > 0 && dot < code.length - 1) {
    final table = _tableLabel(code.substring(0, dot));
    final op = code.substring(dot + 1).toUpperCase();
    final verb = auditOperationLabels[op];
    if (verb != null) return '$table $verb';
  }
  return 'Bilinmeyen işlem';
}

/// Label for a full event: a `table.UPDATE` that sets a site status to DELETED
/// reads as a deletion, not a generic update.
String auditEventActionLabel(AuditEvent event) {
  final isSiteUpdate = event.action.trim().toLowerCase() == 'sites.update';
  if (isSiteUpdate) {
    final deleted = auditFieldChanges(event.changes).any(
      (c) =>
          c.field == 'status' &&
          c.after is String &&
          (c.after as String).trim().toUpperCase() == 'DELETED',
    );
    if (deleted) return 'Site silindi';
  }
  return _periodReviewActionLabel(event) ?? auditActionLabel(event.action);
}

/// Names a month review by what it set, so a raised finding never reads like an
/// approval (#1740). Null for other events and unknown statuses.
String? _periodReviewActionLabel(AuditEvent event) {
  final (field, titles) = switch (event.action.trim().toUpperCase()) {
    'DUES_PERIOD_REVIEWED' => (
      'review_status',
      const {
        'REVIEWED': 'Dönem incelendi',
        'FINDING_RAISED': 'Bulgu bildirildi',
        'FINDING_RESOLVED': 'Bulgu çözüldü',
      },
    ),
    'DUES_PERIOD_REVIEW_VOTED' => (
      'target_status',
      const {
        'REVIEWED': 'Dönem incelemesine oy verildi',
        'FINDING_RAISED': 'Bulgu bildirimine oy verildi',
        'FINDING_RESOLVED': 'Bulgu çözümüne oy verildi',
      },
    ),
    _ => ('', const <String, String>{}),
  };
  final status = event.changes[field];
  return status is String ? titles[status.trim().toUpperCase()] : null;
}

/// Readable relative time for recent events, absolute date and time otherwise.
String auditTimeLabel(DateTime? at, {DateTime? now}) {
  if (at == null) return auditTimeUnknown;
  final reference = (now ?? DateTime.now()).toUtc();
  final diff = reference.difference(at.toUtc());
  if (diff.isNegative || diff < const Duration(minutes: 1)) return 'Az önce';
  if (diff < const Duration(hours: 1)) return '${diff.inMinutes} dk önce';
  if (diff < const Duration(hours: 24)) return '${diff.inHours} sa önce';
  return DateFormat('dd.MM.yyyy HH:mm').format(at.toLocal());
}

/// The date and clock time of an audit record, with the relative time beside a
/// recent one, so the event can be placed and quoted (#1750).
String auditTimestampLabel(DateTime? at, {DateTime? now}) {
  if (at == null) return auditTimeUnknown;
  final absolute = DateFormat('dd.MM.yyyy HH:mm').format(at.toLocal());
  final relative = auditTimeLabel(at, now: now);
  return relative == absolute ? absolute : '$absolute · $relative';
}

/// Server-resolved actor name; never a raw id or email.
String auditActorLabel(AuditEvent event) {
  final name = event.actorName?.trim();
  if (name != null && name.isNotEmpty) return name;
  if (event.actorKind.toUpperCase() == 'SERVICE') return auditActorSystem;
  return auditActorUnknown;
}

/// The page behind a refused request's route, so a denial says what was
/// refused; the path itself is never shown.
String? _deniedPageLabel(String route) {
  for (final (segment, label) in const [
    ('/audit', 'Denetim kayıtları'),
    ('/fiscal-years', 'Mali yıl'),
    ('/dues', 'Aidat'),
    ('/capital', 'Demirbaş projeleri'),
    ('/bank', 'Banka işlemleri'),
    ('/finance', 'Finans'),
    ('/accounting', 'Finans'),
    ('/payments', 'Ödemeler'),
    ('/residents', 'Sakinler ve daireler'),
    ('/persons', 'Kişiler'),
    ('/users', 'Kullanıcılar'),
    ('/site-admin', 'Site yönetimi'),
    ('/sites', 'Siteler'),
  ]) {
    if (route.contains(segment)) return label;
  }
  return null;
}

/// The record as the user knows it: type and server-resolved name. Internal
/// ids and request paths are never shown; null when nothing readable is left.
String? auditResourceLabel(AuditEvent event) {
  if (event.resourceType.isEmpty) return null;
  if (event.resourceType == 'http_request') {
    return _deniedPageLabel(event.resourceId ?? '');
  }
  final type = auditTableLabels[event.resourceType.trim().toLowerCase()];
  final name = event.resourceName;
  if (name != null) {
    return '${type ?? auditTableFallback}: ${trMonthLabel(name)}';
  }
  return type;
}

/// The site name of a site-scoped event, marked when the site was deleted;
/// null otherwise. Internal ids are not shown.
String? auditSiteLabel(AuditEvent event) {
  if (event.siteId == null) return null;
  final name = event.siteName ?? 'Site';
  return event.siteDeleted ? '$name (silinmiş)' : name;
}

/// Outcome wording; unknown server values keep their raw text.
String auditOutcomeLabel(AuditEvent event) => switch (event.outcome) {
  AuditOutcome.success => 'Başarılı',
  AuditOutcome.denied => 'Reddedildi',
  AuditOutcome.failure => 'Başarısız',
  AuditOutcome.unknown => event.rawOutcome ?? 'Bilinmiyor',
};

const String auditSupportGrantBadge = 'Destek erişimi';
const String auditDetailTitle = 'Olay ayrıntıları';
const String auditDetailChangesHeading = 'Değişiklikler';
const String auditDetailNoChanges =
    'Bu olay için alan değişikliği kaydedilmedi.';
const String auditDetailBefore = 'Önce';
const String auditDetailAfter = 'Sonra';
const String auditDetailEmptyValue = 'boş';
const String auditDetailRoleLabel = 'Rol';
const String auditDetailSupportGrantLabel = 'Destek yetkisi';
const String auditDetailRequestIdLabel = 'İstek kimliği';
const String auditDetailRequestIdNone = 'Kaydedilmedi';
const String auditDetailCopyRequestId = 'İstek kimliğini kopyala';
const String auditDetailRequestIdCopied = 'İstek kimliği kopyalandı';
const String auditDetailCopyFailed =
    'Kopyalanamadı. Metni seçip elle kopyalayın.';
const String auditDetailTimeLabel = 'Zaman';
const String auditDetailActorLabel = 'Kullanıcı';
const String auditDetailResourceLabel = 'Kaynak';
const String auditDetailSiteLabel = 'Site';
const String auditDetailOutcomeLabel = 'Sonuç';

/// One field-level change. [hasBefore] is false when the server only sent a
/// single value, so the sheet shows it as the new value without a "before".
class AuditFieldChange {
  final String field;
  final Object? before;
  final Object? after;
  final bool hasBefore;
  const AuditFieldChange(
    this.field,
    this.before,
    this.after, {
    this.hasBefore = true,
  });
}

const _beforeKeys = ['before', 'old', 'from', 'previous'];
const _afterKeys = ['after', 'new', 'to', 'current'];

String? _firstKey(Map<dynamic, dynamic> m, List<String> keys) {
  for (final k in keys) {
    if (m.containsKey(k)) return k;
  }
  return null;
}

/// Turns the free-form `changes` object into field rows. Tolerates
/// `{field: {before, after}}`, top-level `{before: {...}, after: {...}}` and
/// plain `{field: value}`; a non-map input yields no rows.
List<AuditFieldChange> auditFieldChanges(Object? changes) {
  if (changes is! Map || changes.isEmpty) return const [];
  final bKey = _firstKey(changes, _beforeKeys);
  final aKey = _firstKey(changes, _afterKeys);
  if (bKey != null &&
      aKey != null &&
      changes[bKey] is Map &&
      changes[aKey] is Map) {
    final before = changes[bKey] as Map;
    final after = changes[aKey] as Map;
    final fields = <String>{
      ...before.keys.map((k) => '$k'),
      ...after.keys.map((k) => '$k'),
    };
    return [for (final f in fields) AuditFieldChange(f, before[f], after[f])];
  }
  final rows = <AuditFieldChange>[];
  changes.forEach((key, value) {
    if (value is Map) {
      final b = _firstKey(value, _beforeKeys);
      final a = _firstKey(value, _afterKeys);
      // Only a diff when every key is a before/after key, so a nested object
      // that merely contains e.g. `current` stays a plain value.
      final onlyDiffKeys = value.keys.every(
        (k) => _beforeKeys.contains(k) || _afterKeys.contains(k),
      );
      if ((b != null || a != null) && onlyDiffKeys) {
        rows.add(
          AuditFieldChange(
            '$key',
            b == null ? null : value[b],
            a == null ? null : value[a],
          ),
        );
        return;
      }
    }
    rows.add(AuditFieldChange('$key', null, value, hasBefore: false));
  });
  return rows;
}

/// Fields whose values are server enum codes; other values are free text.
const Set<String> _auditEnumFields = {
  'status',
  'review_status',
  'target_status',
  'role',
  'auth_provider',
};

final RegExp _isoTimestamp = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}');
final RegExp _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Display text for a changed value. Structured values, including non-sensitive
/// ones, are hidden except for the count of votes.
String auditValueText(Object? value, {String? field}) {
  if (value == null) return auditDetailEmptyValue;
  if (field != null && !auditFieldLabels.containsKey(field)) {
    return 'Gizlendi';
  }
  if (value is bool) return value ? 'Evet' : 'Hayır';
  if (value is String) {
    if (value == '(redacted)' || value == '[REDACTED]') return 'Gizlendi';
    if (value.isEmpty) return auditDetailEmptyValue;
    if (_auditEnumFields.contains(field)) {
      final code = value.trim().toUpperCase();
      return auditEnumLabels[code] ?? recordStatusLabels[code] ?? 'Bilinmiyor';
    }
    if (field == 'period_key') return trMonthLabel(value);
    if (_isoDate.hasMatch(value)) return trDay(value);
    final at = _isoTimestamp.hasMatch(value) ? DateTime.tryParse(value) : null;
    if (at != null) return DateFormat('dd.MM.yyyy HH:mm').format(at.toLocal());
    return value;
  }
  if (field == 'votes' && value is List) return '${value.length} oy';
  if (value is Map || value is List) return 'Gizlendi';
  return '$value';
}
