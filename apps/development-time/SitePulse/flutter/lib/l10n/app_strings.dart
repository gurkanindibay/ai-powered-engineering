/// Shared UI strings, Turkish (the default and today the only locale).
///
/// Repeated words live here once so a wording change is one edit and a second
/// locale can be added by moving this class to ARB files
/// (`flutter gen-l10n`) without touching every screen. Screen-specific copy
/// still lives with its screen.
import 'auth_strings.dart';
import '../ui/components/tr_formats.dart';

import 'package:sitepulse/l10n/handoff_strings.dart';
import 'package:sitepulse/l10n/opening_refusals.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/errors/period_refusal_catalogue.dart';

import 'email_refusal.dart';
import 'english_detection.dart';
import 'backend_error_code_messages.dart';
import 'backend_prefix_messages.dart';

class AppStrings {
  const AppStrings._();

  static String rateLimitMessage(String? retryAfter) =>
      AuthStrings.rateLimitWait(retryAfter) ?? AuthStrings.rateLimitGeneric;

  static const closingChecks = 'Kapanış kontrolleri';
  static const checksLoadFailed = 'Kontroller yüklenemedi.';
  static const retryAction = 'Tekrar dene';
  static const managePeriods = 'Dönemleri yönet';
  static const unassigned = 'Atanmamış';
  static const managerNameHint = 'Yönetici adı soyadı girin';
  static const emailHint = 'ornek@alanadi.com';
  static const phoneHint = '05XX XXX XX XX';
  static const String soleManagerStepUpReason =
      'Tek yönetici onayı için şifrenizi doğrulayın.';

  // Two collection rates can show for one month, so each label names its basis.
  static String principalCollectedRate(String rate) =>
      '$rate Anapara Tahsil Edildi';
  static String principalTotal(String amount) =>
      '/ $amount Toplam anapara (kayıtlı zam hariç)';
  static const String periodCollectedRate = '% tahsil (kayıtlı zam dahil)';
  static const String allPeriodsCollectedRate =
      'Genel % tahsil (kayıtlı zam dahil)';

  // The card counts this period only; the filter chips also weigh older debt
  // and due dates, so the card labels say which period they mean.
  static const String periodPaidUnits = 'Bu Dönemi Ödeyen';
  static const String periodUnpaidUnits = 'Bu Dönemi Ödemeyen';
  static const String overdueUnitsAllPeriods = 'Geciken (eski dahil)';

  static final RegExp _ownAdvanceMessagePattern = RegExp(
    r'^you can only move your own \((.+)\) advance$',
    caseSensitive: false,
  );

  static const registrationIncompleteLink =
      'Davet bağlantısı eksik veya hatalı. Site yöneticinizden ya da ev sahibinizden yeni bir davet bağlantısı isteyin.';
  static const googleAccountNotRegistered =
      'Bu Google hesabının e-posta adresiyle kayıtlı bir hesap yok. Kayıt olmak için site yöneticinizden veya ev sahibinizden davet bağlantısı isteyin.';
  static const registrationNetworkError =
      'Sunucuya ulaşılamadı. Bağlantınızı kontrol edip tekrar deneyin.';
  static const registrationInvalidUnitLink =
      'Bu daire davet bağlantısı geçersiz, kullanılmış veya süresi dolmuş. Ev sahibinizden yeni bir davet bağlantısı isteyin.';
  static const registrationInvalidSiteLink =
      'Bu davet bağlantısı geçersiz, kullanılmış veya süresi dolmuş. Site yöneticinizden yeni bir davet bağlantısı isteyin.';
  static const responsibilityTransferAwaitingApproval =
      'Sorumluluk devri ikinci yetkili onayına gönderildi.';
  static const registrationPending =
      'Bu daire için başvurunuz zaten onay bekliyor.';
  static const registrationConflict =
      'Bu e-posta adresi ile zaten kayıtlı bir hesap bulunuyor. Giriş ekranından oturum açabilirsiniz.';
  static const registrationNoActiveHousehold =
      'Bu dairede aktif bir hane bulunmuyor. Site yöneticinizle iletişime geçin.';
  static const registrationFailure =
      'Kayıt gönderilemedi. Bilgilerinizi kontrol edip tekrar deneyin.';
  static const reminderAlreadySentToday =
      'Bugün zaten hatırlatma gönderildi; yeni mesaj gönderilmedi.';
  static const registrationRejected = 'Başvuru reddedildi.';
  static const submittedJustNow = 'Az önce';
  static String submittedMinutesAgo(int minutes) => '$minutes dk önce';
  static String submittedHoursAgo(int hours) => '$hours saat önce';
  static String submittedDaysAgo(int days) => '$days gün önce';
  static String inviteShareText(String siteName, String expiry, String url) {
    final site = siteName.isEmpty ? '' : '$siteName için ';
    final validity = expiry.isEmpty ? '' : ' ($expiry)';
    return '${site}SitePulse davet bağlantınız$validity: $url';
  }

  static const registrationOwner = 'Kat Maliki (Ev Sahibi)';
  static const registrationResident = 'Ev Sakini / Kiracı';
  static const registrationPasswordSharingNotice =
      'Geçici şifre SMS veya e-posta ile gönderilmedi. '
      'Şifreyi kopyalayıp başvuru sahibiyle paylaşın.';
  static const registrationCopyPassword = 'Şifreyi Kopyala';
  static const registrationPasswordCopied = 'Geçici şifre kopyalandı.';

  static const platformAdmin = 'Platform Yöneticisi';
  static const platformAdministration = 'Platform Yönetimi';
  static const enterPlatformPanel = 'Platform Paneline Gir';
  static const cancel = 'Vazgeç';
  static const close = 'Kapat';
  static const receiptDownloadPdf = 'PDF İndir';
  static const receiptApproved = 'ONAYLANDI';
  static const receiptHeading = 'TAHSİLAT MAKBUZU';
  static const advanceOffsetHeading = 'AVANS MAHSUP BELGESİ';
  static const advanceOffsetNote =
      'Bu belge yeni bir para girişi değildir; tutar avans bakiyesinden '
      'karşılanmıştır.';
  static const receiptRowAdvanceOwner = 'Avans sahibi:';
  static const receiptAllocationHeading = 'Aidat Tahsisatı';
  static const receiptUnavailable =
      'Resmi makbuz bilgileri şu anda alınamıyor.';
  static const receiptVerificationFooter =
      'Bu makbuz SitePulse elektronik aidat yönetim sistemi tarafından doğrulanmıştır.';
  static const receiptExpenseCapital = 'Demirbaş aidatı';
  static const receiptExpenseOperational = 'İşletme aidatı';
  static const receiptExpenseDefault = 'Aidat';
  static const receiptPageTitle = 'Ödeme Makbuzu Detayı';
  static const receiptPageSubtitle = 'Resmi Dijital Tahsilat Belgesi';
  static const receiptRowTaxId = 'Site Vergi No:';
  static const receiptRowNumber = 'İşlem / Makbuz No:';
  static const receiptRowPayer = 'Ödeyen:';
  static const receiptRowAmount = 'Tutar:';
  static const receiptAllocatedToDebts = 'Borçlara mahsup';
  static const receiptAllocatedToAdvance = 'Avans bakiyesine aktarılan';
  static const receiptRowTransaction = 'İşlem:';
  static const receiptRowDate = 'İşlem Tarihi:';
  static const receiptRowSiteUnit = 'Site & Daire:';
  static const receiptRowDescription = 'Açıklama:';
  static const save = 'Kaydet';
  static const delete = 'Sil';
  static const ok = 'Tamam';
  static const back = 'Geri Dön';
  static const copy = 'Kopyala';
  static const logout = 'Çıkış Yap';
  static const loading = 'Yükleniyor';
  static const offlineBanner = 'Çevrimdışısınız';
  static const noBankAccountTitle = 'Banka Hesabı Tanımlanmadı';
  static const noBankAccountMessage =
      'Bu site için henüz aktif bir banka hesabı tanımlanmamış. Ekstre yüklemek ve sanal IBAN ile eşleştirme yapmak için bir banka hesabı ekleyin.';
  static const addBankAccount = 'Banka Hesabı Ekle';

  // Joint liability (KMK 22) and statement payer labels.
  static String jointLiabilityAmount(String amount) =>
      'Müşterek sorumluluk $amount';
  static const jointLiabilityPaidByTenant = 'Kiracı ödedi';
  static const jointLiabilityPaidByOwner = 'Siz ödediniz';
  static const jointLiabilityPaidNeutral = 'Ödendi';
  static const statementSharedWithOwner = 'Kat maliki ile müşterek sorumluluk';
  static const payerRoleOwner = 'Kat maliki';
  static const payerRoleTenant = 'Kiracı';
  static String receiptPayerLabel(String role) => 'Ödeyen: $role';

  // Shared metric and resident-summary labels (used by several screens).
  static const totalUnits = 'Toplam Daire';
  static const remainingDebt = 'Kalan Borç';
  static const openReceivableAllPeriodsLabel =
      'Toplam Açık Alacak (Tüm Dönemler)';
  static const debtorUnitsLabel = 'Borçlu Daire';
  static const unitColumnHeader = 'DAİRE';
  static const debtorColumnHeader = 'BORÇLU';
  static const statusColumnHeader = 'DURUM';
  static const amountColumnHeader = 'TUTAR';
  static const actionsColumnHeader = 'İŞLEMLER';
  static String openReceivableIncludesOlderDebt(String formattedAmount) =>
      'Önceki dönemlerden $formattedAmount devreden borç dahil';
  static const tenantOccupied = 'Kiracılı';
  static const ownerOccupied = 'Malik Mukim';
  static const vacantUnit = 'Boş Daire';
  static const householdResidents = 'Hane Sakini';
  static const residentSummaryTitle = 'Sakin & Mülkiyet Durum Özeti';
  static const noManagedSiteTitle = 'Yönetilen Site Bulunmuyor';
  static const pastUnitsTitle = 'Geçmiş dairelerim';
  static const pastUnitsReceiptsSubtitle = 'Makbuzlar ve iadeler';
  static const noActiveUnitTitle = 'Tanımlı Daireniz Bulunmuyor';
  static const noActiveUnitMessage =
      'SitePulse hesabınıza henüz bir daire kaydı atanmamıştır. Site yöneticinizden WhatsApp/SMS davet bağlantısı alarak veya bina yönetiminizle iletişime geçerek dairenizi tanımlatabilirsiniz.';
  static const noActiveUnitTip =
      'Daireniz tanımlandığında adınıza tahakkuk eden aidatlar, Sanal IBAN ve hesap hareketleriniz burada listelenir.';
  static const directoryLoadFailed = 'Daire dizini yüklenemedi';
  static const directoryDetailsUnavailable =
      'Daire bilgileri alınamadı. Site verileriniz değişmedi.';
  static const directoryRefreshFailed = 'Dizin yenilenemedi';
  static const directoryRefreshFallback =
      'Mevcut kayıtlar gösteriliyor. Daha sonra yeniden deneyin.';
  static const managementTermsTitle = 'Yönetim dönemleri';
  static const managementTermsSubtitle = 'Seçilen yönetici ve denetçiler';
  static const managementAssemblyOverdue = 'Genel kurul yapılmadı';

  /// Label of a deadline escalation code other than the overdue assembly.
  static String? managementWarning(String code, String? budgetDeadline) =>
      switch (code) {
        'ASSEMBLY_DUE' =>
          'Genel kurulun yapılacağı son ay: toplantı '
              've ikinci toplantı tarihini belirleyin',
        'SECOND_MEETING_DUE' =>
          'Süre geçti: ikinci toplantı 15 gün içinde yapılmalı',
        'PROVISIONAL_BUDGET_DUE' =>
          'Geçici işletme projesi için son gün: $budgetDeadline',
        'PROVISIONAL_BUDGET_OVERDUE' =>
          'Geçici işletme projesi süresi doldu ($budgetDeadline)',
        _ => null,
      };
  static const managementTermsEmpty = 'Henüz seçim kaydedilmedi.';
  static const managementTermsError = 'Yönetim dönemleri yüklenemedi.';
  static const accountantContactsTitle = 'Malikler ve sakinler';
  static const showAll = 'Tümünü göster';
  static const accountantBoardNoSites = 'Henüz atanmış site bulunmuyor.';
  static const accountantBoardClearFilter = 'Diğer siteleri görmek için filtreyi temizleyin.';
  static const accountantContactsEmpty = 'Kayıtlı daire yok.';
  static const accountantContactsPermissionNote =
      'Telefon ve e-posta yalnızca iletişim izniniz olduğunda görünür. '
      'İletişim iznini site yöneticisi verir; gerekli daire için site '
      'yöneticinizden iletişim erişimi talep edin.';
  static const accountantContactsSearchHint = 'Daire veya kişi adı ara';
  static const accountantContactsSearchClear = 'Aramayı temizle';
  static const accountantContactsNoMatches = 'Eşleşen kayıt bulunamadı';
  static const accountantContactsNoMatchesMessage =
      'Arama metnini veya filtreyi değiştirerek tekrar deneyin.';
  static const accountantContactsOpenDebtFilter = 'Açık borcu olanlar';
  static const accountantContactsOpenDebtLabel = 'Daire borcu';
  static const managementTermLength = 'Görev süresi';
  static const managementTermOneYear = '1 yıl';
  static const managementTermTwoYears = '2 yıl (yönetim planında yazıyorsa)';
  static const managementRoleManager = 'Yönetici';
  static const managementRoleAuditor = 'Denetçi';
  static const managementElectionTitle = 'Seçim kaydet';
  static const managementElectionDecision = 'Genel kurul kararını seç';
  static const managementElectionAddManager = 'Yönetici ekle';
  static const managementElectionAddAuditor = 'Denetçi ekle';
  static const managementElectionSave = 'Seçimi kaydet';
  static const managementElectionNoDecision =
      'Önce seçim kararını karar defterine işleyin.';
  static const managementElectionStepUp =
      'Seçimi kaydetmek için şifrenizi doğrulayın.';
  static const managementHandoverStepUp =
      'Devri tamamlamak için şifrenizi doğrulayın.';
  static const fiscalYearPermissionDenied =
      'Mali yıl bilgilerini görüntüleme yetkiniz bulunmuyor.';
  static const handoverOverlapLabel = 'Devir teslim süresi';
  static const handoverImmediate = 'Hemen devret';
  static const handoverSevenDays = '7 gün ortak yönetim';
  static const handoverFourteenDays = '14 gün ortak yönetim';
  static const completeHandoverButton =
      'Devri tamamla / Önceki yöneticinin yetkisini kaldır';
  static const selfRevocationWarningTitle = 'Yönetici yetkiniz sonlanacak';
  static const selfRevocationWarningBody =
      'Ortak yönetim süresi seçilmediği için bu işlem mevcut yönetici yetkinizi hemen sonlandıracak ve oturumunuz yenilenecektir. Devam etmek istiyor musunuz?';
  static const selfRevocationConfirm = 'Devri onayla';
  static const refreshSession = 'Oturumu yenile';
  static const correctionGuidanceReadOnly =
      'Düzeltme yollarını inceleyebilirsiniz. Bu ekrandan düzeltme talebi gönderemezsiniz.';
  static const auditorClosedPeriods = 'Kapalı dönemler';
  static const auditorClosedPeriodsEmpty = 'Kapalı dönem bulunamadı.';
  static const auditorClosedPeriodsError = 'Kapalı dönemler yüklenemedi.';
  static const auditorPeriodLocked = 'Kilitli';
  static const auditorClosedPeriodsRetry = 'Lütfen yeniden deneyin.';
  static String auditorClosedPeriodsShowAll(int count) =>
      'Tüm kapalı dönemler ($count)';
  static const auditorClosedPeriodsShowLess = 'Daha az göster';
  static String auditorClosedPeriodsPending(int count) =>
      '$count dönem işlem bekliyor';
  static const statementPrincipalAging = 'Anapara yaşlandırması';
  static const statementPrincipalAgingExclPenalty =
      'Anapara yaşlandırması (gecikme tazminatı hariç)';
  static String collectionsPeriodRemainingDebt(
    String periodTitle,
    String formattedAmount,
  ) => '$periodTitle — kalan borç $formattedAmount';
  static const registeredPayerNameLabel = 'Kayıtlı Gönderen Adı';
  static const registeredPayerNameOwnerLabel = 'Kayıtlı Gönderen Adı / Malik';
  static const auditorReviewMarkReviewed = 'İncelendi olarak işaretle';
  static String auditorReviewMarked(String periodName) =>
      '$periodName incelendi olarak işaretlendi.';
  static const auditorPeriodNotFound =
      'Dönem bulunamadı veya bağlantının ait olduğu siteye erişim izniniz yok.';
  static const sessionEndedTitle = 'Oturumunuz sonlandı';
  static const sessionEndedNotice =
      'Güvenlik nedeniyle sayfa yenilendiğinde veya oturum süresi dolduğunda '
      'yeniden giriş yapmanız gerekir.';
  static const auditorRestrictedPage =
      'Bu sayfa denetçi rolüne açık değil. Salt okunur görünüme döndünüz.';
  static const auditorReviewRaiseFinding = 'Bulgu bildir';
  static const auditorReviewResolveFinding = 'Bulguyu çözüldü işaretle';
  static const auditorFindingConfirmTitle = 'Bulguyu onayla';
  static const auditorFindingConfirmAction = 'Denetim kaydına yaz';
  static String auditorFindingConfirmMessage(String period, String comment) =>
      '$period dönemi için şu bulgu denetim kaydına yazılacak ve geri alınamaz: “$comment”';
  static const auditorReviewSubmitFinding = 'Bildir';
  static const auditorResolveConfirmTitle = 'Bulguyu kapat';
  static const auditorResolveConfirmAction = 'Çözüldü olarak kaydet';
  static String auditorResolveConfirmMessage(String period, String note) =>
      '$period dönemi bulgusu şu çözüm notuyla kapatılacak ve geri alınamaz: “$note”';
  static const auditorResolveNoteLabel = 'Çözüm notu';
  static const auditorReviewFindingCommentLabel = 'Bulgu açıklaması';
  static const auditorReviewVotePending =
      'Oyunuz kaydedildi; diğer denetçilerin oyu bekleniyor.';
  static const auditorReviewSaveFailed =
      'İnceleme kaydedilemedi. Tekrar deneyin.';
  static const auditorReviewIntervalTitle = 'Denetim inceleme aralığı';
  static const auditorReviewIntervalMonthly = 'Aylık';
  static const auditorReviewIntervalMonthlyRecommended = 'Aylık (önerilen)';
  static const auditorReviewIntervalQuarterlyDefault =
      '3 ayda bir (varsayılan)';
  static const auditorReviewIntervalSemiAnnual = '6 ayda bir';
  static const auditorReviewIntervalAnnual = 'Yılda bir';
  static const retry = 'Tekrar Dene';
  static const reconciliationPreviewLoading = 'Borçlu ataması doğrulanıyor…';
  static const reconciliationPreviewFailedTitle =
      'Borçlu ataması doğrulanamadı';
  static const reconciliationPreviewFailedMessage =
      'Seçilen borçlu ataması sunucudan doğrulanamadığı için onay bekletildi. Tekrar deneyebilir veya atamayı kaldırabilirsiniz.';
  static const reconciliationPreviewClearAssignment = 'Atamayı Kaldır';
  static const unitSwitchFailed =
      'Daire bilgileri yüklenemedi. Lütfen tekrar deneyin.';
  static const reloadDirectory = 'Dizini Yeniden Yükle';
  static const sortByUnitAscending = 'Blok ve daire no (artan)';
  static const sortByUnitDescending = 'Blok ve daire no (azalan)';
  static const sortByUnitAscendingShort = '↑ Daire';
  static const sortByUnitDescendingShort = '↓ Daire';

  /// Returns a user-friendly Turkish message for standard backend error codes.
  static String localizedErrorMessage(String? code, {String? fallback}) {
    final usableFallback = fallback?.trim().isNotEmpty == true
        ? fallback
        : null;
    if (code == 'INVALID_SERVER_RESPONSE') {
      return 'Sunucudan beklenmeyen bir yanıt alındı. Lütfen tekrar deneyin.';
    }
    if (code == 'EMAIL_ALREADY_EXISTS' || code == 'EMAIL_NOT_AVAILABLE') {
      return HandoffStrings.emailTaken;
    }
    if (code == 'INTERNAL_SERVER_ERROR' || code == 'DATABASE_ERROR') {
      return 'Sunucuda bir hata meydana geldi. Sistem yöneticisine bildirildi.';
    }
    if (code == 'RATE_LIMITED') {
      return 'Çok fazla deneme yapıldı. Lütfen biraz bekleyip tekrar deneyin.';
    }
    if (usableFallback != null) {
      final localized = localizeBackendMessage(usableFallback);
      if (localized != unknownErrorMessage) return localized;
    }
    if (code == null || code.isEmpty) {
      return usableFallback == null ? 'Bir hata oluştu.' : unknownErrorMessage;
    }
    return localizeErrorCode(code) ?? unknownErrorMessage;
  }

  /// Converts an exception into a localized, non-empty message for UI display.
  static String userErrorMessage(Object? error) {
    if (error is FormatException) {
      return localizedErrorMessage(null, fallback: error.message.toString());
    }
    if (error is AppException) {
      final code =
          error.code ??
          (error is ApiException && error.message.trim().isEmpty
              ? 'HTTP_${error.statusCode}'
              : null);
      return localizedErrorMessage(code, fallback: error.message);
    }
    return localizedErrorMessage(
      null,
      fallback: error.toString().replaceFirst(RegExp(r'^Exception:\s*'), ''),
    );
  }

  static const String reminderActionLabel = 'Hatırlat';
  static const String reminderChannelEmail = 'E-posta';
  static const String singleReminderTitle = 'Ödeme Hatırlatması';
  static const String batchReminderTitle = 'Toplu Ödeme Hatırlatması';
  static const String batchReminderConfirmLabel = 'Tümüne Gönder';
  static const String cancelLabel = 'Vazgeç';
  static const String batchReminderListIntro =
      'Aşağıdaki dairelere ödeme hatırlatması gönderilecektir:';
  static String reminderChannelSummary(String channel) => 'Kanal: $channel';
  static String batchReminderSummary(int count, String formattedTotal) =>
      '$count daire • Toplam $formattedTotal';
  static String singleReminderConfirmMessage({
    required String unitLabel,
    required String residentLabel,
    required String formattedTotal,
    required String channel,
  }) =>
      '$unitLabel ($residentLabel) için toplam $formattedTotal tutarındaki gecikmiş borç hatırlatması $channel ile gönderilsin mi?';
  static String reminderSentMessage(String unitLabel) =>
      '$unitLabel için ödeme hatırlatması gönderildi.';
  static String reminderSendFailedMessage(String unitLabel, String status) =>
      '$unitLabel için hatırlatma gönderilemedi ($status).';

  static const String registrationWarningDuplicate =
      'Bu e-posta ve daire için birden fazla bekleyen başvuru var.';
  static const String registrationWarningMissingUnit =
      'Bu blok ve daire numarası sitede bulunamadı; onay öncesinde daire bilgisini kontrol edin.';
  static String registrationWarningOccupiedUnit(String residentName) =>
      'Bu kişi bu dairede kayıtlı sakin ($residentName) olarak görünüyor; onay bu kişiye giriş hesabı verir.';

  static String registrationWarningOwnerExists(String ownerName) =>
      'Bu dairenin kayıtlı maliki var${ownerName.isEmpty ? '' : ' ($ownerName)'}. '
      'Malik değişikliği "Mülk Devri" ile yapılır; bu başvuru onaylanamaz.';

  static String registrationApprovalErrorMessage(Object error) {
    if (error is ApiException) {
      if (error.code == 'REGISTRATION_INVALID_UNIT') {
        return 'Başvurudaki adres tek bir mevcut daireyle eşleşmiyor. '
            'Daire kayıtlarını düzeltin veya başvuruyu reddedin.';
      }
      if (error.code == 'REGISTRATION_PERSON_NAME_MISMATCH') {
        return 'Bu e-posta ile kayıtlı kişinin adı başvurudaki adla eşleşmiyor. '
            'Kişi kaydını ve başvuruyu kontrol edip adı düzeltin veya başvuruyu reddedin.';
      }
      if (error.code == 'REGISTRATION_OWNER_REQUIRED') {
        return 'Bu dairede kayıtlı malik bulunmuyor. Başvurudaki blok ve daire '
            'numarasını kontrol edin. Bilgiler doğruysa önce maliki kaydedin.';
      }
      if (error.isConflict) {
        return 'Başvuru onaylanamadı. Başvurudaki daireyi ve dairenin '
            'güncel malik ve kiracı kayıtlarını kontrol edin.';
      }
      return userErrorMessage(error);
    }
    return 'Başvuru onaylanamadı. Lütfen tekrar deneyin.';
  }

  /// Shown for a server or runtime message with no Turkish wording.
  static const unknownErrorMessage =
      'İşlem gerçekleştirilemedi. Bilgileri kontrol edip tekrar deneyin.';

  /// The Turkish wording of a server message. Text that is not English passes
  /// through and unknown English becomes [unknownErrorMessage].
  static String localizeBackendMessage(String message) {
    final text = message.replaceFirst(RegExp(r'^Exception:\s*'), '');
    // Period refusals (RC-1..RC-10) always resolve through the catalogue (FB-3).
    final refusal = PeriodRefusalCatalogue.resolve(text);
    if (refusal != null) return refusal.messageTr;
    final normalized = text.toLowerCase();
    final prefixed = localizePrefixedBackendMessage(normalized);
    if (prefixed != null) return prefixed;
    final fixedSecurityMessage = switch (normalized) {
      AuthStrings.passwordAccountRefusal =>
        AuthStrings.googleSignInPasswordAccount,
      'security context missing' =>
        'Güvenlik yapılandırması eksik. Sistem yöneticisine bildirildi.',
      'the payment exceeds the selected outstanding balance' =>
        'Girilen tutar, seçili borcun tahsilat tarihindeki bakiyesinden fazla.',
      'the debtor has no overdue debt' =>
        'Bu borçlunun gecikmiş borcu bulunmuyor.',
      'authentication required' =>
        'Oturum açmanız gerekiyor. Lütfen tekrar giriş yapın.',
      'permission denied' => 'Bu işlem için yetkiniz bulunmuyor.',
      'the designated liability is already paid' =>
        'Seçilen borç zaten ödenmiş.',
      'the designated liability is cancelled' => 'Seçilen borç iptal edilmiş.',
      'resource not found' => 'İstenen kayıt veya kaynak bulunamadı.',
      'a tax id contains digits only' =>
        'Vergi numarası yalnızca rakam içermelidir.',
      'a tax id has 10 (vkn) or 11 (tckn) digits' =>
        'Vergi numarası 10 (VKN) veya 11 (TCKN) haneli olmalıdır.',
      'the check digits of the tax id do not match' =>
        'Vergi numarasının kontrol hanesi hatalı.',
      'invalid identifier or request' => 'İstek veya kimlik bilgisi geçersiz.',
      'password change required' =>
        'Devam etmek için şifrenizi değiştirmeniz gerekiyor.',
      'recent password verification required' ||
      'step-up authentication is required.' =>
        'Güvenli işlem için şifrenizi yeniden doğrulamanız gerekiyor.',
      'security dependency unavailable' =>
        'Güvenlik hizmetine şu anda ulaşılamıyor.',
      'request conflicts with current state' =>
        'Bu işlem mevcut kayıtla veya durumla çakışıyor.',
      'enter a block and flat number that identify one existing flat at this site.' =>
        'Bu blok ve daire numarası sitede bulunamadı. Bilgileri kontrol edin.',
      'a pending registration for this email and flat already exists.' =>
        'Bu e-posta ve daire için zaten onay bekleyen bir başvuru bulunuyor.',
      'assembly_overdue' => 'Genel kurul yapılmadı',
      'another election was just recorded; please retry' =>
        'Az önce başka bir seçim kaydedildi. Lütfen tekrar deneyin.',
      'only the outgoing and incoming managers acknowledge a handover' => 'Devir teslim tutanağını yalnızca giden ve gelen yönetici onaylayabilir.',
      'an account out of office cannot read the handovers' =>
        'Görevden ayrılan hesap devir teslim tutanaklarını okuyamaz.',
      'resolving a finding requires a resolution note' =>
        'Bulguyu kapatmak için çözüm notu yazın.',
      'the meeting has not started yet' => 'Toplantı henüz başlamadı; katılım, oy ve karar toplantı saatinden sonra kaydedilir.',
      'held_on must be between the meeting date and today' =>
        'Toplantı günü, planlanan tarih ile bugün arasında olmalıdır.',
      'decided_on cannot be in the future' ||
      'decided_on is in the future' => 'Karar tarihi ileri bir tarih olamaz.',
      'you have already approved this invoice' =>
        'Bu faturayı zaten onayladınız.',
      'only an auditor can review a closed period' =>
        'Kapalı dönemi yalnızca denetçi inceleyebilir.',
      'only a site manager or the accountant can withdraw a reopen request' => 'Yeniden açma isteğini yalnızca site yöneticisi veya muhasebeci geri çekebilir.',
      'only the requester can withdraw a reopen request' =>
        'Yeniden açma talebini yalnızca talebi oluşturan kişi geri çekebilir.',
      'an invitation token is required' ||
      'no account exists for this google identity. ask your site manager for an invitation link.' =>
        googleAccountNotRegistered,
      'email and password are required.' => 'E-posta ve parola zorunludur.',
      'a site manager cannot also be the auditor of the same site.' =>
        'Aynı sitenin yöneticisi, o sitenin denetçisi olamaz.',
      'this e-mail address cannot be invited.' =>
        'Bu e-posta adresi davet edilemez.',
      'you cannot invite your own account.' =>
        'Kendi hesabınızı davet edemezsiniz.',
      'this account does not hold that role on this site.' =>
        'Bu hesabın bu sitede böyle bir görevi yok.',
      'this account is already active.' => 'Bu hesap zaten etkin.',
      'enter the reference of the signed data processing agreement.' =>
        'İmzalanan veri işleme sözleşmesinin numarasını girin.',
      'the agreement date cannot be in the future.' =>
        'Sözleşme tarihi ileri bir tarih olamaz.',
      'the role must be accountant or auditor.' =>
        'Görev muhasebeci veya denetçi olmalıdır.',
      'enter a valid e-mail address.' => 'Geçerli bir e-posta adresi girin.',
      "enter the person's full name." => 'Kişinin adını ve soyadını girin.',
      'only an accountant has a data processing agreement.' =>
        'Veri işleme sözleşmesi yalnızca muhasebeci için kaydedilir.',
      'unknown site.' => 'Site bulunamadı.',
      'no site has given this account access yet. ask the site manager to add you or to record the data processing agreement.' => 'Henüz hiçbir site bu hesaba erişim vermedi. Site yöneticisinden sizi eklemesini veya veri işleme sözleşmesini kaydetmesini isteyin.',
      'invalid email or password (kullanıcı adı veya şifre hatalı).' =>
        'E-posta veya parola geçersiz.',
      'the person has no login to remove' =>
        'Bu kişinin kaldırılacak giriş hesabı yok.',
      'person not found' => 'Kişi bulunamadı.',
      'not your mandate' => 'Bu ödeme talimatı size ait değil.',
      'you can only dispute your own liabilities' =>
        'Yalnızca kendi borçlarınıza itiraz edebilirsiniz.',
      'you are not a member of this company' => 'Bu şirketin üyesi değilsiniz.',
      'you can only change your own password' =>
        'Yalnızca kendi parolanızı değiştirebilirsiniz.',
      _ => null,
    };
    if (fixedSecurityMessage != null) return fixedSecurityMessage;
    final refusedOpening = openingRefusal(text);
    if (refusedOpening != null) return refusedOpening;
    if (normalized.contains('server rejected login input')) {
      return 'Girilen bilgiler geçersiz veya eksik.';
    }
    final futureDate = RegExp(
      r'^the effective date (\d{4}-\d{2}-\d{2}) is in the future$',
    ).firstMatch(normalized);
    if (futureDate != null) {
      return 'Geçerlilik tarihi (${trDay(futureDate.group(1)!)}) sunucunun bugününden '
          'sonra olamaz. Daha erken bir tarih seçin.';
    }
    final beforeVacancy = RegExp(
      r'^the effective date (\d{4}-\d{2}-\d{2}) is before the unit became '
      r'vacant on (\d{4}-\d{2}-\d{2})$',
    ).firstMatch(normalized);
    if (beforeVacancy != null) {
      return 'Geçerlilik tarihi (${trDay(beforeVacancy.group(1)!)}) dairenin boşaldığı '
          'tarihten (${trDay(beforeVacancy.group(2)!)}) önce olamaz.';
    }
    final ownAdvance = _ownAdvanceMessagePattern.firstMatch(text);
    if (ownAdvance != null) {
      return 'Yalnızca size ait avans kaydını (${ownAdvance.group(1)}) taşıyabilirsiniz.';
    }
    final duplicateUnits = trDuplicateUnitsRefusal(text);
    if (duplicateUnits != null) return duplicateUnits;
    if (namesTakenEmail(normalized)) {
      return HandoffStrings.emailTaken;
    }
    if (normalized.contains('this site is no longer active')) {
      return 'Bu site artık aktif değil. Lütfen yöneticinizle iletişime geçin.';
    }
    if (normalized.contains('uq_persons_site_national_id_hash')) {
      return 'Bu kimlik numarası başka bir kişi kaydında kullanılıyor.';
    }
    if (normalized.contains(
      'the approver must be a different person from the requester',
    )) {
      return 'Talebi gönderen kişiden farklı bir yönetici onay vermelidir.';
    }
    if (normalized.contains(
      'recent password verification is required for sole-manager self-approval',
    )) {
      return soleManagerStepUpReason;
    }
    if (normalized.contains(
      'the requester may decide only when they are the sole active site manager',
    )) {
      return 'Talebi gönderen yönetici, yalnızca sitedeki tek aktif yönetici olduğunda karar verebilir.';
    }
    if (normalized.contains(
      'the person who recorded the invoice cannot approve it',
    )) {
      return 'Faturayı kaydeden kişi onaylayamaz; farklı bir yönetici onayı gerekir.';
    }
    if (normalized.contains(
      'an invoice within the manager limit is approved by a site manager',
    )) {
      return 'Limit altındaki faturayı site yöneticisi onaylar; denetçi onayı yalnız limit üstü faturalarda gerekir.';
    }
    if (normalized.contains('a plan is approved by a second person')) {
      return 'Plan için farklı bir yöneticinin onayı gerekir.';
    }
    if (normalized.contains(
      'only a site manager or the auditor of this site can decide a plan',
    )) {
      return 'Ödeme planını yalnızca bu sitenin yöneticisi veya denetçisi karara bağlayabilir.';
    }
    if (normalized.contains(
      'confirm your password to approve a payment plan',
    )) {
      return 'Ödeme planını onaylamak için şifrenizi doğrulayın.';
    }
    if (normalized.contains('the first instalment date has passed')) {
      return 'İlk taksit tarihi geçti; talebi reddedip yeni bir plan oluşturun.';
    }
    if (normalized.contains('the debt changed since the request')) {
      return 'Borç talepten sonra değişti; talebi reddedip yeni bir plan oluşturun.';
    }
    if (normalized.contains('already in an active or pending plan')) {
      return 'Bu borç için yürürlükte veya onay bekleyen bir plan var.';
    }
    if (normalized.contains('the other account has no open debt to offset')) {
      return 'Diğer hesabın açık borcu olmadığı için aktarım yapılamaz.';
    }
    if (normalized.contains(
      'a transfer request for this account is already waiting',
    )) {
      return 'Bu hesap için karar bekleyen bir virman talebi zaten var.';
    }
    if (normalized.contains('the link is invalid or has expired')) {
      return 'Bağlantı geçersiz veya süresi dolmuş. Yeni bir bağlantı için site yöneticinizle iletişime geçin.';
    }
    if (normalized.contains(
      'the card belongs to the other debtor of the unit',
    )) {
      return 'Bu kart dairenin diğer borçlusuna ait.';
    }
    const containsRefusals = <String, String>{
      'the requester cannot approve their own reopen request':
          'Yeniden açma talebini gönderen kişi talebi onaylayamaz.',
      'only a site manager can change the billing period lifecycle':
          'Fatura döneminin durumunu yalnızca site yöneticisi değiştirebilir.',
      'only a site manager or auditor can view reopen requests': 'Yeniden açma taleplerini yalnızca site yöneticisi veya denetçi görebilir.',
      'a reason is required to reject a reopen request':
          'Yeniden açma talebini reddetmek için gerekçe yazın.',
      'only the site auditor may approve this reopen':
          'Yeniden açma talebini yalnızca site denetçisi onaylayabilir.',
      'the requester cannot approve this reopen':
          'Talebi gönderen kişi yeniden açmayı onaylayamaz.',
      'only a site manager may approve this reopen':
          'Yeniden açma talebini yalnızca site yöneticisi onaylayabilir.',
    };
    for (final entry in containsRefusals.entries) {
      if (normalized.contains(entry.key)) return entry.value;
    }
    if (normalized.contains('recent password verification is required')) {
      return 'Devam etmek için parolanızı yeniden doğrulayın.';
    }
    if (normalized.contains(
      'the operator reversing the payment must be known',
    )) {
      return 'Ödeme iadesini yapan kullanıcı doğrulanamadı.';
    }
    if (normalized.contains('accountants cannot run person duplicate checks')) {
      return 'Muhasebeciler kişi mükerrerlik kontrolü çalıştıramaz.';
    }
    if (normalized.contains(
      'an accountant is assigned to this site; only the accountant can close periods or years',
    )) {
      return 'Bu siteye atanmış bir muhasebeci var; dönem veya yıl kapatma işlemini yalnızca muhasebeci yapabilir.';
    }
    if (normalized.contains(
      'only the accountant can request waivers or write-offs',
    )) {
      return 'Bu siteye atanmış bir muhasebeci var; vazgeçme veya silme talebini yalnızca muhasebeci açabilir.';
    }
    if (normalized.contains(
      'only a site manager can grant accountant contact access',
    )) {
      return 'Muhasebeci iletişim erişimi iznini yalnızca site yöneticisi verebilir.';
    }
    if (normalized.contains(
      'only a site manager can revoke accountant contact access',
    )) {
      return 'Muhasebeci iletişim erişimi iznini yalnızca site yöneticisi iptal edebilir.';
    }
    if (normalized.contains(
      'only an accountant can request contact access',
    )) {
      return 'İletişim erişimi talebini yalnızca muhasebeci gönderebilir.';
    }
    if (normalized.contains('accountant is not assigned to this site')) {
      return 'Muhasebeci bu siteye atanmamış.';
    }
    if (normalized.contains(
      'only a site manager or assigned accountant can perform this period action',
    )) {
      return 'Bu dönem işlemini yalnızca site yöneticisi veya atanmış muhasebeci yapabilir.';
    }
    if (normalized.contains(
      'only an assigned accountant or fallback site manager can close periods or years',
    )) {
      return 'Dönem veya yıl kapatma işlemini yalnızca atanmış muhasebeci ya da muhasebeci yoksa site yöneticisi yapabilir.';
    }
    if (normalized.contains(
      'only site finance roles can view reopen requests',
    )) {
      return 'Yeniden açma taleplerini yalnızca sitenin finans rolleri görüntüleyebilir.';
    }
    if (normalized.contains('only an accountant has a board across sites')) {
      return 'Siteler panosu yalnızca muhasebecilere açıktır.';
    }
    if (normalized.contains('the signed-in user could not be loaded')) {
      return 'Oturumdaki kullanıcı bilgisi alınamadı. Lütfen tekrar giriş yapın.';
    }
    if (normalized.contains(
      'only a site manager can record no independent review when no auditor is assigned',
    )) {
      return 'Denetçi atanmamışken bağımsız inceleme yok kaydını yalnızca site yöneticisi girebilir.';
    }
    if (normalized.contains(
      'a site with an active auditor cannot record no independent review',
    )) {
      return 'Yıl için denetçi atanmış. Denetim raporunu görevli denetçi imzalamalı.';
    }
    if (normalized.contains(
      'the audit report cannot be signed while a blocking finding remains open',
    )) {
      return 'İmzayı engelleyen açık bulgular kapatılmadan rapor imzalanamaz.';
    }
    if (normalized.contains('only a closed fiscal year can be signed off')) {
      return 'Denetim raporu yalnızca kapanmış mali yıllar için imzalanabilir.';
    }
    if (normalized.contains('only an auditor can sign the audit report')) {
      return 'Denetim raporunu yalnızca denetçi imzalayabilir.';
    }
    if (normalized.contains('only the auditor in office for this year')) {
      return 'Bu yılın raporunu yalnızca o yıl görevde olan denetçi imzalayabilir.';
    }
    if (normalized.contains('a management term is one year')) {
      return 'Görev süresi bir yıl, yönetim planı öngörüyorsa iki yıldır.';
    }
    if (normalized.contains('name the elected manager or auditor')) {
      return 'Seçilen yöneticiyi veya denetçiyi belirtin.';
    }
    if (normalized.contains('a rejected decision elects nobody')) {
      return 'Reddedilen karar ile seçim yapılamaz.';
    }
    if (normalized.contains('the elected person has no account on this site')) {
      return 'Seçilen kişinin bu sitede hesabı yok.';
    }
    if (normalized.contains('an election on or after this decision')) {
      return 'Bu karar tarihinde veya sonrasında zaten bir seçim kayıtlı.';
    }
    if (normalized.contains('findings can only be recorded by an auditor')) {
      return 'Denetim bulguları yalnızca denetçi tarafından kaydedilebilir.';
    }
    if (normalized.contains(
      'only a site manager can record the assembly decision for a fiscal year',
    )) {
      return 'Mali yıl genel kurul kararını yalnızca site yöneticisi kaydedebilir.';
    }
    if (normalized.contains(
      'only a draft or provisional budget can be adopted',
    )) {
      return 'Genel kurul kararıyla yalnızca taslak veya geçici bütçe kabul edilebilir.';
    }
    if (normalized.contains('must cover the period after the fiscal year')) {
      return 'Kabul edilen bütçe, karar verilen mali yıldan sonraki dönemi kapsamalı.';
    }
    if (normalized.contains(
      'an approved budget already exists for that year',
    )) {
      return 'O yıl için onaylı bir bütçe var; genel kurul kaydı onun yerini alamaz.';
    }
    if (normalized.contains('effective month must fall inside')) {
      return 'Geçerlilik ayı, kabul edilen bütçenin döneminde olmalı.';
    }
    if (normalized.contains('has no share in the adopted budget')) {
      return 'Bir bağımsız bölümün kabul edilen bütçede payı yok; bütçeyi güncelleyin.';
    }
    if (normalized.contains('basis of the dues accrued for')) {
      return 'Tahakkuk etmiş bir aidatın dayanağı belirlenemedi; bütçe kabul edilemiyor.';
    }
    if (normalized.contains(
      'record a release decision for every accountable',
    )) {
      return 'Sorumlu her yönetici için ibra sonucunu seçin.';
    }
    if (normalized.contains(
          'only an active incoming site manager can complete the handover',
        ) ||
        normalized.contains(
          'only an active site manager can complete the handover',
        )) {
      return 'Devri yalnızca görevdeki yeni site yöneticisi tamamlayabilir.';
    }
    if (normalized.contains('handover overlap period cannot exceed')) {
      return 'Ortak yönetim devir süresi en fazla 30 gün olabilir.';
    }
    if (normalized.contains('no active outgoing manager handover was found')) {
      return 'Tamamlanacak aktif bir devir teslim süreci bulunamadı.';
    }
    if (normalized.contains(
      'cannot end a management term on or before its start date',
    )) {
      return 'Yönetim dönemi başlangıç tarihinde veya öncesinde sonlandırılamaz.';
    }
    return readsAsEnglish(text) ? unknownErrorMessage : text;
  }
}
