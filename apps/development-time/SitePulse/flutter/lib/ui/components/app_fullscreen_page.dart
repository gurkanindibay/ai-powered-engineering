import '../../testing/test_id.dart';
import 'package:flutter/material.dart';
import '../../l10n/app_strings.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

/// Papara-Style Full-Screen Page Component for SitePulse.
///
/// Mandated by SitePulse UX Guidelines:
/// Mobile interactions must NOT use floating center popups or partial bottom
/// sheets that feel like popups. In line with modern fintech UX (e.g. Papara),
/// all interactions, forms, breakdowns, and flows open in a dedicated full-screen
/// page (`Scaffold`), and upon completion or dismissal return cleanly to the
/// calling screen.
class AppFullscreenPage extends StatelessWidget {

  final String title;
  final String? subtitle;

  /// More than one makes the toolbar taller, so that the subtitle can wrap.
  final int subtitleMaxLines;
  final Widget? icon;
  final Widget? leading;
  final List<Widget>? actions;
  final Widget child;
  final Widget? bottomBar;
  final double maxWidth;
  final bool resizeToAvoidBottomInset;
  final bool isScrollable;

  const AppFullscreenPage({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleMaxLines = 1,
    this.icon,
    this.leading,
    this.actions,
    required this.child,
    this.bottomBar,
    this.maxWidth = 640,
    this.resizeToAvoidBottomInset = true,
    this.isScrollable = true,
  });

  /// Pushes an [AppFullscreenPage] onto the navigation stack with a smooth
  /// modal transition, returning to the caller screen upon completion.
  static Future<T?> push<T>({
    required BuildContext context,
    required WidgetBuilder builder,
  }) {
    return Navigator.push<T>(
      context,
      MaterialPageRoute<T>(
        builder: builder,
        fullscreenDialog: true,
      ),
    );
  }

  /// Builds a sticky bottom action bar tailored for Papara-style full screen pages.
  /// When [maxWidth] is set, the buttons are centered within that width so they
  /// stay aligned with the page body on wide viewports instead of stretching
  /// edge-to-edge.
  static Widget buildBottomBar({
    required BuildContext context,
    required List<Widget> children,
    List<int>? flexes,
    double? maxWidth,
  }) {
    final content = children.length == 1
        ? SizedBox(
            width: double.infinity,
            child: children.first,
          )
        // Three buttons side by side break their labels mid-word on a
        // phone, so there they stack.
        : children.length > 2 &&
              MediaQuery.sizeOf(context).width < AppBreakpoints.medium
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < children.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                children[i],
              ],
            ],
          )
        : Row(
            children: [
              for (int i = 0; i < children.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(flex: flexes?[i] ?? 1, child: children[i]),
              ],
            ],
          );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        border: Border(top: BorderSide(color: AppColors.border(context))),
      ),
      child: SafeArea(
        top: false,
        child: maxWidth == null
            ? content
            : Align(
                alignment: Alignment.center,
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: content,
                ),
              ),
      ),
    );
  }

  /// Displays a full-screen confirmation page (e.g. for deletions or password resets)
  /// in Papara-style and returns true if confirmed.
  ///
  /// This is the single confirmation implementation; `showSpConfirmDialog`
  /// (sp_feedback.dart) is a thin adapter over it. [cancelId] / [confirmId]
  /// are the automation ids and widget keys of the two buttons.
  static Future<bool?> pushConfirmation({
    required BuildContext context,
    required String title,
    required String message,
    String confirmLabel = 'Onayla',
    String cancelLabel = AppStrings.cancel,
    Color confirmColor = AppColors.dangerFill,
    IconData icon = Icons.warning_amber_rounded,
    Color iconColor = AppColors.accentRed,
    String cancelId = 'btn_confirmation_cancel',
    String confirmId = 'btn_confirmation_confirm',
  }) {
    return push<bool>(
      context: context,
      builder: (ctx) {
        // Desktop: a narrow column with the actions right under the message,
        // instead of buttons stretched along the bottom of an empty page.
        final wide = MediaQuery.sizeOf(ctx).width >= AppBreakpoints.medium;
        final actions = Row(
          children: [
            Expanded(
              child: testId(cancelId, OutlinedButton(
                key: Key(cancelId),
                onPressed: () => Navigator.pop(ctx, false),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  side: BorderSide(color: AppColors.border(ctx)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(
                  cancelLabel,
                  style: TextStyle(color: AppColors.textPrimary(ctx), fontWeight: FontWeight.w600),
                ),
              )),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: testId(confirmId, ElevatedButton(
                key: Key(confirmId),
                onPressed: () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: confirmColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                ),
                child: Text(
                  confirmLabel,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              )),
            ),
          ],
        );
        return AppFullscreenPage(
          title: title,
          leading: IconButton(
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              color: AppColors.textPrimary(ctx),
              size: 20,
            ),
            tooltip: AppStrings.back,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          maxWidth: wide ? 520 : 640,
          bottomBar: wide
              ? null
              : Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  decoration: BoxDecoration(
                    color: AppColors.surface(ctx),
                    border: Border(top: BorderSide(color: AppColors.border(ctx))),
                  ),
                  child: SafeArea(top: false, child: actions),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 20),
              Center(
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: iconColor, size: 36),
                ),
              ),
              const SizedBox(height: 24),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.surface(ctx),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border(ctx)),
                ),
                child: Text(
                  message,
                  style: TextStyle(
                    color: AppColors.textPrimary(ctx),
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
              ),
              if (wide) ...[const SizedBox(height: 24), actions],
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Long page titles wrap on phones instead of being cut off.
    final titleLines = MediaQuery.sizeOf(context).width < AppBreakpoints.phone && title.length > 26 ? 2 : 1;
    return Scaffold(
      backgroundColor: AppColors.background(context),
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      appBar: AppBar(
        backgroundColor: AppColors.surface(context),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        toolbarHeight: subtitle != null && (subtitleMaxLines > 1 || titleLines > 1)
            ? 40.0 + 16.0 * subtitleMaxLines + (titleLines - 1) * 24.0
            : null,
        leading: leading ??
            IconButton(
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                color: AppColors.textPrimary(context),
                size: 20,
              ),
              tooltip: AppStrings.back,
              onPressed: () => Navigator.pop(context),
            ),
        title: Row(
          children: [
            if (icon != null) ...[
              icon!,
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: AppColors.textPrimary(context),
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: titleLines,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        color: AppColors.textSecondary(context),
                        fontSize: 12,
                      ),
                      maxLines: subtitleMaxLines,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        actions: actions,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: AppColors.border(context), height: 1),
        ),
      ),
      bottomNavigationBar: bottomBar,
      body: SafeArea(
        child: isScrollable
            ? SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.screenGutter),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: child,
                  ),
                ),
              )
            : Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.screenGutter),
                    child: child,
                  ),
                ),
              ),
      ),
    );
  }
}
