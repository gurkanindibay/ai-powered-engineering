part of 'resident_statement_page.dart';

extension _ResidentStatementJump on _ResidentStatementPageState {
  void _jumpTo(GlobalKey key) {
    final target = key.currentContext;
    if (target != null) Scrollable.ensureVisible(target, alignment: 0.05);
  }
}

extension _ResidentStatementSubtitle on _ResidentStatementPageState {
  String get _effectiveSubtitle {
    final raw = widget.subtitle.trim();
    if (raw.isEmpty || raw.endsWith('D:0')) {
      return _loadedUnitLabel ?? (raw.endsWith('D:0') ? '' : raw);
    }
    return raw;
  }
}

Widget _statementLine(
  BuildContext context,
  String label,
  Decimal amount, {
  bool bold = false,
  String? id,
}) {
  final row = Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        runAlignment: WrapAlignment.spaceBetween,
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        children: [
          Text(
            label,
            style: TextStyle(
              color: AppColors.textSecondary(context),
              fontSize: SpFontSize.body,
            ),
          ),
          Text(
            formatTry(amount),
            style: TextStyle(
              color: AppColors.textPrimary(context),
              fontSize: SpFontSize.body,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    ),
  );
  return id == null
      ? row
      : testId(id, row, label: '$label ${formatTry(amount)}');
}
