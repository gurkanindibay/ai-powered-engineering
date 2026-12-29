import 'package:flutter/material.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_icons.dart';

import 'package:sitepulse_domain/domain/errors/app_exception.dart';
import '../../l10n/app_strings.dart';

import 'package:sitepulse_design_system/ui/theme/app_theme.dart';
import '../components/app_fullscreen_page.dart';

/// Kind of a transient message. Each kind has its own icon and fill so that an
/// error never looks like a success (status is never shown by colour alone).
enum ToastKind { success, info, warning, error }

extension ToastKindStyle on ToastKind {
  Color get fill => switch (this) {
    ToastKind.success => AppColors.successFill,
    ToastKind.info => AppColors.infoFill,
    ToastKind.warning => AppColors.warningFill,
    ToastKind.error => AppColors.dangerFill,
  };

  IconData get icon => switch (this) {
    ToastKind.success => Icons.check_circle_rounded,
    ToastKind.info => SpIcons.info,
    ToastKind.warning => Icons.warning_rounded,
    ToastKind.error => Icons.error_rounded,
  };

  /// Screen-reader prefix so the kind is announced, not only seen.
  String get spokenPrefix => switch (this) {
    ToastKind.success => 'Başarılı',
    ToastKind.info => 'Bilgi',
    ToastKind.warning => 'Uyarı',
    ToastKind.error => 'Hata',
  };
}

/// The newest snackbar is an error, which stays until it is dismissed.
bool _errorShown = false;

/// That error was built in this frame, so it belongs to the current step.
bool _errorIsFresh = false;

/// Any toast built via [spSnackBar] may currently be visible.
bool _toastShown = false;

/// That toast was built in this frame, so it belongs to the current step.
bool _toastIsFresh = false;

/// Whether an error toast from an earlier step may still be on screen.
bool get hasStaleErrorToast => _errorShown && !_errorIsFresh;

/// Whether any toast from an earlier step may still be on screen.
bool get hasStaleToast => _toastShown && !_toastIsFresh;

/// Removes an earlier step's error toast once that step has succeeded or the
/// user has left its screen (#2090). A message raised just now is kept.
void dismissStaleErrorToast(ScaffoldMessengerState messenger) {
  if (!hasStaleErrorToast || !messenger.mounted) return;
  _errorShown = false;
  _toastShown = false;
  messenger.removeCurrentSnackBar();
}

/// Removes any toast from an earlier step when navigating away or switching
/// context. A message raised in the current frame is kept.
void dismissStaleToast(ScaffoldMessengerState messenger) {
  if (!hasStaleToast || !messenger.mounted) return;
  _errorShown = false;
  _toastShown = false;
  messenger.removeCurrentSnackBar();
}

/// Clears all active snackbars and material banners on tab/screen switches.
void clearFeedback(ScaffoldMessengerState? messenger) {
  _errorShown = false;
  _toastShown = false;
  if (messenger == null || !messenger.mounted) return;
  messenger
    ..clearSnackBars()
    ..clearMaterialBanners();
}

/// Clears stale error toasts and banners when a page is opened or closed. The
/// app's own declarative pages (sign-in, home) are left alone, so a notice
/// raised while entering them survives.
class StaleFeedbackObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _clear(route, previousRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _clear(route, previousRoute);

  void _clear(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null || route.settings is Page) return;
    final staleError = hasStaleErrorToast;
    final staleToast = hasStaleToast;
    // Navigator updates can run during a build; change the messenger after it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = navigator?.context;
      if (context == null || !context.mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger == null) return;
      messenger.clearMaterialBanners();
      if (_toastIsFresh) return;
      if (staleError) {
        dismissStaleErrorToast(messenger);
      } else if (staleToast) {
        dismissStaleToast(messenger);
      }
    });
  }
}

/// Builds a snackbar in the house style.
///
/// Success and info messages close after 4 seconds; warnings after 6; errors
/// stay until the user dismisses them (close icon) or acts on them.
SnackBar spSnackBar({
  required ToastKind kind,
  required Widget content,
  Duration? duration,
  SnackBarAction? action,
  SnackBarBehavior? behavior,
}) {
  final resolvedDuration =
      duration ??
      switch (kind) {
        ToastKind.success || ToastKind.info => const Duration(seconds: 4),
        ToastKind.warning => const Duration(seconds: 6),
        ToastKind.error => const Duration(days: 1),
      };
  _toastShown = true;
  _toastIsFresh = true;
  WidgetsBinding.instance.addPostFrameCallback((_) => _toastIsFresh = false);
  _errorShown = kind == ToastKind.error;
  if (_errorShown) {
    _errorIsFresh = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _errorIsFresh = false);
  }
  final rawMessage = content is Text ? content.data : null;
  final message = kind == ToastKind.error && rawMessage != null
      ? AppStrings.localizeBackendMessage(rawMessage)
      : rawMessage;
  final resolvedContent = message != rawMessage && content is Text
      ? Text(message!, style: content.style)
      : content;
  return SnackBar(
    backgroundColor: kind.fill,
    duration: resolvedDuration,
    behavior: behavior,
    action: action,
    showCloseIcon:
        kind == ToastKind.error ||
        resolvedDuration > const Duration(seconds: 6),
    closeIconColor: AppColors.onFill,
    content: Semantics(
      liveRegion: true,
      label: message == null ? null : '${kind.spokenPrefix}: $message',
      child: ExcludeSemantics(
        excluding: message != null,
        child: Row(
          children: [
            Icon(kind.icon, color: AppColors.onFill, size: 20),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: DefaultTextStyle.merge(
                style: const TextStyle(
                  color: AppColors.onFill,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
                child: resolvedContent,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

const _errorWords = [
  'hata',
  'başarısız',
  'geçersiz',
  'zorunlu',
  'bulunamadı',
  'yapılamadı',
  'edilemedi',
  'alınamadı',
  'reddedildi',
  'eşleşmiyor',
  'olmalı',
  'giriniz',
  'girin',
  'seçiniz',
  'lütfen',
  'error',
  'failed',
  'yetkisiz',
];
const _warningWords = ['uyarı', 'dikkat', 'çevrimdışı', 'bekl'];

/// Picks a [ToastKind] from the wording of a controller message that carries no
/// kind of its own. Call sites that know the outcome use [SpToast] directly.
ToastKind inferToastKind(String message) {
  final text = message.toLowerCase();
  if (_errorWords.any(text.contains)) return ToastKind.error;
  if (_warningWords.any(text.contains)) return ToastKind.warning;
  if (text.contains('başarı') ||
      text.contains('kaydedildi') ||
      text.contains('oluşturuldu') ||
      text.contains('kopyalandı') ||
      text.contains('gönderildi') ||
      text.contains('eklendi') ||
      text.contains('güncellendi') ||
      text.contains('yayınlandı') ||
      text.contains('silindi') ||
      text.contains('onaylandı')) {
    return ToastKind.success;
  }
  return ToastKind.info;
}

/// One-line helpers: `SpToast.success(context, 'Kaydedildi')`.
class SpToast {
  const SpToast._();

  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? show(
    BuildContext context,
    String message,
    ToastKind kind, {
    SnackBarAction? action,
  }) => showOn(ScaffoldMessenger.of(context), message, kind, action: action);

  /// Same as [show] for a messenger captured before an async gap.
  ///
  /// Uses [ScaffoldMessengerState.removeCurrentSnackBar] rather than
  /// `hideCurrentSnackBar` so persistent error snackbars do not block or delay
  /// replacement toasts.
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showOn(
    ScaffoldMessengerState messenger,
    String message,
    ToastKind kind, {
    SnackBarAction? action,
  }) {
    if (!messenger.mounted) return null;
    messenger.removeCurrentSnackBar();
    return messenger.showSnackBar(
      spSnackBar(kind: kind, content: Text(message), action: action),
    );
  }

  static void success(BuildContext context, String message) =>
      show(context, message, ToastKind.success);
  static void info(BuildContext context, String message) =>
      show(context, message, ToastKind.info);
  static void warning(BuildContext context, String message) =>
      show(context, message, ToastKind.warning);
  static void error(
    BuildContext context,
    String message, {
    SnackBarAction? action,
  }) => show(context, message, ToastKind.error, action: action);

  /// Shows an error toast from an exception or error object, translating
  /// known [AppException] error codes to user-friendly messages.
  static void exception(
    BuildContext context,
    Object error, {
    SnackBarAction? action,
  }) {
    final message = AppStrings.userErrorMessage(error);
    SpToast.error(context, message, action: action);
  }
}

/// Full-screen confirmation page that names the object and the consequence.
///
/// Adapter over [AppFullscreenPage.pushConfirmation], the one confirmation
/// implementation. Cancel sits left of confirm in the sticky bottom bar; a
/// destructive confirm uses the danger fill. Back counts as cancel.
Future<bool> showSpConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = AppStrings.cancel,
  bool destructive = false,
  String? confirmKey,
}) async {
  final result = await AppFullscreenPage.pushConfirmation(
    context: context,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
    cancelLabel: cancelLabel,
    confirmColor: destructive ? AppColors.dangerFill : AppColors.primaryFill,
    icon: destructive
        ? Icons.warning_amber_rounded
        : Icons.help_outline_rounded,
    iconColor: destructive ? AppColors.accentRed : AppColors.accentCyan,
    cancelId: 'btn_confirm_cancel',
    confirmId: confirmKey ?? 'btn_confirm_ok',
  );
  return result ?? false;
}
