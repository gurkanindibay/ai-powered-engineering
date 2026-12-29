import 'dart:async';
import 'dart:collection';

import 'package:decimal/decimal.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show DateUtils;
import 'package:sitepulse_domain/domain/models/skipped_bank_line.dart';
import 'package:sitepulse_data/logging/app_logger.dart';
import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/text/block_code.dart';
import 'package:sitepulse_domain/domain/text/transaction_unit_hint.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/repositories/reconciliation_repository.dart';

import '../../../../l10n/app_strings.dart';
import '../../../../l10n/reconciliation_refusals.dart';

export 'reconciliation_confirmation_message.dart';

/// Owns bank setup state and its repository-backed operations.
class ReconciliationController extends ChangeNotifier {
  ReconciliationController({
    required ReconciliationRepository repository,
    required this.isTestModeProvider,
    required this.siteIdProvider,
    required this.activeUnitSiteIdProvider,
    required this.userIdProvider,
    required this.requestIsCurrent,
  }) : _repository = repository;

  final ReconciliationRepository _repository;
  final bool Function() isTestModeProvider;
  final String? Function() siteIdProvider;
  final String? Function() activeUnitSiteIdProvider;
  final String Function() userIdProvider;
  final bool Function(int?) requestIsCurrent;

  bool get _isTestMode => isTestModeProvider();

  List<BankCatalogEntry>? _bankCatalog;
  List<BankCatalogEntry>? get bankCatalogOrNull => _bankCatalog;
  List<BankCatalogEntry> get bankCatalog => _bankCatalog ?? const [];
  set bankCatalogOrNull(List<BankCatalogEntry>? value) => _bankCatalog = value;

  SiteBankAccount? _siteBankAccount;
  SiteBankAccount? get siteBankAccount => _siteBankAccount;
  set siteBankAccount(SiteBankAccount? value) => _siteBankAccount = value;

  /// Lines of the last parsed statement that were not imported.
  List<SkippedBankLine> skippedLines = const [];

  /// Transaction lines found in the last parsed statement.
  int statementLineCount = 0;

  /// Lines of the last statement that were already waiting in the queue.
  int alreadyWaitingCount = 0;

  void resetStatementReport() {
    skippedLines = const [];
    statementLineCount = 0;
    alreadyWaitingCount = 0;
  }

  /// Keeps what the last parse left out, and how many of its rows ([next]) were
  /// already waiting in the queue ([previous]).
  void recordStatement({
    required List<ReconciliationQueueItem> previous,
    required List<ReconciliationQueueItem> next,
    required List<SkippedBankLine> skipped,
    required int lineCount,
  }) {
    final waiting = previous
        .where((e) => e.isPendingApproval || e.status == 'ESLESTIRILEMEDI')
        .map((e) => e.matchId)
        .toSet();
    skippedLines = skipped;
    statementLineCount = lineCount;
    alreadyWaitingCount = next.where((e) => waiting.contains(e.matchId)).length;
  }

  /// The first skipped lines, for the message of a refused statement.
  static String firstSkipped(List<SkippedBankLine> skipped) =>
      skipped.take(3).map((s) => ' Satır ${s.lineNumber}: ${s.reason}.').join();

  /// Actionable internet-branch export hint for a refused statement format.
  static String formatRejectionHint(String? expectedFormat) {
    return switch (expectedFormat?.toUpperCase()) {
      'EXCEL' => ' İpucu: Banka internet şubesinden hesap hareketlerini "Excel (.xlsx)" olarak dışa aktarın veya içe aktarma penceresinden örnek Excel şablonunu indirin.',
      'CSV' => ' İpucu: Banka internet şubesinden hesap hareketlerini "CSV (.csv)" olarak dışa aktarın veya farklı bir format kullanmak için banka hesabını değiştirin.',
      'MT940' => ' İpucu: Banka internet şubesinden hesap hareketlerini "SWIFT MT940 (.sta / .txt)" olarak dışa aktarın veya farklı bir format kullanmak için banka hesabını değiştirin.',
      _ => ' İpucu: Banka internet şubesinden Excel (.xlsx / .xls), CSV (.csv) veya SWIFT MT940 (.sta) formatında dışa aktarım yapın.',
    };
  }

  String? _bankStatementError;
  String? get bankStatementError => _bankStatementError;
  set bankStatementError(String? value) => _bankStatementError = value;

  Future<void> fetchBankCatalog() async {
    if (_bankCatalog != null) return;
    try {
      _bankCatalog = await _repository.banks();
      notifyListeners();
    } catch (error) {
      AppLogger.warn(
        'Fetch bank catalogue error',
        tag: 'ReconciliationController',
        error: error,
      );
    }
  }

  /// Debt per unit on [valueDate], late fee included. `null` offline (no
  /// server to ask); a failed request propagates so it is never shown as no debt.
  Future<ReconciliationDebtQuote?> debtQuote(DateTime valueDate) async {
    if (_isTestMode) return null;
    final siteId = siteIdProvider() ?? activeUnitSiteIdProvider();
    if (siteId == null || siteId.isEmpty) return null;
    try {
      return await _repository.debtQuote(siteId: siteId, valueDate: valueDate);
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Debt quote error',
        tag: 'ReconciliationController',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Statement rows sent to the server per request.
  static const stageBatchSize = 500;

  /// Whose debt posting each line would settle; empty when there is no server.
  Future<Map<String, ReconciliationPayer>> payerRoles(
    List<ReconciliationQueueItem> items, {
    Set<String>? selectedMatchIds,
    Map<String, String> debtorAssignments = const {},
    bool settlesOwnerCapitalDues = false,
  }) async {
    final siteId = siteIdProvider() ?? activeUnitSiteIdProvider();
    if (_isTestMode || siteId == null || siteId.isEmpty) return const {};
    return _repository.payerRoles(
      siteId: siteId,
      items: items,
      selectedMatchIds: selectedMatchIds,
      debtorAssignments: debtorAssignments,
      settlesOwnerCapitalDues: settlesOwnerCapitalDues,
    );
  }

  /// Persists unapproved statement rows so they survive reloads before approval or rejection.
  Future<bool> persistQueue(List<ReconciliationQueueItem> items) async {
    if (_isTestMode) return true;
    final siteId = siteIdProvider() ?? activeUnitSiteIdProvider();
    if (siteId == null || siteId.isEmpty) return false;
    final toStage = items
        .where(
          (item) =>
              item.status == 'ONAY_BEKLIYOR' ||
              item.status == 'ESLESTIRILEMEDI',
        )
        .toList(growable: false);
    if (toStage.isEmpty) return true;
    try {
      // A year of statement lines in one body is refused by the server (413).
      for (var from = 0; from < toStage.length; from += stageBatchSize) {
        final to = from + stageBatchSize;
        await _repository.stageQueue(
          siteId: siteId,
          items: toStage.sublist(
            from,
            to < toStage.length ? to : toStage.length,
          ),
        );
      }
      return true;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Failed to persist unapproved reconciliation queue rows',
        tag: 'ReconciliationController',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  /// Merges server-loaded queue rows with local unapproved rows without
  /// discarding matched (`ONAY_BEKLIYOR`) rows or colliding on generated
  /// `FILE-ROW-*`/`TXN-ROW-*` transaction IDs.
  static List<ReconciliationQueueItem> mergeQueue({
    required List<ReconciliationQueueItem> liveItems,
    required List<ReconciliationQueueItem> localItems,
  }) {
    final merged = List<ReconciliationQueueItem>.from(liveItems);
    final seenMatchIds = liveItems.map((item) => item.matchId).toSet();
    (String, Decimal, int, int, int) key(ReconciliationQueueItem item) {
      final transaction = item.transaction;
      final date = transaction.date;
      return (
        transaction.transactionId,
        transaction.amount,
        date.year,
        date.month,
        date.day,
      );
    }

    final approvedRows = <(String, Decimal, int, int, int), Queue<int>>{};
    for (final (index, item) in liveItems.indexed) {
      if (item.isApproved && item.transaction.transactionId.isNotEmpty) {
        approvedRows.putIfAbsent(key(item), Queue<int>.new).add(index);
      }
    }
    for (final item in localItems) {
      // A re-upload gets a new local match ID. Show the imported row's
      // already-uploaded status in place of its stored approval.
      if (item.isAlreadyUploaded) {
        final candidates = approvedRows[key(item)];
        final index = candidates == null || candidates.isEmpty
            ? null
            : candidates.removeFirst();
        if (index != null) {
          seenMatchIds.remove(merged[index].matchId);
          merged[index] = item;
          seenMatchIds.add(item.matchId);
          continue;
        }
      }
      // A waiting line that the latest upload could match (same row, no
      // duplicate) keeps that match over the stored unmatched one.
      final index = merged.indexWhere((live) => live.matchId == item.matchId);
      if (index != -1 && item.isApprovable && merged[index].isUnmatched) {
        merged[index] = item;
        continue;
      }
      final keepLocally =
          item.status == 'ESLESTIRILEMEDI' ||
          item.status == 'ONAY_BEKLIYOR' ||
          item.status == 'GIDER' ||
          item.isAlreadyUploaded;
      if (keepLocally && seenMatchIds.add(item.matchId)) {
        merged.add(item);
      }
    }
    return merged;
  }

  /// Rejects a statement line with the manager's [reason]. Returns the line as
  /// rejected, or null when the request failed. Throws [ApiException] for a
  /// refusal that retrying cannot fix (403, 409).
  Future<ReconciliationQueueItem?> rejectMatch(
    ReconciliationQueueItem item,
    String reason,
  ) async {
    if (_isTestMode) {
      return item.copyWith(
        status: ReconciliationStatus.rejected.code,
        notes: reason,
      );
    }
    final siteId = siteIdProvider() ?? activeUnitSiteIdProvider();
    if (siteId == null || siteId.isEmpty) return null;
    // The upload may have failed to store the line; staging is idempotent.
    if (!await persistQueue([item])) return null;
    try {
      return await _repository.rejectMatch(
        siteId: siteId,
        matchId: item.matchId,
        reason: reason,
      );
    } catch (error, stackTrace) {
      AppLogger.warn(
        'Failed to reject a reconciliation queue row',
        tag: 'ReconciliationController',
        error: error,
        stackTrace: stackTrace,
      );
      if (error is ApiException &&
          (error.statusCode == 403 || error.statusCode == 409)) {
        rethrow;
      }
      return null;
    }
  }

  SiteBankAccount? _accountBeforeEdit;
  ({String siteId, String bankCode, String iban, String accountHolder})?
  _pendingBankAccount;
  Future<void> _bankAccountSync = Future.value();
  bool _bankAccountNeedsStepUp = false;

  /// Completes when the last [configureBankAccount] save has reached the server (or failed).
  Future<void> get bankAccountSync => _bankAccountSync;

  /// The server refused the last save until the user re-enters their password.
  bool get bankAccountNeedsStepUp => _bankAccountNeedsStepUp;

  /// Repeats the refused save once the password was verified.
  Future<void> retryBankAccountSync() {
    final pending = _pendingBankAccount;
    if (pending == null) return Future.value();
    return _bankAccountSync = _syncBankAccountToRepository(
      siteId: pending.siteId,
      bankCode: pending.bankCode,
      iban: pending.iban,
      accountHolder: pending.accountHolder,
    );
  }

  /// Drops the unsaved account and restores the one the server still holds.
  void revertBankAccount(String message) {
    _siteBankAccount = _accountBeforeEdit;
    _pendingBankAccount = null;
    _bankAccountNeedsStepUp = false;
    _bankStatementError = message;
    notifyListeners();
  }

  bool configureBankAccount({
    required String bankCode,
    required String iban,
    required String accountHolder,
  }) {
    final bank = SupportedBank.fromCode(bankCode);
    if (bank == null) {
      _bankStatementError = 'Geçersiz banka kodu: $bankCode';
      notifyListeners();
      return false;
    }
    final cleanIban = iban.replaceAll(' ', '').toUpperCase();
    if (!cleanIban.startsWith('TR') || cleanIban.length != 26) {
      _bankStatementError = 'Geçersiz IBAN! Türk IBAN numarası TR ile başlamalı ve 26 haneli olmalıdır.';
      notifyListeners();
      return false;
    }
    if (accountHolder.trim().isEmpty) {
      _bankStatementError = 'Hesap sahibi adı / unvanı boş bırakılamaz.';
      notifyListeners();
      return false;
    }

    final effectiveSiteId =
        siteIdProvider() ?? activeUnitSiteIdProvider() ?? '1';
    _accountBeforeEdit = _siteBankAccount;
    _siteBankAccount = SiteBankAccount(
      id: '1',
      siteId: effectiveSiteId,
      bankCode: bank.code,
      bankName: bank.displayName,
      iban: cleanIban,
      accountHolder: accountHolder.trim(),
      statementFormat: bank.statementFormat,
      isActive: true,
      configuredBy: userIdProvider(),
      updatedAt: DateTime.now(),
    );
    _bankStatementError = null;
    notifyListeners();

    if (!_isTestMode) {
      _pendingBankAccount = (
        siteId: effectiveSiteId,
        bankCode: bank.code,
        iban: cleanIban,
        accountHolder: accountHolder.trim(),
      );
      unawaited(retryBankAccountSync());
    }
    return true;
  }

  Future<void> fetchBankAccount([
    String? siteId,
    int? requestGeneration,
  ]) async {
    if (_isTestMode) return;
    final effectiveSiteId =
        siteId ?? siteIdProvider() ?? activeUnitSiteIdProvider();
    if (effectiveSiteId == null || effectiveSiteId.isEmpty) return;
    try {
      final account = await _repository.bankAccount(effectiveSiteId);
      if (!requestIsCurrent(requestGeneration)) return;
      final changed =
          account?.bankCode != _siteBankAccount?.bankCode ||
          account?.statementFormat != _siteBankAccount?.statementFormat ||
          account?.iban != _siteBankAccount?.iban;
      _siteBankAccount = account;
      if (changed) {
        _bankStatementError = null;
      }
      notifyListeners();
    } catch (error) {
      AppLogger.warn(
        'Fetch bank account error',
        tag: 'ReconciliationController',
        error: error,
      );
    }
  }

  Future<void> _syncBankAccountToRepository({
    required String siteId,
    required String bankCode,
    required String iban,
    required String accountHolder,
  }) async {
    _bankAccountNeedsStepUp = false;
    try {
      final account = await _repository.saveBankAccount(
        siteId: siteId,
        bankCode: bankCode,
        iban: iban,
        accountHolder: accountHolder,
        configuredBy: userIdProvider(),
      );
      _pendingBankAccount = null;
      if (account != null) {
        _siteBankAccount = account;
        notifyListeners();
      }
    } catch (error) {
      AppLogger.warn(
        'Sync bank account error',
        tag: 'ReconciliationController',
        error: error,
      );
      if (error is ApiException && error.code == 'STEP_UP_REQUIRED') {
        _bankAccountNeedsStepUp = true;
        return;
      }
      revertBankAccount(_bankAccountRefusal(error));
    }
  }

  /// The server's reason in Turkish. Retrying is only advised when it can help.
  static String _bankAccountRefusal(Object error) {
    if (error is! ApiException || !error.isValidation) {
      return 'Banka hesabı sunucuya kaydedilemedi. Lütfen tekrar deneyin.';
    }
    final detail = error.message;
    final reason = switch (error.code) {
      'IBAN_CHECK_DIGITS' => 'IBAN kontrol basamağı geçerli değil.',
      'IBAN_BANK_MISMATCH' => 'IBAN seçilen bankaya ait değil.',
      _ => AppStrings.localizedErrorMessage(error.code, fallback: detail),
    };
    return 'Banka hesabı kaydedilmedi. $reason';
  }

  /// Why the last approval was refused, and what the server says it sent.
  String? confirmationError;
  String? notificationSummary;
  ReconciliationConfirmOutcome? lastConfirmOutcome;
  bool confirmationPartlySettled = false;

  void clearConfirmationOutcome() {
    confirmationError = null;
    notificationSummary = null;
    lastConfirmOutcome = null;
    confirmationPartlySettled = false;
  }

  /// Asks the server to approve statement lines. False means nothing may be
  /// shown as approved; [confirmationError] then says why.
  Future<bool> submitConfirmation({
    required String siteId,
    required List<String> matchIds,
    required List<ReconciliationQueueItem> matches,
    String? optionalMessage,
    required bool rememberSenderIban,
    required bool settlesOwnerCapitalDues,
    Map<String, String> debtorAssignments = const {},
  }) async {
    clearConfirmationOutcome();
    try {
      final outcome = await _repository.confirmMatches(
        siteId: siteId,
        matchIds: matchIds,
        matches: matches,
        optionalMessage: optionalMessage,
        rememberSenderIban: rememberSenderIban,
        settlesOwnerCapitalDues: settlesOwnerCapitalDues,
        debtorAssignments: debtorAssignments,
      );
      lastConfirmOutcome = outcome;
      notificationSummary = outcome?.notificationSummary;
      return true;
    } on ApiException catch (e) {
      AppLogger.warn(
        'confirmReconciliation remote rejected',
        tag: 'ReconciliationController',
        context: {'status': e.statusCode},
      );
      confirmationError = reconciliationConfirmationError(e);
      final settled = e.details?['settled_count'];
      confirmationPartlySettled = settled is int && settled > 0;
      final summary = e.details?['notification_summary'];
      if (summary is String && summary.isNotEmpty) {
        notificationSummary = summary;
        confirmationError = '$confirmationError $summary';
      }
    } catch (e) {
      AppLogger.error(
        'confirmReconciliation remote error',
        tag: 'ReconciliationController',
        error: e,
      );
      confirmationError = 'Sunucudan yanıt alınamadı; onay doğrulanamadı. Listeyi yenileyip kontrol edin.';
    }
    notifyListeners();
    return false;
  }

  /// Puts a line back after a refused approval.
  static void replaceInQueue(
    List<ReconciliationQueueItem> queue,
    ReconciliationQueueItem item,
  ) {
    final idx = queue.indexWhere((m) => m.matchId == item.matchId);
    if (idx != -1) queue[idx] = item;
  }

  static String cleanBlock(String? b) => cleanBlockLabel(b);

  static bool isSameBlock(String? b1, String? b2) => isSameBlockLabel(b1, b2);

  static List<ReconciliationQueueItem> buildQueueFromRows(
    List<
      ({
        String rawId,
        DateTime date,
        Decimal amount,
        String description,
        String? senderName,
        bool isIncoming,
      })
    >
    rows, {
    required String fallbackPrefix,
    required List<ReconciliationQueueItem> existingQueue,
    required List<FlatPaymentStatus> flatsList,
    required Set<String> processedTransactionIds,
  }) {
    processedTransactionIds.addAll(
      existingQueue
          .where((e) => e.isApproved && e.transaction.transactionId.isNotEmpty)
          .map((e) => e.transaction.transactionId),
    );
    final List<ReconciliationQueueItem> parsedMatches = [];
    final Set<String> seenIdsInBatch = {};
    final earlier = existingQueue
        .where(
          (e) =>
              e.isRejected ||
              e.isPendingApproval ||
              e.status == 'ESLESTIRILEMEDI',
        )
        .toList();
    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      final rawId = r.rawId.isNotEmpty ? r.rawId : '$fallbackPrefix-${i + 1}';
      final isDuplicateInBatch = !seenIdsInBatch.add(rawId);
      // The same line uploaded again (reference, date and amount) keeps its
      // stored row instead of becoming a second one.
      final found = earlier.indexWhere(
        (e) =>
            e.transaction.transactionId == rawId &&
            e.transaction.amount == r.amount &&
            DateUtils.isSameDay(e.transaction.date, r.date),
      );
      final stored = found == -1 ? null : earlier.removeAt(found);
      final matched = matchTransactionToRoster(
        description: r.description,
        amount: r.amount,
        date: r.date,
        rawId: rawId,
        flatsList: flatsList,
        processedTransactionIds: processedTransactionIds,
        explicitSender: r.senderName,
        isIncoming: r.isIncoming,
        isDuplicateInBatch: isDuplicateInBatch,
        rowIndex: i,
        existingMatchId: stored?.matchId,
      );
      if (stored != null && stored.isRejected) {
        parsedMatches.add(
          matched.copyWith(
            status: 'ZATEN_YUKLENDI',
            notes: 'Bu satır daha önce reddedildi.',
          ),
        );
      } else if (stored != null && stored.isApprovable && matched.isUnmatched) {
        parsedMatches.add(stored);
      } else {
        parsedMatches.add(matched);
      }
    }
    return parsedMatches;
  }

  static final RegExp _ibanSepReg = RegExp(r'[\s\-_]');
  static String _normalizeIban(String value) =>
      value.replaceAll(_ibanSepReg, '').toUpperCase();

  // NOTE(#1519): Client-side matching still duplicates the server matcher;
  // consolidate onto the single server matcher in a follow-up to prevent drift.
  static ReconciliationQueueItem matchTransactionToRoster({
    required String description,
    required Decimal amount,
    required DateTime date,
    required String rawId,
    required List<FlatPaymentStatus> flatsList,
    required Set<String> processedTransactionIds,
    String? explicitSender,
    bool isIncoming = true,
    bool isDuplicateInBatch = false,
    int rowIndex = 0,
    String? existingMatchId,
  }) {
    String? matchedBlock;
    int? matchedUnitNo;
    String? matchedResidentName;
    String? matchedUnitId;
    String? matchedDueId;
    Decimal? outstandingBalance;
    bool amountMatchesBalance = false;
    int confidence = 0;

    final nameMatches = [
      for (final f in flatsList)
        if ([f.residentName, f.ownerName, ...f.registeredPayerNames].any(
          (name) =>
              containsFoldedName(description, name) ||
              containsFoldedName(explicitSender ?? '', name),
        ))
          f,
    ];
    FlatPaymentStatus? candidateFlat;

    // Virtual IBAN uniquely identifies a unit even when name and flat number are absent.
    final compactDesc = _normalizeIban(description);
    final compactSender = explicitSender != null
        ? _normalizeIban(explicitSender)
        : '';
    if (compactDesc.isNotEmpty || compactSender.isNotEmpty) {
      for (final f in flatsList) {
        final iban = f.virtualIban;
        if (iban == null || iban.trim().isEmpty) continue;
        final normalizedIban = _normalizeIban(iban);
        if (normalizedIban.length >= 16 &&
            (compactDesc.contains(normalizedIban) ||
                compactSender.contains(normalizedIban))) {
          candidateFlat = f;
          matchedBlock = f.block;
          matchedUnitNo = f.unitNo;
          matchedResidentName = f.hasResident ? f.residentName : 'Kat Sakini';
          matchedUnitId = f.id.isNotEmpty ? f.id : 'd-${f.unitNo}';
          break;
        }
      }
    }

    if (candidateFlat == null) {
      final hint = transactionUnitHint(description);
      matchedBlock = hint.block;
      matchedUnitNo = hint.unitNo;

      if (matchedUnitNo != null) {
        final candidates = [
          for (final f in flatsList)
            if (f.unitNo == matchedUnitNo &&
                (matchedBlock == null || isSameBlock(f.block, matchedBlock)))
              f,
        ];
        if (candidates.length == 1 &&
            (nameMatches.isEmpty || nameMatches.contains(candidates.single))) {
          candidateFlat = candidates.single;
          matchedBlock ??= candidateFlat.block;
          matchedResidentName = candidateFlat.hasResident
              ? candidateFlat.residentName
              : 'Kat Sakini';
          matchedUnitId = candidateFlat.id.isNotEmpty
              ? candidateFlat.id
              : 'd-${candidateFlat.unitNo}';
        }
      }
    }

    if (candidateFlat == null) {
      final candidates = [
        for (final f in nameMatches)
          if ((matchedUnitNo == null || f.unitNo == matchedUnitNo) &&
              (matchedBlock == null || isSameBlock(f.block, matchedBlock)))
            f,
      ];
      if (candidates.length == 1) {
        candidateFlat = candidates.single;
        matchedBlock = candidateFlat.block;
        matchedUnitNo = candidateFlat.unitNo;
        matchedResidentName = candidateFlat.hasResident
            ? candidateFlat.residentName
            : 'Kat Sakini';
        matchedUnitId = candidateFlat.id.isNotEmpty
            ? candidateFlat.id
            : 'd-${candidateFlat.unitNo}';
      }
    }

    if (!isIncoming) {
      return ReconciliationQueueItem(
        matchId:
            existingMatchId ??
            'MATCH-${DateTime.now().millisecondsSinceEpoch}-$rowIndex-${rawId.hashCode.abs() % 1000}',
        transaction: BankStatementParsedItem(
          transactionId: rawId,
          date: date,
          amount: amount,
          currency: 'TRY',
          description: description,
          senderName: explicitSender,
        ),
        matchedUnitId: null,
        matchedBlock: null,
        matchedUnitNumber: null,
        matchedResidentName: explicitSender,
        confidenceScore: 0,
        matchedDueId: null,
        outstandingBalance: null,
        amountMatchesBalance: false,
        status: 'GIDER',
        notes: 'Giden Transfer / Banka Masrafı (Aidat Tahsilatı Değil)',
      );
    }

    // Duplicate detection identifies the transaction itself, never the flat:
    // a later transfer for an already-paid unit can settle another open month
    // or be booked as advance.
    final bool isAlreadyUploaded =
        rawId.isNotEmpty && processedTransactionIds.contains(rawId);

    String status;
    String? notes;

    if (isDuplicateInBatch) {
      confidence = 0;
      status = 'ZATEN_YUKLENDI';
      notes =
          'Aynı ekstre içinde mükerrer işlem ($rawId). Mükerrer işlem önlendi.';
      outstandingBalance = Decimal.zero;
      amountMatchesBalance = false;
    } else if (isAlreadyUploaded) {
      confidence = 100;
      status = 'ZATEN_YUKLENDI';
      notes =
          'Daha önce zaten yüklenmiş işlem ($rawId). Mükerrer işlem önlendi.';
      outstandingBalance = Decimal.zero;
      amountMatchesBalance = true;
    } else if (candidateFlat != null) {
      outstandingBalance = candidateFlat.isPaid
          ? Decimal.zero
          : candidateFlat.amountDue;
      matchedDueId = outstandingBalance > Decimal.zero
          ? candidateFlat.id
          : null;
      amountMatchesBalance = (amount == outstandingBalance);
      confidence = amountMatchesBalance ? 100 : 90;
      status = confidence >= 70 ? 'ONAY_BEKLIYOR' : 'ESLESTIRILEMEDI';
      notes = outstandingBalance == Decimal.zero
          ? 'Seçili dönemde açık aidat borcu bulunmuyor; Mevcut Borç tüm dönemleri kapsar • ${formatTry(amount)} tutarındaki ödeme diğer dönemlerin borcuna veya avans bakiyesine işlenecek.'
          : (amountMatchesBalance
                ? 'Tutar, listelenen borçla birebir eşleşti'
                : 'Daire ve sakin tespit edildi');
    } else {
      confidence = 0;
      status = 'ESLESTIRILEMEDI';
      notes = null;
    }

    return ReconciliationQueueItem(
      matchId:
          existingMatchId ??
          'MATCH-${DateTime.now().millisecondsSinceEpoch}-$rowIndex-${rawId.hashCode.abs() % 1000}',
      transaction: BankStatementParsedItem(
        transactionId: rawId,
        date: date,
        amount: amount,
        currency: 'TRY',
        description: description,
        senderName: explicitSender,
      ),
      matchedUnitId: matchedUnitId,
      matchedBlock: matchedBlock,
      matchedUnitNumber: matchedUnitNo,
      matchedResidentName: matchedResidentName,
      confidenceScore: confidence,
      matchedDueId: matchedDueId,
      outstandingBalance: outstandingBalance,
      amountMatchesBalance: amountMatchesBalance,
      status: status,
      notes: notes,
    );
  }
}
