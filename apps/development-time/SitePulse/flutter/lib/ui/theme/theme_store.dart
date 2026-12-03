import 'dart:ui' show Brightness, PlatformDispatcher;
import 'package:flutter/material.dart' show ThemeMode, ValueNotifier;
import 'package:sitepulse_data/data/services/platform_env.dart';

/// Isolated observable theme preference and resolved light/dark mode.
///
/// Kept outside [DashboardController] notifications so theme changes and
/// unrelated domain updates do not trigger cross-domain rebuilds.
class ThemeStore extends ValueNotifier<ThemeMode> {
  static const themePreferenceKey = 'theme_mode';

  Brightness _platformBrightness;

  ThemeStore({
    ThemeMode? initialMode,
    Brightness? platformBrightness,
  })  : _platformBrightness =
            platformBrightness ?? PlatformDispatcher.instance.platformBrightness,
        super(initialMode ?? readSavedThemeMode());

  bool get isDarkMode =>
      value == ThemeMode.dark ||
      (value == ThemeMode.system && _platformBrightness == Brightness.dark);

  static ThemeMode readSavedThemeMode() {
    return switch (readPreference(themePreferenceKey)) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
  }

  /// Called by the app shell when the OS switches between light and dark.
  void updatePlatformBrightness(Brightness brightness) {
    if (_platformBrightness == brightness) return;
    _platformBrightness = brightness;
    if (value == ThemeMode.system) notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    writePreference(themePreferenceKey, mode == ThemeMode.system ? null : mode.name);
    value = mode;
  }

  /// Switches to the opposite of what is shown now and saves the choice.
  void toggleTheme() => setThemeMode(isDarkMode ? ThemeMode.light : ThemeMode.dark);
}
