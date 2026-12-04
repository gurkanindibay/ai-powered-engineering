import 'package:flutter/material.dart';

import '../components/sp_dialog_pages.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';

import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/platform_env.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../../testing/test_id.dart';

/// Downloads a receipt as PDF (the backend renders it with its verification QR code).
Future<void> downloadReceiptPdf(
  BuildContext context,
  String receiptNumber, {
  String? siteId,
  PaymentsPhase2Repository? repository,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final repo = repository ?? RepositoryRegistry.paymentsPhase2();
  try {
    final bytes = await repo.receiptPdf(receiptNumber, siteId: siteId);
    final saved = downloadBytes('$receiptNumber.pdf', bytes, 'application/pdf');
    SpToast.showOn(
      messenger,
      saved ? '$receiptNumber.pdf indirildi.' : 'PDF indirme bu platformda desteklenmiyor.',
      saved ? ToastKind.success : ToastKind.warning,
    );
  } catch (e) {
    SpToast.showOn(messenger, 'Makbuz PDF alınamadı: $e', ToastKind.error);
  }
}

/// Asks for a reason and reverses a receipt (a collection or a virman). Returns the
/// reversal receipt number, or null when cancelled or refused.
Future<String?> reverseReceiptWithReason(
  BuildContext context,
  String receiptNumber, {
  String? siteId,
  PaymentsPhase2Repository? repository,
}) async {
  final reasonCtrl = TextEditingController();
  final confirmed = await showSpPage<bool>(
    context: context,
    builder: (ctx) => SpAlertPage(
      title: const Text('Makbuzu iptal et'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$receiptNumber için ters kayıt (İAD) makbuzu düzenlenir; mahsup edilen borçlar yeniden açılır. '
            'Virman makbuzunda tutar avans bakiyesine geri alınır.',
            style: const TextStyle(fontSize: SpFontSize.body),
          ),
          const SizedBox(height: 12),
          testId('reverse_reason_input', TextFormField(
            textInputAction: TextInputAction.done,
            controller: reasonCtrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Gerekçe (zorunlu)', border: OutlineInputBorder()),
          )),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
        testId('reverse_confirm_button', ElevatedButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.dangerFill, foregroundColor: Colors.white),
          child: const Text('İptal et'),
        )),
      ],
    ),
  );
  final reason = reasonCtrl.text.trim();
  reasonCtrl.dispose();
  if (confirmed != true || !context.mounted) return null;
  final messenger = ScaffoldMessenger.of(context);
  final repo = repository ?? RepositoryRegistry.paymentsPhase2();
  try {
    final number = await repo.reverseReceipt(receiptNumber, reason, siteId: siteId);
    SpToast.showOn(messenger, '$receiptNumber iptal edildi: $number', ToastKind.success);
    return number;
  } catch (e) {
    SpToast.showOn(messenger, 'İptal edilemedi: $e', ToastKind.error);
    return null;
  }
}
