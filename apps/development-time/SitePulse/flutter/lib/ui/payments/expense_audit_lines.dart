import 'package:intl/intl.dart';
import 'package:sitepulse_domain/domain/models/payments_phase3_models.dart';

/// Who signed an expense, what is still missing, and why it was rejected.
List<String> expenseAuditLines(ExpenseItem expense) {
  String stamp(DateTime? at) => at == null
      ? ''
      : ' · ${DateFormat('dd.MM.yyyy HH:mm').format(at.toLocal())}';
  final missing = [
    if (expense.needsManager) 'yönetici onayı',
    if (expense.needsAuditor) 'denetçi onayı',
  ];
  return [
    for (final signature in expense.signatures)
      'Onaylayan: ${signature.name} (${signature.role == 'AUDITOR' ? 'Denetçi' : 'Yönetici'}${signature.selfApproved ? ', tek yönetici onayı' : ''})${stamp(signature.signedAt)}',
    if (expense.status == 'PENDING_APPROVAL' && missing.isNotEmpty)
      'Bekleniyor: ${missing.join(', ')}',
    if (expense.status == 'REJECTED' && expense.rejectionReason != null)
      'Reddeden: ${expense.rejectedByName ?? 'bilinmiyor'}${stamp(expense.rejectedAt)} · Gerekçe: ${expense.rejectionReason}',
  ];
}
