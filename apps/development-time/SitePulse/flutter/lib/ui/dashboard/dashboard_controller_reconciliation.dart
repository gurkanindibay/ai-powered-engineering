part of 'dashboard_controller.dart';

/// Bank account configuration, statement ingestion and automated/manual transaction reconciliation.
extension DashboardControllerReconciliation on DashboardController {
  // Bank-account settings are owned by the reconciliation feature controller.
  Future<void> fetchBankCatalog() =>
      reconciliationController.fetchBankCatalog();

  bool configureBankAccount({
    required String bankCode,
    required String iban,
    required String accountHolder,
  }) => reconciliationController.configureBankAccount(
    bankCode: bankCode,
    iban: iban,
    accountHolder: accountHolder,
  );

  Future<void> get bankAccountSync => reconciliationController.bankAccountSync;
  bool get bankAccountNeedsStepUp =>
      reconciliationController.bankAccountNeedsStepUp;
  Future<void> retryBankAccountSync() =>
      reconciliationController.retryBankAccountSync();
  void revertBankAccount(String message) =>
      reconciliationController.revertBankAccount(message);

  Future<void> fetchBankAccount([String? siteId, int? requestGeneration]) =>
      reconciliationController.fetchBankAccount(siteId, requestGeneration);

  /// Stores the parsed rows and reloads the server queue (parsing keeps only the
  /// new file's rows). Returns the imported rows for the summary.
  Future<({bool persisted, List<ReconciliationQueueItem> imported})>
  stageImportedQueue() async {
    final imported = List.of(reconciliationQueue);
    final persisted = await reconciliationController.persistQueue(imported);
    await fetchReconciliationQueue();
    return (persisted: persisted, imported: imported);
  }

  bool parseBankStatementFile({
    required String fileName,
    required Uint8List bytes,
  }) {
    reconciliationController.bankStatementError = null;

    // Validate format against configured bank account
    if (_siteBankAccount != null) {
      final ext = fileName.toLowerCase();
      final expectedFormat = _siteBankAccount!.statementFormat;
      if (expectedFormat == 'EXCEL') {
        if (!ext.endsWith('.xlsx') && !ext.endsWith('.xls')) {
          reconciliationController.bankStatementError =
              'Format Reddedildi: ${_siteBankAccount!.bankName} hesabı yalnızca Excel (.xlsx / .xls) dosyalarını kabul eder. Yüklenen dosya ($fileName) reddedildi.';
          _reconciliationQueue = [];
          notify();
          return false;
        }
        // Verify not MT940 disguised as Excel
        final text = utf8.decode(bytes, allowMalformed: true);
        if (text.contains(':20:') && text.contains(':61:')) {
          reconciliationController.bankStatementError =
              'Format Reddedildi: ${_siteBankAccount!.bankName} hesabı Excel (.xlsx) formatı gerektirir. SWIFT MT940 formatındaki dosya ($fileName) reddedildi.';
          _reconciliationQueue = [];
          notify();
          return false;
        }
      } else if (expectedFormat == 'MT940') {
        if (!ext.endsWith('.sta') &&
            !ext.endsWith('.txt') &&
            !ext.endsWith('.mt940')) {
          reconciliationController.bankStatementError =
              'Format Reddedildi: ${_siteBankAccount!.bankName} hesabı yalnızca SWIFT MT940 (.sta / .txt / .mt940) dosyalarını kabul eder. Yüklenen dosya ($fileName) reddedildi.';
          _reconciliationQueue = [];
          notify();
          return false;
        }
        // Verify content contains MT940 tags
        final text = utf8.decode(bytes, allowMalformed: true);
        if (!text.contains(':61:') || !text.contains(':86:')) {
          reconciliationController.bankStatementError =
              'Format Reddedildi: ${_siteBankAccount!.bankName} hesabı için yüklenen dosya geçerli SWIFT MT940 formatında değil (:61:, :86: etiketleri bulunamadı). Dosya reddedildi.';
          _reconciliationQueue = [];
          notify();
          return false;
        }
      } else if (expectedFormat == 'CSV') {
        if (!ext.endsWith('.csv') && !ext.endsWith('.txt')) {
          reconciliationController.bankStatementError =
              'Format Reddedildi: ${_siteBankAccount!.bankName} hesabı yalnızca CSV (.csv) dosyalarını kabul eder. Yüklenen dosya ($fileName) reddedildi.';
          _reconciliationQueue = [];
          notify();
          return false;
        }
        // Verify user didn't upload MT940 into CSV bank
        final text = utf8.decode(bytes, allowMalformed: true);
        if (text.contains(':20:') && text.contains(':61:')) {
          reconciliationController.bankStatementError =
              'Format Reddedildi: ${_siteBankAccount!.bankName} hesabı CSV formatı gerektirir. Yüklenen dosya SWIFT MT940 formatında olduğu için reddedildi.';
          _reconciliationQueue = [];
          notify();
          return false;
        }
      }
    }

    final rows = BankFileParser.parseBytes(fileName: fileName, bytes: bytes);
    if (rows.isEmpty) {
      reconciliationController.bankStatementError =
          'Format Reddedildi: Yüklenen dosya ($fileName) ${_siteBankAccount?.bankName ?? "ilgili banka"} formatına uygun hareket içermediği için reddedildi.';
      _reconciliationQueue = [];
      notify();
      return false;
    }

    _reconciliationQueue = _buildQueueFromRows(
      rows,
      fallbackPrefix: 'FILE-ROW',
    );
    notify();
    return true;
  }

  bool parseBankStatement(String content, {String format = 'AUTO'}) {
    reconciliationController.bankStatementError = null;
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      reconciliationController.bankStatementError =
          'Format Reddedildi: Ekstre içeriği boş.';
      _reconciliationQueue = [];
      notify();
      return false;
    }

    final isMt940 =
        trimmed.startsWith(':20:') || BankFileParser.isMt940(trimmed);

    // Enforce statement format from active bank or explicit format parameter
    final activeAccount = _siteBankAccount;
    final targetFormat = format != 'AUTO'
        ? format
        : (activeAccount?.statementFormat ?? 'AUTO');

    if (targetFormat != 'AUTO') {
      if (targetFormat == 'MT940' && !isMt940) {
        reconciliationController.bankStatementError =
            'Format Reddedildi: ${activeAccount?.bankName ?? "Seçili banka"} hesabı SWIFT MT940 (:61:, :86:) formatı gerektirir. Yapıştırılan içerik MT940 formatında olmadığı için reddedildi.';
        _reconciliationQueue = [];
        notify();
        return false;
      } else if (targetFormat == 'EXCEL' && isMt940) {
        reconciliationController.bankStatementError =
            'Format Reddedildi: ${activeAccount?.bankName ?? "Seçili banka"} hesabı Excel (.xlsx) formatı gerektirir. SWIFT MT940 formatındaki içerik reddedildi.';
        _reconciliationQueue = [];
        notify();
        return false;
      } else if (targetFormat == 'CSV' && isMt940) {
        reconciliationController.bankStatementError =
            'Format Reddedildi: ${activeAccount?.bankName ?? "Seçili banka"} hesabı CSV (.csv) formatı gerektirir. SWIFT MT940 formatındaki içerik reddedildi.';
        _reconciliationQueue = [];
        notify();
        return false;
      }
    }

    // One parser for pasted text and uploaded files: MT940, CSV/TSV and
    // free-form lines all go through BankFileParser.
    final parsedMatches = _buildQueueFromRows(
      BankFileParser.parseText(content),
      fallbackPrefix: 'TXN-ROW',
    );

    if (parsedMatches.isEmpty) {
      reconciliationController.bankStatementError =
          'Format Reddedildi: İçerikte ${activeAccount?.bankName ?? "ilgili banka"} formatına uygun işlem satırı bulunamadı.';
      _reconciliationQueue = [];
      notify();
      return false;
    }

    _reconciliationQueue = parsedMatches;
    notify();
    return true;
  }

  List<ReconciliationQueueItem> _buildQueueFromRows(
    List<ParsedBankRow> rows, {
    required String fallbackPrefix,
  }) => ReconciliationController.buildQueueFromRows(
    rows
        .map(
          (r) => (
            rawId: r.rawId,
            date: r.date,
            amount: r.amount,
            description: r.description,
            senderName: r.senderName,
            isIncoming: r.isIncoming,
          ),
        )
        .toList(),
    fallbackPrefix: fallbackPrefix,
    existingQueue: _reconciliationQueue,
    flatsList: _flatsList,
    processedTransactionIds: _processedTransactionIds,
    processedUnitKeys: _processedUnitKeys,
  );

  static String cleanBlock(String? b) => ReconciliationController.cleanBlock(b);

  static bool isSameBlock(String? b1, String? b2) =>
      ReconciliationController.isSameBlock(b1, b2);

  void manuallyAssignFlatToTransaction({
    required String matchId,
    required String block,
    required int unitNo,
  }) {
    final idx = _reconciliationQueue.indexWhere((m) => m.matchId == matchId);
    if (idx == -1) return;

    final target = _reconciliationQueue[idx];
    FlatPaymentStatus? candidateFlat;
    for (final f in _flatsList) {
      if (f.unitNo == unitNo && isSameBlock(f.block, block)) {
        candidateFlat = f;
        break;
      }
    }

    final balance = candidateFlat?.amountDue;
    final amtMatch = (balance != null && target.transaction.amount == balance);

    final updated = target.copyWith(
      matchedUnitId: candidateFlat?.id.isNotEmpty == true
          ? candidateFlat!.id
          : 'd-$unitNo',
      matchedBlock: block,
      matchedUnitNumber: unitNo,
      matchedResidentName: candidateFlat == null
          ? 'Daire $unitNo'
          : (candidateFlat.hasResident ? candidateFlat.residentName : 'Kat Sakini'),
      confidenceScore: 100,
      matchedDueId: candidateFlat != null ? 'due-$unitNo' : '',
      outstandingBalance: balance,
      amountMatchesBalance: amtMatch,
      status: 'ONAY_BEKLIYOR',
      notes:
          'Yönetici tarafından manuel olarak eşleştirildi${amtMatch ? " (Borçla tam eşleşti)" : ""}',
    );

    _reconciliationQueue[idx] = updated;
    notify();
  }

  Future<bool> rejectReconciliationMatch(ReconciliationQueueItem item, String reason) async {
    final rejected = await reconciliationController.rejectMatch(item, reason);
    if (rejected == null) return false;
    final idx = _reconciliationQueue.indexWhere((m) => m.matchId == item.matchId);
    if (idx != -1) _reconciliationQueue[idx] = rejected;
    notify();
    return true;
  }

  /// Assigns an unmatched line to a unit and approves it in one step. A refused
  /// approval puts the line back as it was, so it is never shown as matched.
  Future<bool> assignAndConfirmTransaction({
    required ReconciliationQueueItem item,
    required String block,
    required int unitNo,
    String? optionalHostMessage,
    bool rememberSenderIban = true,
  }) async {
    manuallyAssignFlatToTransaction(
      matchId: item.matchId,
      block: block,
      unitNo: unitNo,
    );
    final ok = await confirmReconciliation(
      [item.matchId],
      optionalHostMessage: optionalHostMessage,
      rememberSenderIban: rememberSenderIban,
    );
    if (!ok) {
      final idx = _reconciliationQueue.indexWhere((m) => m.matchId == item.matchId);
      if (idx != -1) _reconciliationQueue[idx] = item;
      notify();
    }
    return ok;
  }

  Future<bool> confirmReconciliation(
    List<String> matchIds, {
    String? optionalHostMessage,
    bool rememberSenderIban = true,
    bool settlesOwnerCapitalDues = false,
  }) async {
    if (matchIds.isEmpty) return false;
    _reconciliationErrorMessage = null;
    _reconciliationNotificationSummary = null;
    _reconciliationSuccessMessage = null;
    if (!isTestMode) {
      try {
        final uri = ApiClient.uri(
          '/api/v1/bank/statements/confirm-reconciliation',
        );
        final siteId = _currentManagedSite?.id ?? _activeUnit.siteId;
        final selectedMatches = _reconciliationQueue
            .where((item) => matchIds.contains(item.matchId))
            .map((item) => item.toJson(siteId))
            .toList();
        final response = await ApiClient.post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: json.encode({
            'site_id': siteId,
            'match_ids': matchIds,
            'matches': selectedMatches,
            'remember_sender_iban': rememberSenderIban,
            'optional_message': optionalHostMessage,
            'owner_capital_match_ids': settlesOwnerCapitalDues
                ? matchIds
                : <String>[],
          }),
        ).timeout(const Duration(seconds: 5));
        if (response.statusCode != 200 && response.statusCode != 204) {
          AppLogger.warn(
            'confirmReconciliation remote rejected',
            tag: 'ReconciliationController',
            context: {'status': response.statusCode},
          );
          await _reportRefusedConfirmation(response);
          return false;
        }
        _reconciliationNotificationSummary = _notificationSummaryOf(response);
      } catch (e) {
        AppLogger.error(
          'confirmReconciliation remote error',
          tag: 'ReconciliationController',
          error: e,
        );
        _reconciliationErrorMessage =
            'Sunucudan yanıt alınamadı; onay doğrulanamadı. Listeyi yenileyip kontrol edin.';
        notify();
        return false;
      }
    }

    Decimal totalCleared = Decimal.zero;
    final List<ReconciliationQueueItem> updatedQueue = [];
    int rememberedIbansCount = 0;

    for (final item in _reconciliationQueue) {
      if (matchIds.contains(item.matchId)) {
        updatedQueue.add(item.copyWith(status: 'ONAYLANDI'));
        _processedTransactionIds.add(item.transaction.transactionId);
        if (item.matchedUnitNumber != null) {
          _processedUnitKeys.add(
            '${cleanBlock(item.matchedBlock)}_${item.matchedUnitNumber}',
          );
        }

        // Persist remembered sender IBAN for future automatic payments matching
        if (rememberSenderIban &&
            item.transaction.senderIban != null &&
            item.transaction.senderIban!.isNotEmpty) {
          final unitId =
              item.matchedUnitId ?? 'd-${item.matchedUnitNumber ?? 14}';
          _persistRememberedSenderIban(
            unitId: unitId,
            senderIban: item.transaction.senderIban!,
            senderName: item.transaction.senderName,
          );
          rememberedIbansCount++;
        }

        // Record optional message dispatch to host
        if (optionalHostMessage != null &&
            optionalHostMessage.trim().isNotEmpty) {
          _sentHostMessages.add(
            ReconciliationHostMessage(
              messageId:
                  'MSG-${DateTime.now().millisecondsSinceEpoch}-${item.matchId}',
              matchId: item.matchId,
              block: item.matchedBlock ?? 'A',
              unitNo: item.matchedUnitNumber ?? 0,
              residentName: item.matchedResidentName ?? 'Kat Sakini',
              amount: item.transaction.amount,
              messageText: optionalHostMessage.trim(),
              sentAt: DateTime.now(),
            ),
          );
        }

        // Clear in flats list
        if (item.matchedUnitNumber != null) {
          final flatIndex = _flatsList.indexWhere(
            (f) =>
                f.unitNo == item.matchedUnitNumber &&
                (item.matchedBlock == null ||
                    isSameBlock(f.block, item.matchedBlock)),
          );

          if (flatIndex != -1) {
            final flat = _flatsList[flatIndex];
            final paymentAmount = item.transaction.amount;

            if (!flat.isPaid && flat.amountDue > Decimal.zero) {
              final cleared = paymentAmount >= flat.amountDue
                  ? flat.amountDue
                  : paymentAmount;
              final surplus = paymentAmount > flat.amountDue
                  ? paymentAmount - flat.amountDue
                  : Decimal.zero;

              _flatsList[flatIndex] = flat.copyWith(
                isPaid: true,
                daysOverdue: 0,
                paidDateStr: 'Banka Ekstresi',
                advanceBalance: flat.advanceBalance + surplus,
              );
              totalCleared += paymentAmount;
              if (surplus > Decimal.zero) {
                _creditUnitAdvance(
                  item.matchedBlock ?? flat.block,
                  flat.unitNo,
                  surplus,
                );
              }

              final counts = summarizeFlats(_flatsList);
              _collectionSummary = _collectionSummary.copyWith(
                paidUnitsCount: _collectionSummary.paidUnitsCount + 1,
                overdueUnitsCount: counts.overdueUnitsCount,
                unpaidUnitsCount: counts.unpaidUnitsCount,
                totalCollected: _collectionSummary.totalCollected + cleared,
                totalAdvanceBalance:
                    _collectionSummary.totalAdvanceBalance + surplus,
                totalOverdueWithInterest:
                    _collectionSummary.totalOverdueAmount > flat.amountDue
                    ? _collectionSummary.totalOverdueAmount - flat.amountDue
                    : Decimal.zero,
              );
            } else {
              // Flat has NO debt (already paid or zero debt): match entire payment as advance payment!
              totalCleared += paymentAmount;
              _flatsList[flatIndex] = flat.copyWith(
                advanceBalance: flat.advanceBalance + paymentAmount,
              );
              _creditUnitAdvance(
                item.matchedBlock ?? flat.block,
                flat.unitNo,
                paymentAmount,
              );
              _collectionSummary = _collectionSummary.copyWith(
                totalAdvanceBalance:
                    _collectionSummary.totalAdvanceBalance + paymentAmount,
              );
            }
          }

          // Also update _monthlyFlats across ALL cached monthly maps
          for (final monthKey in _monthlyFlats.keys) {
            final monthList = _monthlyFlats[monthKey];
            if (monthList != null) {
              final mIdx = monthList.indexWhere(
                (f) =>
                    f.unitNo == item.matchedUnitNumber &&
                    (item.matchedBlock == null ||
                        isSameBlock(f.block, item.matchedBlock)),
              );
              if (mIdx != -1) {
                final mf = monthList[mIdx];
                if (!mf.isPaid) {
                  monthList[mIdx] = mf.copyWith(
                    isPaid: true,
                    daysOverdue: 0,
                    paidDateStr: 'Banka Ekstresi',
                  );
                }
              }
            }
          }
        }
      } else {
        updatedQueue.add(item);
      }
    }

    _reconciliationQueue = updatedQueue;
    final summary = _reconciliationNotificationSummary;
    final ibanNote = rememberedIbansCount > 0
        ? ' (Gönderici IBAN gelecekteki ödemeler için kalıcı olarak eşleştirildi)'
        : '';
    _reconciliationSuccessMessage =
        '${formatTry(totalCleared)} tutarındaki banka aidat transferi başarıyla onaylandı ve borç kapatıldı$ibanNote.'
        '${summary == null ? '' : ' $summary'}';
    notify();

    if (isTestMode) return true;

    // Refresh live site overview from backend
    try {
      await fetchSiteManagerOverview(
        siteId: _currentManagedSite?.id,
        period: _selectedDuesMonth,
      );
      await fetchReconciliationQueue(
        _currentManagedSite?.id ?? _activeUnit.siteId,
      );
    } catch (e) {
      AppLogger.warn(
        'Overview refresh after reconciliation error',
        tag: 'ReconciliationController',
        error: e,
      );
    }
    return true;
  }

  Future<void> _persistRememberedSenderIban({
    required String unitId,
    required String senderIban,
    String? senderName,
  }) async {
    if (isTestMode) return;
    try {
      final url = ApiClient.uri('/api/v1/bank/remembered-ibans');
      await ApiClient.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'site_id': _currentManagedSite?.id ?? _activeUnit.siteId,
          'unit_id': unitId,
          'sender_iban': senderIban,
          'sender_name': senderName,
        }),
      ).timeout(const Duration(seconds: 3));
    } catch (_) {
      // Best-effort in offline/test environment
    }
  }

  void _creditUnitAdvance(String block, int unitNo, Decimal amount) {
    if (_activeUnit.unitNo == unitNo && _activeUnit.block == block) {
      final currentAdv = _activeUnit.advancePayment ?? Decimal.zero;
      _activeUnit = _activeUnit.copyWith(advancePayment: currentAdv + amount);
    }
  }

  /// Records an in-app payment sent by a homeowner.
  /// Matches against outstanding unit debts first.
  /// If no debt exists (or if payment exceeds debt), credits remainder to advancePayment (Avans Bakiye).
  Future<void> recordHomeownerPayment({
    required String block,
    required int unitNo,
    required Decimal amount,
    String paymentMethod = 'CREDIT_CARD',
    String? note,
  }) async {
    final isCard = paymentMethod == 'CREDIT_CARD';
    if (!isTestMode) {
      try {
        final url = ApiClient.uri('/api/v1/payments/record');
        final response = await ApiClient.post(
          url,
          headers: {'Content-Type': 'application/json'},
          body: json.encode({
            'site_id': _activeUnit.siteId.isNotEmpty
                ? _activeUnit.siteId
                : (_currentManagedSite?.id ?? ''),
            'unit_id': _activeUnit.id,
            'block': block,
            'unit_no': unitNo,
            'amount': amount.toString(),
            'payment_method': paymentMethod,
            'note':
                note ??
                (isCard ? 'Kart ile Aidat Ödemesi' : 'FAST ile Aidat Ödemesi'),
          }),
        ).timeout(const Duration(seconds: 4));

        if (response.statusCode != 200 && response.statusCode != 201) {
          AppLogger.warn(
            'recordHomeownerPayment rejected',
            tag: 'ReconciliationController',
            context: {'status': response.statusCode},
          );
          return;
        }
        await fetchResidentDashboard(_activeUnit.id);
        if (_currentManagedSite?.id.isNotEmpty == true ||
            _userSession.role == UserRole.siteManager) {
          await fetchSiteManagerOverview(
            siteId: _currentManagedSite?.id,
            period: _selectedDuesMonth,
          );
        }
      } catch (e) {
        AppLogger.error(
          'recordHomeownerPayment backend sync error',
          tag: 'ReconciliationController',
          error: e,
        );
        return;
      }
    }

    final flatIndex = _flatsList.indexWhere(
      (f) => f.unitNo == unitNo && isSameBlock(f.block, block),
    );
    Decimal clearedDebt = Decimal.zero;
    Decimal advanceCredit = Decimal.zero;

    if (flatIndex != -1) {
      final flat = _flatsList[flatIndex];
      if (!flat.isPaid && flat.amountDue > Decimal.zero) {
        if (amount >= flat.amountDue) {
          clearedDebt = flat.amountDue;
          advanceCredit = amount - flat.amountDue;
          final updated = flat.copyWith(
            isPaid: true,
            daysOverdue: 0,
            advanceBalance: flat.advanceBalance + advanceCredit,
            paidDateStr: paymentMethod == 'CREDIT_CARD'
                ? 'Kredi Kartı (3D Secure)'
                : 'FAST / Havale',
          );
          _flatsList[flatIndex] = updated;
          final counts = summarizeFlats(_flatsList);
          _collectionSummary = _collectionSummary.copyWith(
            paidUnitsCount: _collectionSummary.paidUnitsCount + 1,
            overdueUnitsCount: counts.overdueUnitsCount,
            unpaidUnitsCount: counts.unpaidUnitsCount,
            totalCollected: _collectionSummary.totalCollected + clearedDebt,
            totalAdvanceBalance:
                _collectionSummary.totalAdvanceBalance + advanceCredit,
            totalOverdueWithInterest:
                _collectionSummary.totalOverdueAmount > clearedDebt
                ? _collectionSummary.totalOverdueAmount - clearedDebt
                : Decimal.zero,
          );

          for (final monthList in _monthlyFlats.values) {
            final mIdx = monthList.indexWhere(
              (f) => f.unitNo == unitNo && isSameBlock(f.block, block),
            );
            if (mIdx != -1) {
              monthList[mIdx] = updated;
            }
          }
        } else {
          clearedDebt = amount;
          final updated = flat.copyWith(amountDue: flat.amountDue - amount);
          _flatsList[flatIndex] = updated;
          _collectionSummary = _collectionSummary.copyWith(
            totalCollected: _collectionSummary.totalCollected + amount,
            totalOverdueWithInterest:
                _collectionSummary.totalOverdueAmount > amount
                ? _collectionSummary.totalOverdueAmount - amount
                : Decimal.zero,
          );

          for (final monthList in _monthlyFlats.values) {
            final mIdx = monthList.indexWhere(
              (f) => f.unitNo == unitNo && isSameBlock(f.block, block),
            );
            if (mIdx != -1) {
              monthList[mIdx] = updated;
            }
          }
        }
      } else {
        // No debt: full amount is advance payment
        advanceCredit = amount;
      }
    } else {
      advanceCredit = amount;
    }

    if (advanceCredit > Decimal.zero) {
      _creditUnitAdvance(block, unitNo, advanceCredit);
    }

    // Optimistically update resident dues list for active unit
    if (_activeUnit.unitNo == unitNo && _activeUnit.block == block) {
      if (clearedDebt > Decimal.zero) {
        _duesList = _duesList.map((d) {
          if (clearedDebt >= d.totalAmount) {
            return d.copyWith(
              status: DebtStatus.paid,
              totalAmount: Decimal.zero,
              delayPenalty: Decimal.zero,
              daysOverdue: 0,
            );
          } else {
            return d.copyWith(totalAmount: d.totalAmount - clearedDebt);
          }
        }).toList();
      }
    }

    final txTitle = isCard
        ? (clearedDebt > Decimal.zero
              ? 'Kart ile Aidat Ödemesi'
              : 'Kart ile Avans Yükleme')
        : (clearedDebt > Decimal.zero
              ? 'FAST ile Aidat Ödemesi'
              : 'FAST ile Avans Yükleme');

    final txSubtitle =
        advanceCredit > Decimal.zero && clearedDebt > Decimal.zero
        ? '${formatTry(clearedDebt)} borç kapatıldı • ${formatTry(advanceCredit)} avans bakiyenize aktarıldı'
        : (clearedDebt > Decimal.zero
              ? 'Aidat borcu başarıyla kapatıldı'
              : 'Aktif borç bulunmuyor • Avans bakiyenize aktarıldı');

    final tempTxId = 'draft-${_accountTransactions.length + 1}';
    _accountTransactions.insert(
      0,
      AccountTransactionItem(
        id: tempTxId,
        title: txTitle,
        subtitle: txSubtitle,
        amount: amount,
        date: 'Bugün',
        isCredit: true,
      ),
    );

    notify();
  }

  void clearReconciliationSuccess() {
    _reconciliationSuccessMessage = null;
    notify();
  }

  String? _notificationSummaryOf(http.Response response) {
    try {
      final body = json.decode(utf8.decode(response.bodyBytes));
      final summary = body is Map ? body['notification_summary']?.toString() : null;
      return summary == null || summary.isEmpty ? null : summary;
    } on FormatException catch (e) {
      AppLogger.warn(
        'Unreadable reconciliation response',
        tag: 'ReconciliationController',
        error: e,
      );
      return null;
    }
  }

  Future<void> _reportRefusedConfirmation(http.Response response) async {
    final detail = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    final reason = response.statusCode == 409
        ? 'Bu banka hareketi daha önce işlenmiş veya başka bir kayıtla çakışıyor.'
        : 'Sunucu onayı reddetti (${response.statusCode}).';
    _reconciliationErrorMessage = detail.isEmpty
        ? 'Onaylanamadı. $reason'
        : 'Onaylanamadı. $reason Sunucu yanıtı: $detail';
    notify();
    // Lines settled before the failing one are recorded; show them as such.
    if (RegExp(r'\([1-9]\d* line\(s\) settled').hasMatch(detail)) {
      final siteId = _currentManagedSite?.id ?? _activeUnit.siteId;
      await fetchSiteManagerOverview(siteId: siteId, period: _selectedDuesMonth);
      await fetchReconciliationQueue(siteId);
    }
  }
}
