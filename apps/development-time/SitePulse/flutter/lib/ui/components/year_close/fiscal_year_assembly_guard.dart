part of 'fiscal_year_page.dart';

/// Confirms the irreversible Y4 lock before the assembly decision is sent.
Future<bool> confirmAssemblyYearLock(BuildContext context, int year) async {
  final confirmed = await AppFullscreenPage.pushConfirmation(
    context: context,
    title: 'Yılı kilitlemeyi onaylayın',
    message:
        '$year mali yılı ve tüm ayları kalıcı olarak kilitlenecek. '
        'Bu işlem geri alınamaz.',
    confirmLabel: 'Onayla ve kilitle',
    confirmId: 'confirm_assembly_lock',
    cancelId: 'cancel_assembly_lock',
  );
  return confirmed == true;
}
