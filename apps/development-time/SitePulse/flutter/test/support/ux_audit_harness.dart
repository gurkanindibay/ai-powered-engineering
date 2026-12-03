import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitepulse_design_system/ui/theme/app_theme.dart';

/// Standard responsive viewport presets defined in `UX_USABILITY_STANDARDS.md` (UX-03).
class UxViewport {
  final String name;
  final Size size;

  const UxViewport(this.name, this.size);

  static const smallPhone320 = UxViewport('small-phone-320', Size(320, 640));
  static const mobile390 = UxViewport('mobile-390', Size(390, 844));
  static const tablet768 = UxViewport('tablet-768', Size(768, 1024));
  static const desktop1440 = UxViewport('desktop-1440', Size(1440, 900));

  static const List<UxViewport> fullMatrix = [
    smallPhone320,
    mobile390,
    tablet768,
    desktop1440,
  ];

  static const List<UxViewport> coreMatrix = [
    smallPhone320,
    mobile390,
    desktop1440,
  ];
}

/// Matrix configuration for auditing a widget across viewports, themes and text scales.
class UxMatrixConfig {
  final List<UxViewport> viewports;
  final List<ThemeData> themes;
  final List<double> textScales;
  final double minTouchTargetDp;
  final double minFontSizeDp;
  final bool checkTextContrast;
  final bool checkLabeledTapTargets;
  final bool checkTouchTargets;
  final bool checkFormUsability;
  final bool checkTypography;

  const UxMatrixConfig({
    this.viewports = UxViewport.coreMatrix,
    required this.themes,
    this.textScales = const [1.0, 2.0],
    this.minTouchTargetDp = kMinTouchTarget,
    this.minFontSizeDp = 12.0,
    this.checkTextContrast = true,
    this.checkLabeledTapTargets = true,
    this.checkTouchTargets = true,
    this.checkFormUsability = true,
    this.checkTypography = true,
  });

  factory UxMatrixConfig.standard() => UxMatrixConfig(
        viewports: UxViewport.coreMatrix,
        themes: [AppTheme.light(), AppTheme.dark()],
        textScales: const [1.0, 2.0],
      );

  factory UxMatrixConfig.singleCell({
    UxViewport viewport = UxViewport.mobile390,
    ThemeData? theme,
    double textScale = 1.0,
  }) =>
      UxMatrixConfig(
        viewports: [viewport],
        themes: [theme ?? AppTheme.light()],
        textScales: [textScale],
      );
}

/// One empirical UX or usability defect observed while rendering a widget.
class UxFinding {
  final String ruleId;
  final String severity;
  final String screen;
  final String viewport;
  final String theme;
  final double textScale;
  final String widgetDescription;
  final String detail;

  const UxFinding({
    required this.ruleId,
    required this.severity,
    required this.screen,
    required this.viewport,
    required this.theme,
    required this.textScale,
    required this.widgetDescription,
    required this.detail,
  });

  Map<String, Object?> toJson() => {
        'ruleId': ruleId,
        'severity': severity,
        'screen': screen,
        'viewport': viewport,
        'theme': theme,
        'textScale': textScale,
        'widget': widgetDescription,
        'detail': detail,
      };

  @override
  String toString() =>
      '[$severity][$ruleId] $screen ($viewport, $theme, ${textScale}x) '
      '$widgetDescription: $detail';
}

/// Aggregated runtime UX audit result for one screen across a test matrix.
class UxScreenAuditResult {
  final String screen;
  final int cellsEvaluated;
  final int interactiveControlCount;
  final int textFieldCount;
  final List<UxFinding> findings;

  const UxScreenAuditResult({
    required this.screen,
    required this.cellsEvaluated,
    required this.interactiveControlCount,
    required this.textFieldCount,
    required this.findings,
  });

  List<UxFinding> byRule(String ruleId) =>
      findings.where((f) => f.ruleId == ruleId).toList(growable: false);

  List<UxFinding> bySeverity(String severity) =>
      findings.where((f) => f.severity == severity).toList(growable: false);

  int get overflowCount => byRule('UX-03-OVERFLOW').length;
  int get exceptionCount => byRule('UX-03-EXCEPTION').length;
  int get touchTargetViolationCount => byRule('UX-02-TOUCH-TARGET').length;
  int get contrastFailureCount => byRule('UX-01-CONTRAST').length;
  int get unlabeledTapTargetCount =>
      byRule('UX-01-UNLABELED-TARGET').length +
      byRule('UX-01-ICON-TOOLTIP').length;
  int get formUsabilityViolationCount =>
      byRule('UX-05-HINT-ONLY').length +
      byRule('UX-05-MISSING-INPUT-ACTION').length +
      byRule('UX-05-BARE-TEXTFIELD').length;
  int get fontFloorViolationCount => byRule('UX-04-FONT-FLOOR').length;
  int get nonTabularMoneyCount => byRule('UX-08-TABULAR-MONEY').length;

  bool get isClean => findings.isEmpty;

  Map<String, Object?> toJson() => {
        'screen': screen,
        'cellsEvaluated': cellsEvaluated,
        'interactiveControlCount': interactiveControlCount,
        'textFieldCount': textFieldCount,
        'totalFindings': findings.length,
        'summary': {
          'overflows': overflowCount,
          'exceptions': exceptionCount,
          'touchTargetsBelow48': touchTargetViolationCount,
          'contrastFailures': contrastFailureCount,
          'unlabeledTargets': unlabeledTapTargetCount,
          'formUsabilityGaps': formUsabilityViolationCount,
          'fontFloorViolations': fontFloorViolationCount,
          'nonTabularMoney': nonTabularMoneyCount,
        },
        'findings': findings.map((f) => f.toJson()).toList(growable: false),
      };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}

/// Reusable Flutter UX & Usability audit engine.
///
/// Any screen or component test can invoke [auditScreen] to empirically evaluate
/// layout stability, WCAG contrast, touch-target ergonomics, semantic labels,
/// form usability, typography floor and financial tabular figures across
/// viewports, themes and text scales.
class UxAuditRunner {
  const UxAuditRunner._();

  static final RegExp _currencyPattern = RegExp(r'₺\s*\d');

  /// Audits [buildScreen] across every cell in [config].
  ///
  /// [buildScreen] is called once per matrix cell so stateful screens start from
  /// a clean widget tree. Optional [afterPump] runs after each initial settle
  /// (e.g. to tap a tab or clear a login toast before inspecting the screen).
  static Future<UxScreenAuditResult> auditScreen(
    WidgetTester tester, {
    required String screenName,
    required Widget Function() buildScreen,
    required UxMatrixConfig config,
    Future<void> Function(WidgetTester tester)? afterPump,
  }) async {
    final findings = <UxFinding>[];
    var cells = 0;
    var maxInteractiveCount = 0;
    var maxTextFieldCount = 0;

    final semanticsHandle = tester.ensureSemantics();
    try {
      for (final viewport in config.viewports) {
        for (final theme in config.themes) {
          final themeName =
              theme.brightness == Brightness.dark ? 'dark' : 'light';
          for (final textScale in config.textScales) {
            cells += 1;
            final cellFindings = await _auditCell(
              tester,
              screenName: screenName,
              buildScreen: buildScreen,
              viewport: viewport,
              theme: theme,
              themeName: themeName,
              textScale: textScale,
              config: config,
              afterPump: afterPump,
            );
            findings.addAll(cellFindings.findings);
            if (cellFindings.interactiveCount > maxInteractiveCount) {
              maxInteractiveCount = cellFindings.interactiveCount;
            }
            if (cellFindings.textFieldCount > maxTextFieldCount) {
              maxTextFieldCount = cellFindings.textFieldCount;
            }
          }
        }
      }
    } finally {
      semanticsHandle.dispose();
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    }

    return UxScreenAuditResult(
      screen: screenName,
      cellsEvaluated: cells,
      interactiveControlCount: maxInteractiveCount,
      textFieldCount: maxTextFieldCount,
      findings: findings,
    );
  }

  static Future<_CellAuditOutput> _auditCell(
    WidgetTester tester, {
    required String screenName,
    required Widget Function() buildScreen,
    required UxViewport viewport,
    required ThemeData theme,
    required String themeName,
    required double textScale,
    required UxMatrixConfig config,
    Future<void> Function(WidgetTester tester)? afterPump,
  }) async {
    final cellFindings = <UxFinding>[];
    final capturedErrors = <FlutterErrorDetails>[];
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      capturedErrors.add(details);
    };

    try {
      tester.view.physicalSize = viewport.size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: theme,
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(textScaler: TextScaler.linear(textScale)),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: buildScreen(),
        ),
      );
      await tester.pumpAndSettle();

      if (afterPump != null) {
        await afterPump(tester);
        await tester.pumpAndSettle();
      }
    } finally {
      FlutterError.onError = previousOnError;
    }

    // Drain any pending framework exception captured on the binding.
    final bindingException = tester.takeException();
    if (bindingException != null) {
      cellFindings.add(UxFinding(
        ruleId: 'UX-03-EXCEPTION',
        severity: 'critical',
        screen: screenName,
        viewport: viewport.name,
        theme: themeName,
        textScale: textScale,
        widgetDescription: 'Framework',
        detail: bindingException.toString().split('\n').first,
      ));
    }

    // Classify FlutterError notifications (RenderFlex overflow vs other error).
    final seenErrorLines = <String>{};
    for (final details in capturedErrors) {
      final firstLine = details.exceptionAsString().split('\n').first;
      if (!seenErrorLines.add(firstLine)) continue;
      final isOverflow = firstLine.contains('overflowed by') ||
          firstLine.contains('RenderFlex');
      cellFindings.add(UxFinding(
        ruleId: isOverflow ? 'UX-03-OVERFLOW' : 'UX-03-EXCEPTION',
        severity: isOverflow ? 'high' : 'critical',
        screen: screenName,
        viewport: viewport.name,
        theme: themeName,
        textScale: textScale,
        widgetDescription: details.library ?? 'rendering',
        detail: firstLine,
      ));
    }

    // Run Flutter's built-in accessibility guidelines at 1.0x scale (contrast
    // and labelled tap targets).
    if (config.checkTextContrast && textScale == 1.0) {
      final contrast = await textContrastGuideline.evaluate(tester);
      if (!contrast.passed) {
        final reason = contrast.reason ?? 'WCAG AA text contrast failure';
        final nodeBlocks = RegExp(
          r'SemanticsNode#\d+[\s\S]*?(?=(?:SemanticsNode#\d+)|$)',
        )
            .allMatches(reason)
            .map((m) => m.group(0)!.replaceAll('\n', ' | ').trim())
            .where((s) => s.isNotEmpty)
            .toList(growable: false);
        if (nodeBlocks.isEmpty) {
          cellFindings.add(UxFinding(
            ruleId: 'UX-01-CONTRAST',
            severity: 'high',
            screen: screenName,
            viewport: viewport.name,
            theme: themeName,
            textScale: textScale,
            widgetDescription: 'textContrastGuideline',
            detail: reason.replaceAll('\n', ' | '),
          ));
        } else {
          for (final block in nodeBlocks) {
            final nodeMatch = RegExp(r'^(SemanticsNode#\d+)').firstMatch(block);
            cellFindings.add(UxFinding(
              ruleId: 'UX-01-CONTRAST',
              severity: 'high',
              screen: screenName,
              viewport: viewport.name,
              theme: themeName,
              textScale: textScale,
              widgetDescription: nodeMatch?.group(1) ?? 'textContrastGuideline',
              detail: block,
            ));
          }
        }
      }
    }

    if (config.checkLabeledTapTargets && textScale == 1.0) {
      final labeled = await labeledTapTargetGuideline.evaluate(tester);
      if (!labeled.passed) {
        cellFindings.add(UxFinding(
          ruleId: 'UX-01-UNLABELED-TARGET',
          severity: 'high',
          screen: screenName,
          viewport: viewport.name,
          theme: themeName,
          textScale: textScale,
          widgetDescription: 'labeledTapTargetGuideline',
          detail: (labeled.reason ?? 'Tap target lacks semantic label')
              .replaceAll('\n', ' | '),
        ));
      }
    }

    // Inspect rendered touch targets, IconButton tooltips, typography & forms at 1.0x.
    var interactiveCount = 0;
    var textFieldCount = 0;
    if (textScale == 1.0) {
      if (config.checkTouchTargets) {
        final targetAudit = _inspectTouchTargets(
          tester,
          screenName: screenName,
          viewport: viewport,
          themeName: themeName,
          textScale: textScale,
          minDp: config.minTouchTargetDp,
        );
        interactiveCount = targetAudit.interactiveCount;
        cellFindings.addAll(targetAudit.findings);
      }

      cellFindings.addAll(_inspectIconButtons(
        tester,
        screenName: screenName,
        viewport: viewport,
        themeName: themeName,
        textScale: textScale,
      ));

      if (config.checkFormUsability) {
        final formAudit = _inspectForms(
          tester,
          screenName: screenName,
          viewport: viewport,
          themeName: themeName,
          textScale: textScale,
        );
        textFieldCount = formAudit.textFieldCount;
        cellFindings.addAll(formAudit.findings);
      }

      if (config.checkTypography) {
        cellFindings.addAll(_inspectTypography(
          tester,
          screenName: screenName,
          viewport: viewport,
          themeName: themeName,
          textScale: textScale,
          minFontSizeDp: config.minFontSizeDp,
        ));
      }
    }

    return _CellAuditOutput(
      findings: cellFindings,
      interactiveCount: interactiveCount,
      textFieldCount: textFieldCount,
    );
  }

  static _TouchTargetAuditOutput _inspectTouchTargets(
    WidgetTester tester, {
    required String screenName,
    required UxViewport viewport,
    required String themeName,
    required double textScale,
    required double minDp,
  }) {
    final findings = <UxFinding>[];
    final seenPositions = <String>{};
    var count = 0;

    final interactiveFinder = find.byWidgetPredicate((widget) {
      if (widget is IconButton) return widget.onPressed != null;
      if (widget is ElevatedButton) return widget.onPressed != null;
      if (widget is FilledButton) return widget.onPressed != null;
      if (widget is OutlinedButton) return widget.onPressed != null;
      if (widget is TextButton) return widget.onPressed != null;
      if (widget is ChoiceChip) return widget.onSelected != null;
      if (widget is FilterChip) return widget.onSelected != null;
      if (widget is InkWell) return widget.onTap != null;
      if (widget is GestureDetector) return widget.onTap != null;
      return false;
    });

    for (final element in interactiveFinder.evaluate()) {
      final renderObj = element.renderObject;
      if (renderObj is! RenderBox || !renderObj.hasSize) continue;
      final size = renderObj.size;
      if (size.width <= 0 || size.height <= 0) continue;

      // Skip GestureDetectors that are internal implementation details inside
      // Material buttons/chips/inputs so each user-facing control is counted once.
      if (element.widget is GestureDetector || element.widget is InkWell) {
        var insideMaterialControl = false;
        element.visitAncestorElements((ancestor) {
          final w = ancestor.widget;
          if (w is ButtonStyleButton ||
              w is IconButton ||
              w is RawChip ||
              w is InputDecorator ||
              w is TextField ||
              w is Switch ||
              w is Checkbox ||
              w is Radio ||
              w is ListTile ||
              w is PopupMenuButton ||
              w is NavigationRail ||
              w is BottomNavigationBar) {
            insideMaterialControl = true;
            return false;
          }
          return true;
        });
        if (insideMaterialControl) continue;
      }

      final origin = renderObj.localToGlobal(Offset.zero);
      final posKey =
          '${origin.dx.round()},${origin.dy.round()},${size.width.round()}x${size.height.round()}';
      if (!seenPositions.add(posKey)) continue;
      count += 1;

      if (size.width + 0.5 < minDp || size.height + 0.5 < minDp) {
        final label = _describeElement(element);
        findings.add(UxFinding(
          ruleId: 'UX-02-TOUCH-TARGET',
          severity: (size.width < 36 || size.height < 36) ? 'high' : 'medium',
          screen: screenName,
          viewport: viewport.name,
          theme: themeName,
          textScale: textScale,
          widgetDescription: label,
          detail:
              'Touch target ${size.width.toStringAsFixed(1)}×${size.height.toStringAsFixed(1)} dp '
              'is smaller than ${minDp.toStringAsFixed(0)}×${minDp.toStringAsFixed(0)} dp minimum',
        ));
      }
    }

    return _TouchTargetAuditOutput(
      interactiveCount: count,
      findings: findings,
    );
  }

  static List<UxFinding> _inspectIconButtons(
    WidgetTester tester, {
    required String screenName,
    required UxViewport viewport,
    required String themeName,
    required double textScale,
  }) {
    final findings = <UxFinding>[];
    for (final element in find.byType(IconButton).evaluate()) {
      final button = element.widget as IconButton;
      if (button.onPressed == null) continue;
      final hasTooltip =
          button.tooltip != null && button.tooltip!.trim().isNotEmpty;
      if (!hasTooltip) {
        findings.add(UxFinding(
          ruleId: 'UX-01-ICON-TOOLTIP',
          severity: 'high',
          screen: screenName,
          viewport: viewport.name,
          theme: themeName,
          textScale: textScale,
          widgetDescription: _describeElement(element),
          detail: 'Interactive IconButton has no tooltip / accessible name',
        ));
      }
    }
    return findings;
  }

  static _FormAuditOutput _inspectForms(
    WidgetTester tester, {
    required String screenName,
    required UxViewport viewport,
    required String themeName,
    required double textScale,
  }) {
    final findings = <UxFinding>[];
    var fieldCount = 0;

    for (final element in find.byType(TextField).evaluate()) {
      fieldCount += 1;
      final field = element.widget as TextField;
      final dec = field.decoration;
      final desc = _describeTextField(element, field);

      var hasTextFormFieldAncestor = false;
      element.visitAncestorElements((ancestor) {
        if (ancestor.widget is TextFormField) {
          hasTextFormFieldAncestor = true;
          return false;
        }
        return true;
      });
      if (!hasTextFormFieldAncestor) {
        findings.add(UxFinding(
          ruleId: 'UX-05-BARE-TEXTFIELD',
          severity: 'medium',
          screen: screenName,
          viewport: viewport.name,
          theme: themeName,
          textScale: textScale,
          widgetDescription: desc,
          detail: 'Bare TextField without TextFormField / inline validator',
        ));
      }

      if (dec != null) {
        final hasHint = dec.hintText != null && dec.hintText!.trim().isNotEmpty;
        final hasLabel =
            (dec.labelText != null && dec.labelText!.trim().isNotEmpty) ||
                dec.label != null;
        if (hasHint && !hasLabel) {
          findings.add(UxFinding(
            ruleId: 'UX-05-HINT-ONLY',
            severity: 'medium',
            screen: screenName,
            viewport: viewport.name,
            theme: themeName,
            textScale: textScale,
            widgetDescription: desc,
            detail:
                'Placeholder-only input ("${dec.hintText}") lacks persistent labelText/label',
          ));
        }
      }

      if (field.textInputAction == null) {
        findings.add(UxFinding(
          ruleId: 'UX-05-MISSING-INPUT-ACTION',
          severity: 'low',
          screen: screenName,
          viewport: viewport.name,
          theme: themeName,
          textScale: textScale,
          widgetDescription: desc,
          detail: 'Text input omits explicit textInputAction (next/done/search)',
        ));
      }
    }

    return _FormAuditOutput(textFieldCount: fieldCount, findings: findings);
  }

  static List<UxFinding> _inspectTypography(
    WidgetTester tester, {
    required String screenName,
    required UxViewport viewport,
    required String themeName,
    required double textScale,
    required double minFontSizeDp,
  }) {
    final findings = <UxFinding>[];
    final seenKeys = <String>{};

    for (final element in find.byType(RichText).evaluate()) {
      final rich = element.widget as RichText;
      final plain = rich.text.toPlainText().trim();
      if (plain.isEmpty) continue;

      final style = rich.text.style;
      final fontSize = style?.fontSize;
      if (fontSize != null && fontSize < minFontSizeDp) {
        final key = 'font:$plain:${fontSize.toStringAsFixed(1)}';
        if (seenKeys.add(key)) {
          findings.add(UxFinding(
            ruleId: 'UX-04-FONT-FLOOR',
            severity: 'high',
            screen: screenName,
            viewport: viewport.name,
            theme: themeName,
            textScale: textScale,
            widgetDescription: 'Text("${_truncate(plain, 32)}")',
            detail:
                'Rendered font size ${fontSize.toStringAsFixed(1)} dp is below ${minFontSizeDp.toStringAsFixed(0)} dp floor',
          ));
        }
      }

      if (_currencyPattern.hasMatch(plain)) {
        final features = style?.fontFeatures ?? const <FontFeature>[];
        final hasTabular =
            features.any((f) => f.feature == 'tnum' && f.value == 1);
        if (!hasTabular) {
          final key = 'tnum:$plain';
          if (seenKeys.add(key)) {
            findings.add(UxFinding(
              ruleId: 'UX-08-TABULAR-MONEY',
              severity: 'low',
              screen: screenName,
              viewport: viewport.name,
              theme: themeName,
              textScale: textScale,
              widgetDescription: 'MoneyText("${_truncate(plain, 28)}")',
              detail:
                  'Rendered currency amount lacks FontFeature.tabularFigures()',
            ));
          }
        }
      }
    }

    return findings;
  }

  static String _describeElement(Element element) {
    final widget = element.widget;
    final typeName = widget.runtimeType.toString();
    final keyPart = widget.key != null ? '[${widget.key}]' : '';
    final texts = <String>[];
    void collect(Element e) {
      if (texts.length >= 2) return;
      if (e.widget is Text) {
        final data = (e.widget as Text).data;
        if (data != null && data.trim().isNotEmpty) {
          texts.add(data.trim());
        }
      }
      e.visitChildren(collect);
    }

    collect(element);
    if (texts.isNotEmpty) {
      return '$typeName$keyPart("${_truncate(texts.join(' '), 36)}")';
    }
    if (widget is IconButton && widget.tooltip != null) {
      return '$typeName$keyPart(tooltip: "${_truncate(widget.tooltip!, 30)}")';
    }
    return '$typeName$keyPart';
  }

  static String _describeTextField(Element element, TextField field) {
    final label = field.decoration?.labelText ??
        field.decoration?.hintText ??
        element.widget.key?.toString() ??
        'unnamed';
    return 'TextField("${_truncate(label, 34)}")';
  }

  static String _truncate(String value, int maxLen) {
    final normalized = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.length <= maxLen) return normalized;
    return '${normalized.substring(0, maxLen - 1)}…';
  }
}

class _CellAuditOutput {
  final List<UxFinding> findings;
  final int interactiveCount;
  final int textFieldCount;

  const _CellAuditOutput({
    required this.findings,
    required this.interactiveCount,
    required this.textFieldCount,
  });
}

class _TouchTargetAuditOutput {
  final int interactiveCount;
  final List<UxFinding> findings;

  const _TouchTargetAuditOutput({
    required this.interactiveCount,
    required this.findings,
  });
}

class _FormAuditOutput {
  final int textFieldCount;
  final List<UxFinding> findings;

  const _FormAuditOutput({
    required this.textFieldCount,
    required this.findings,
  });
}
