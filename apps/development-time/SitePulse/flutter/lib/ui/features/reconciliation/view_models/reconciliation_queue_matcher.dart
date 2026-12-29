import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart' show DateUtils;
import 'package:sitepulse_domain/domain/formatting/money_formatter.dart';
import 'package:sitepulse_domain/domain/models/dues_models.dart';
import 'package:sitepulse_domain/domain/text/block_code.dart';
import 'package:sitepulse_domain/domain/text/transaction_unit_hint.dart';
import 'package:sitepulse_domain/domain/validation/turkish_fold.dart';

final RegExp _ibanSepReg = RegExp(r'[\s\-_]');

String _normalizeIban(String value) =>
    value.replaceAll(_ibanSepReg, '').toUpperCase();

/// Builds reconciliation queue rows from parsed bank statement rows, preserving
/// stored matches/rejections and flagging duplicate transactions.
List<ReconciliationQueueItem> buildReconciliationQueueFromRows(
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
    final matched = matchReconciliationTransactionToRoster(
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

// NOTE(#1519): Client-side matching still duplicates the server matcher;
// consolidate onto the single server matcher in a follow-up to prevent drift.
ReconciliationQueueItem matchReconciliationTransactionToRoster({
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
              (matchedBlock == null || isSameBlockLabel(f.block, matchedBlock)))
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
            (matchedBlock == null || isSameBlockLabel(f.block, matchedBlock)))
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
