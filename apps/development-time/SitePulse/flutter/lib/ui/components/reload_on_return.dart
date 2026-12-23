import 'package:flutter/material.dart';

/// Reports the pages pushed over a [ReloadOnReturn]; register it on the
/// navigator that hosts one. Popups (menus, dropdowns, sheets) are not pages.
final reloadRouteObserver = RouteObserver<PageRoute<dynamic>>();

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

class _ReloadOnReturnState extends State<ReloadOnReturn> with RouteAware {
  late final AppLifecycleListener _lifecycle;
  bool _coveredByPage = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        // A covered home reloads when the page over it closes.
        if (!_coveredByPage) widget.onReload();
      },
    );
    widget.onReload();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute) reloadRouteObserver.subscribe(this, route);
  }

  @override
  void didPushNext() => _coveredByPage = true;

  @override
  void didPopNext() {
    _coveredByPage = false;
    widget.onReload();
  }

  @override
  void dispose() {
    reloadRouteObserver.unsubscribe(this);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
