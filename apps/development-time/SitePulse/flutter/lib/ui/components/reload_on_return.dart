import 'package:flutter/material.dart';

/// Calls [onReload] when [child] is opened, when the page covering its route is
/// closed, and when the app (or browser tab) comes back to the foreground.
class ReloadOnReturn extends StatefulWidget {
  final VoidCallback onReload;
  final Widget child;

  const ReloadOnReturn({
    super.key,
    required this.onReload,
    required this.child,
  });

  @override
  State<ReloadOnReturn> createState() => _ReloadOnReturnState();
}

class _ReloadOnReturnState extends State<ReloadOnReturn> {
  late final AppLifecycleListener _lifecycle;
  bool? _wasCurrent;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => widget.onReload());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    if (_wasCurrent == null || (isCurrent && _wasCurrent == false)) {
      widget.onReload();
    }
    _wasCurrent = isCurrent;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
