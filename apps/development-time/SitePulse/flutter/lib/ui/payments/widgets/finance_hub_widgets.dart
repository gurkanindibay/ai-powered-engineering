import 'package:flutter/material.dart';
import 'package:decimal/decimal.dart';
import 'package:sitepulse/l10n/app_strings.dart';
import '../../../testing/test_id.dart';
import 'package:sitepulse_design_system/ui/design_system/money_formatter.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_guidance_card.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_tone.dart';
import 'package:sitepulse_design_system/ui/design_system/sp_typography.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

/// Loads one section and shows a skeleton, an error or the content.
class FinanceHubLoader<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext, T) build;
  const FinanceHubLoader({super.key, required this.load, required this.build});

  @override
  State<FinanceHubLoader<T>> createState() => _FinanceHubLoaderState<T>();
}

class _FinanceHubLoaderState<T> extends State<FinanceHubLoader<T>> {
  late final Future<T> _future = widget.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Padding(padding: EdgeInsets.all(AppSpacing.xl), child: Center(child: CircularProgressIndicator()));
          }
          if (snap.hasError) {
            return testId('finance_section_error', SpGuidanceCard(
              icon: Icons.error_outline,
              title: 'Veri alınamadı',
              message: AppStrings.userErrorMessage(snap.error),
              tone: SpTone.danger,
            ));
          }
          return widget.build(context, snap.data as T);
        },
      );
}

class FinanceHubAction {
  final String id;
  final String label;
  final VoidCallback onTap;
  const FinanceHubAction(this.id, this.label, this.onTap);
}

/// One record: title, details, optional amount and status, and its actions.
class FinanceHubRow extends StatelessWidget {
  final String id;
  final String title;
  final String subtitle;
  final Decimal? amount;
  final Widget? badge;
  final List<FinanceHubAction> actions;
  final VoidCallback? onTap;

  const FinanceHubRow({super.key, this.onTap, required this.id, required this.title, required this.subtitle, this.amount, this.badge, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    final card = Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.card(context),
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: AppColors.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(title, style: TextStyle(color: AppColors.textPrimary(context), fontSize: SpFontSize.body, fontWeight: FontWeight.w700))),
            if (amount != null) Text(formatTry(amount!), style: TextStyle(color: AppColors.textPrimary(context), fontSize: SpFontSize.body, fontWeight: FontWeight.w600)),
            if (badge != null) ...[const SizedBox(width: AppSpacing.sm), badge!],
          ]),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(subtitle, style: TextStyle(color: AppColors.textSecondary(context), fontSize: SpFontSize.caption)),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(spacing: AppSpacing.sm, children: [
              for (final a in actions)
                testId(a.id, TextButton(key: Key(a.id), onPressed: a.onTap, child: Text(a.label))),
            ]),
          ],
        ],
      ),
    );
    return testId(id, onTap == null ? card : InkWell(key: Key(id), onTap: onTap, child: card));
  }
}

/// One row (or header) of the trial balance table; money never wraps.
class TrialBalanceLine extends StatelessWidget {
  const TrialBalanceLine({
    super.key,
    required this.code,
    required this.name,
    required this.figures,
  });

  static const columns = ['Borç', 'Alacak', 'Bakiye'];

  final String code;
  final String name;
  final List<String> figures;

  @override
  Widget build(BuildContext context) {
    final codeStyle = TextStyle(
      color: AppColors.textSecondary(context),
      fontSize: SpFontSize.caption,
    );
    final nameStyle = TextStyle(
      color: AppColors.textPrimary(context),
      fontSize: SpFontSize.body,
    );
    final figureStyle = TextStyle(
      color: AppColors.textPrimary(context),
      fontSize: SpFontSize.caption,
      fontWeight: FontWeight.w600,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= AppBreakpoints.compactList) {
            return Row(
              children: [
                SizedBox(width: 40, child: Text(code, style: codeStyle)),
                Expanded(flex: 2, child: Text(name, style: nameStyle)),
                for (final figure in figures)
                  Expanded(
                    child: Text(
                      figure,
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      softWrap: false,
                      style: figureStyle,
                    ),
                  ),
              ],
            );
          }
          // The column header row has no code and is not needed here.
          if (code.isEmpty) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('$code  $name', style: nameStyle),
              for (var i = 0; i < figures.length; i++)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(columns[i], style: codeStyle),
                    Text(
                      figures[i],
                      maxLines: 1,
                      softWrap: false,
                      style: figureStyle,
                    ),
                  ],
                ),
              const Divider(height: AppSpacing.md),
            ],
          );
        },
      ),
    );
  }
}
