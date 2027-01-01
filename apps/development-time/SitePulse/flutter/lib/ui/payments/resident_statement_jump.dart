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
