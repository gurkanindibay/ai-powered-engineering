import 'dart:async';

import 'package:flutter/material.dart';

/// The sub-view named by the URL below a role's home page, e.g. `ledger` in
/// `/auditor/ledger`. Writing the value changes the URL; the router writes it
/// on deep links and browser back/forward.
class SubViewScope extends InheritedWidget {
  const SubViewScope({super.key, required this.view, required super.child});

  final ValueNotifier<String?> view;

  static ValueNotifier<String?>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SubViewScope>()?.view;

  @override
  bool updateShouldNotify(SubViewScope oldWidget) => view != oldWidget.view;
}

/// Ties a pushed page to the sub-view [path]: [open] runs whenever the URL
/// names it. Without a [SubViewScope] the trigger simply calls [open].
class SubViewPage extends StatefulWidget {
  const SubViewPage({
    super.key,
    required this.path,
    required this.open,
    required this.builder,
    this.nested = false,
    this.fallback,
  });

  final String path;
  final Future<void> Function() open;
  final Widget Function(BuildContext context, VoidCallback trigger) builder;

  /// Whether the page also stays open for deeper URLs (`path/...`).
  final bool nested;

  /// The sub-view below this page when it was opened by URL alone.
  final String? fallback;

  @override
  State<SubViewPage> createState() => _SubViewPageState();
}

class _SubViewPageState extends State<SubViewPage> {
  ValueNotifier<String?>? _view;
  String? _previous;
  bool _open = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final view = SubViewScope.maybeOf(context);
    if (view == _view) return;
    _view?.removeListener(_sync);
    _view = view?..addListener(_sync);
    _sync();
  }

  @override
  void dispose() {
    _view?.removeListener(_sync);
    super.dispose();
  }

  bool _matches(String? value) =>
      value == widget.path ||
      (widget.nested && value != null && value.startsWith('${widget.path}/'));

  void _sync() {
    if (_open || !_matches(_view?.value)) return;
    _open = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_run()));
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> _run() async {
    final view = _view;
    try {
      if (mounted) await widget.open();
    } finally {
      _open = false;
      if (view != null && _matches(view.value)) {
        view.value = _previous ?? widget.fallback;
      }
    }
  }

  void _trigger() {
    final view = _view;
    if (view == null) {
      unawaited(widget.open());
      return;
    }
    _previous = view.value;
    view.value = widget.path;
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _trigger);
}
