part of 'resident_statement_page.dart';

extension _ResidentStatementJump on _ResidentStatementPageState {
  void _jumpTo(GlobalKey key) {
    final target = key.currentContext;
    if (target != null) Scrollable.ensureVisible(target, alignment: 0.05);
  }
}
