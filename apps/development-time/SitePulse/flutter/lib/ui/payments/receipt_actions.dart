import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../components/sp_dialog_pages.dart';
import '../components/step_up_prompt.dart';

import 'package:sitepulse_domain/domain/errors/app_exception.dart';

import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';

import 'package:sitepulse_domain/domain/repositories/payments_phase2_repository.dart';
import 'package:sitepulse/repository_registry.dart';
import 'package:sitepulse/platform_env.dart';
import 'package:sitepulse/ui/design_system/sp_feedback.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

import '../../testing/test_id.dart';
import '../../l10n/app_strings.dart';
import '../../l10n/occupancy_strings.dart';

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
      saved
          ? '$receiptNumber.pdf indirildi.'
          : 'PDF indirme bu platformda desteklenmiyor.',
      saved ? ToastKind.success : ToastKind.warning,
    );
  } catch (e) {
    SpToast.showOn(
      messenger,
      'Makbuz PDF alınamadı: ${AppStrings.userErrorMessage(e)}',
      ToastKind.error,
    );
  }
}

/// The file name the server gives the statement of [asOf].
String statementPdfFileName(DateTime? asOf) => asOf == null
    ? 'hesap-ekstresi.pdf'
    : 'hesap-ekstresi-${DateFormat('yyyy-MM-dd').format(asOf)}.pdf';

/// Downloads the account statement of [unitId] as a PDF (#1772).
Future<void> downloadStatementPdf(
  BuildContext context,
  String unitId, {
  DateTime? asOf,
  PaymentsPhase2Repository? repository,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final repo = repository ?? RepositoryRegistry.paymentsPhase2();
  try {
    final bytes = await repo.statementPdf(unitId);
    final saved = downloadBytes(
      statementPdfFileName(asOf),
      bytes,
      'application/pdf',
    );
    SpToast.showOn(
      messenger,
      saved
          ? '${statementPdfFileName(asOf)} indirildi.'
          : 'PDF indirme bu platformda desteklenmiyor.',
      saved ? ToastKind.success : ToastKind.warning,
    );
  } catch (e) {
    SpToast.showOn(messenger, 'Ekstre PDF alınamadı: ${AppStrings.userErrorMessage(e)}', ToastKind.error);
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
          testId(
            'reverse_reason_input',
            TextFormField(
              textInputAction: TextInputAction.done,
              controller: reasonCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Gerekçe (zorunlu)',
                border: OutlineInputBorder(),
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Vazgeç'),
        ),
        testId(
          'reverse_confirm_button',
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.dangerFill,
              foregroundColor: Colors.white,
            ),
            child: const Text('İptal et'),
          ),
        ),
      ],
    ),
  );
  final reason = reasonCtrl.text.trim();
  reasonCtrl.dispose();
  if (confirmed != true || !context.mounted) return null;
  final messenger = ScaffoldMessenger.of(context);
  final repo = repository ?? RepositoryRegistry.paymentsPhase2();
  try {
    String number;
    try {
      number = await repo.reverseReceipt(receiptNumber, reason, siteId: siteId);
    } on ApiException catch (e) {
      if (e.code != 'STEP_UP_REQUIRED' || !context.mounted) rethrow;
      final verified = await showStepUpPrompt(
        context,
        reason: 'Makbuz iptali geri alınamaz. Devam etmek için şifrenizi doğrulayın.',
      );
      if (!verified) return null;
      number = await repo.reverseReceipt(receiptNumber, reason, siteId: siteId);
    }
    SpToast.showOn(
      messenger,
      '$receiptNumber iptal edildi: $number',
      ToastKind.success,
    );
    return number;
  } catch (e) {
    SpToast.showOn(
      messenger,
      'İptal edilemedi: ${AppStrings.userErrorMessage(e)}',
      ToastKind.error,
    );
    return null;
  }
}

/// Shown instead of the self-service actions to a role that only reads.
class ReadOnlyStatementNote extends StatelessWidget {
  const ReadOnlyStatementNote({super.key});

  @override
  Widget build(BuildContext context) => testId(
    'statement_read_only_note',
    const SpGuidanceCard(
      icon: Icons.visibility_outlined,
      title: OccupancyStrings.readOnlyStatementTitle,
      message: OccupancyStrings.readOnlyStatementMessage,
    ),
  );
}
