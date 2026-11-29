import 'package:flutter/widgets.dart';

/// Makes a custom tab, segment or filter chip announce itself to screen
/// readers as one button with its selected state ("Seçili"), the way the
/// Material `FilterChip`/`SegmentedButton` do.
Widget selectableSemantics({required bool selected, required Widget child}) {
  return MergeSemantics(
    child: Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: child,
    ),
  );
}

/// Makes a custom tappable container announce itself to screen readers as one
/// button, named by its visible text unless [label] adds context. Pass
/// [expanded] for a disclosure toggle.
Widget buttonSemantics({String? label, bool? expanded, required Widget child}) {
  return MergeSemantics(
    child: Semantics(
      button: true,
      label: label,
      expanded: expanded,
      child: child,
    ),
  );
}
