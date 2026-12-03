import 'package:flutter/painting.dart';

/// Text-style settings shared across the app.
abstract final class SpTypography {
  /// Equal-width digits, so currency amounts line up from row to row. The theme
  /// applies it to every text style; add it by hand only to a style that does
  /// not inherit from the theme (`inherit: false`, a bare `RichText` or a
  /// `TextPainter`).
  static const List<FontFeature> tabularFigures = [FontFeature.tabularFigures()];
}

/// Font-size tokens for screens that set a size explicitly (prefer the theme's
/// text styles). Sizes never go below the 12 px floor.
abstract final class SpFontSize {
  /// Secondary lines, captions, chips.
  static const double caption = 12;

  /// Body text in dense cards and lists.
  static const double body = 13;

  /// Section headings inside a page.
  static const double title = 15;
}
