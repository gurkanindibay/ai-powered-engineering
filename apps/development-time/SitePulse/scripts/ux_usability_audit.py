#!/usr/bin/env python3
"""Reusable static UX and usability audit tool for Flutter UI codebases.

Evaluates a Flutter ``lib/ui`` tree against the SitePulse Application UX &
Usability Standards (``docs/standards/UX_USABILITY_STANDARDS.md``) across six
usability dimensions:

  1. Accessibility & contrast hygiene (UX-01, UX-02)
     - ``icon-missing-tooltip``: IconButton without a ``tooltip:`` argument.
     - ``non-aa-white-fill``: bright accent colour (``AppColors.accent*`` /
       ``AppColors.primary``) paired with ``Colors.white`` foreground text or
       used as a filled button / selected chip fill instead of ``*Fill``.
     - ``compact-touch-target``: explicit shrink-wrapped tap target or compact
       density (``MaterialTapTargetSize.shrinkWrap``, ``VisualDensity.compact``,
       or ``IconButton`` constrained below 48 dp).
     - ``unlabelled-gesture``: ``GestureDetector``/``InkWell`` wrapping a visual
       container without nearby ``Semantics`` / ``selectableSemantics`` /
       ``buttonSemantics`` / ``Tooltip`` / ``testId``, and not marked
       ``excludeFromSemantics: true``.
  2. Form usability & error prevention (UX-05)
     - ``bare-text-field``: ``TextField(`` used instead of validated
       ``TextFormField(`` / ``SpMoneyFormField``.
     - ``hint-only-input``: ``InputDecoration`` providing ``hintText:`` without
       ``labelText:`` or ``label:`` (placeholder disappears while typing).
     - ``input-missing-action``: text input without ``textInputAction:``.
  3. Design-system consistency & visual craft (UX-04, UX-09)
     - ``deprecated-with-opacity``: ``.withOpacity(`` instead of
       ``.withValues(alpha:)``.
     - ``legacy-snackbar``: legacy ``appSnackBar(`` instead of ``SpToast.*`` or
       ``spSnackBar(kind:)``.
     - ``literal-font-size``: raw ``fontSize:`` outside ``theme/`` and
       ``design_system/``.
     - ``raw-spacing-radius``: raw ``EdgeInsets.`` / ``BorderRadius.circular(``
       usage ratio vs ``AppSpacing`` / ``AppRadius``.
     - ``icon-style-mix``: mixed Material icon styles (filled / outlined /
       rounded) and duplicate semantic glyphs (e.g. ``close`` vs ``clear``).
  4. Responsive layout & overflow risk (UX-03)
     - ``unwrapped-row-texts``: ``Row(`` containing multiple direct ``Text(``
       children without ``Expanded`` / ``Flexible`` (overflow risk at 320 dp or
       200% text scale).
  5. Copy, language & production hygiene (UX-10, UX-11)
     - ``technical-jargon-copy``: developer/English jargon leaked into Turkish
       user-facing strings (e.g. ``Multi-Auth``, ``Simülasyonu``, ``Exception``,
       ``SQL``, ``JWT``, ``UUID``, ``HTTP``, ``API``).
     - ``unguarded-role-simulation``: role-switching / simulation controls
       rendered without a debug/test guard (``isTestMode`` / ``kShowDevTools``
       / ``kDebugMode``).
     - ``prefilled-credential``: hardcoded non-empty credential strings outside
       test-mode branches.
  6. Cognitive load & screen complexity (UX-06)
     - ``oversized-screen-file``: single UI screen file exceeding 800 lines.

Usage:
    python3 scripts/ux_usability_audit.py                       # human scorecard
    python3 scripts/ux_usability_audit.py --json                # machine JSON
    python3 scripts/ux_usability_audit.py --markdown            # Markdown table
    python3 scripts/ux_usability_audit.py --check --baseline path/to/base.json
    python3 scripts/ux_usability_audit.py --root path/to/lib/ui --details 20
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter, defaultdict
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_UI = ROOT / "flutter" / "lib" / "ui"
DEFAULT_BASELINE = ROOT / "scripts" / "ux_usability_baseline.json"
EXEMPT_STYLE_DIRS = ("theme", "design_system")
OVERSIZED_LINE_LIMIT = 800

RULE_META: dict[str, dict[str, Any]] = {
    "non-aa-white-fill": {
        "standard": "UX-01",
        "dimension": "accessibility",
        "severity": "high",
        "weight": 5.0,
        "summary": "Bright accent fill paired with white text (< 4.5:1 WCAG AA contrast)",
    },
    "icon-missing-tooltip": {
        "standard": "UX-01",
        "dimension": "accessibility",
        "severity": "high",
        "weight": 2.0,
        "summary": "IconButton without tooltip / accessible name",
    },
    "compact-touch-target": {
        "standard": "UX-02",
        "dimension": "touch_targets",
        "severity": "high",
        "weight": 2.0,
        "summary": "Tap target explicitly shrunk below 48 dp (shrinkWrap / compact density / tight constraints)",
    },
    "unlabelled-gesture": {
        "standard": "UX-01",
        "dimension": "accessibility",
        "severity": "medium",
        "weight": 0.5,
        "summary": "Custom GestureDetector/InkWell without nearby Semantics/Tooltip/testId",
    },
    "bare-text-field": {
        "standard": "UX-05",
        "dimension": "forms",
        "severity": "medium",
        "weight": 0.6,
        "summary": "Unvalidated bare TextField instead of TextFormField / SpMoneyFormField",
    },
    "hint-only-input": {
        "standard": "UX-05",
        "dimension": "forms",
        "severity": "medium",
        "weight": 1.0,
        "summary": "InputDecoration uses hintText without a persistent labelText/label",
    },
    "input-missing-action": {
        "standard": "UX-05",
        "dimension": "forms",
        "severity": "low",
        "weight": 0.3,
        "summary": "Text input missing explicit textInputAction (Next/Done/Search)",
    },
    "deprecated-with-opacity": {
        "standard": "UX-04",
        "dimension": "design_system",
        "severity": "low",
        "weight": 0.15,
        "summary": "Deprecated .withOpacity() instead of .withValues(alpha:)",
    },
    "legacy-snackbar": {
        "standard": "UX-09",
        "dimension": "feedback",
        "severity": "medium",
        "weight": 0.5,
        "summary": "Legacy appSnackBar() instead of semantic SpToast / spSnackBar(kind:)",
    },
    "unwrapped-row-texts": {
        "standard": "UX-03",
        "dimension": "responsive",
        "severity": "medium",
        "weight": 0.8,
        "summary": "Row with multiple direct Text children lacking Expanded/Flexible (overflow risk)",
    },
    "technical-jargon-copy": {
        "standard": "UX-10",
        "dimension": "copy_hygiene",
        "severity": "medium",
        "weight": 2.0,
        "summary": "Technical/English developer jargon leaked into user-facing Turkish copy",
    },
    "unguarded-role-simulation": {
        "standard": "UX-11",
        "dimension": "safety_hygiene",
        "severity": "critical",
        "weight": 10.0,
        "summary": "Role simulation / dev-switch control rendered without debug/test guard",
    },
    "prefilled-credential": {
        "standard": "UX-11",
        "dimension": "safety_hygiene",
        "severity": "high",
        "weight": 6.0,
        "summary": "Hardcoded credential prefilled in a login controller outside test mode",
    },
    "oversized-screen-file": {
        "standard": "UX-06",
        "dimension": "maintainability",
        "severity": "medium",
        "weight": 1.5,
        "summary": f"Monolithic UI screen file exceeding {OVERSIZED_LINE_LIMIT} lines",
    },
}

# Patterns
ICON_BUTTON_RE = re.compile(r"\bIconButton\s*\(")
GESTURE_RE = re.compile(r"\b(?:GestureDetector|InkWell)\s*\(")
BARE_TEXT_FIELD_RE = re.compile(r"(?<![A-Za-z0-9_])TextField\s*\(")
ANY_TEXT_FIELD_RE = re.compile(r"(?<![A-Za-z0-9_])(?:TextField|TextFormField)\s*\(")
INPUT_DECORATION_RE = re.compile(r"\bInputDecoration\s*\(")
WITH_OPACITY_RE = re.compile(r"\.withOpacity\s*\(")
LEGACY_SNACKBAR_RE = re.compile(r"\bappSnackBar\s*\(")
COMPACT_TARGET_RE = re.compile(
    r"MaterialTapTargetSize\.shrinkWrap|VisualDensity\.compact|"
    r"BoxConstraints\s*\([^)]*(?:minWidth|minHeight|maxWidth|maxHeight)\s*:\s*(?:[1-3]\d|4[0-7])(?:\.\d+)?\b"
)
NON_AA_FILL_RE = re.compile(
    r"(?:backgroundColor|selectedColor|confirmColor)\s*[:=]\s*"
    r"AppColors\.(?:accentRed|accentGreen|accentOrange|accentCyan|accentSky|primary)\b"
)
ICON_USAGE_RE = re.compile(r"\bIcons\.([a-zA-Z0-9_]+)\b")
ROW_RE = re.compile(r"(?<![A-Za-z0-9_])Row\s*\(")
DIRECT_TEXT_RE = re.compile(r"(?<![A-Za-z0-9_])Text\s*\(")
ROLE_SIM_RE = re.compile(r"Rol (?:Simülasyonu|Önizleme)|switchSessionRole\s*\(")
PREFILLED_EMAIL_RE = re.compile(
    r"TextEditingController\s*\(\s*text\s*:\s*['\"][^'\"$]*@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}['\"]\s*\)"
)
JARGON_COPY_RE = re.compile(
    r"\b(?:(?i:multi-auth|multi-tenant|saas)|Rol Simülasyonu|Tenant|Exception|StackTrace|NullPointer|"
    r"SQL|JWT|UUID|API Key|HTTP \d{3}|Debug|Mock|Demo Modu|Fixture)\b"
)
LITERAL_FONT_RE = re.compile(r"\bfontSize\s*:\s*\d")
RAW_COLOR_RE = re.compile(r"\bColor\(0x[0-9A-Fa-f]{6,8}\)")
EDGE_INSETS_RE = re.compile(r"\bEdgeInsets\.")
APP_SPACING_RE = re.compile(r"\bAppSpacing\.")
BORDER_RADIUS_RE = re.compile(r"\bBorderRadius\.circular\s*\(")
APP_RADIUS_RE = re.compile(r"\bAppRadius\.")
TEXT_THEME_RE = re.compile(r"\btextTheme\b")


@dataclass
class UxFinding:
    rule: str
    standard: str
    dimension: str
    severity: str
    file: str
    line: int
    snippet: str


def split_code_and_strings(source: str) -> tuple[str, str]:
    """Return ``(code_only, strings_only)`` preserving exact line numbers and offsets."""
    code = list(source)
    strings = [" " if ch != "\n" else "\n" for ch in source]
    i, n = 0, len(source)

    def blank(a: int, b: int, keep_in_strings: bool) -> None:
        for k in range(a, b):
            if source[k] == "\n":
                continue
            code[k] = " "
            if keep_in_strings:
                strings[k] = source[k]

    while i < n:
        if source.startswith("//", i):
            j = source.find("\n", i)
            j = n if j < 0 else j
            blank(i, j, False)
            i = j
        elif source.startswith("/*", i):
            j = source.find("*/", i)
            j = n if j < 0 else j + 2
            blank(i, j, False)
            i = j
        elif source[i] in "'\"":
            quote = source[i:i + 3] if source[i:i + 3] in ("'''", '"""') else source[i]
            raw = i > 0 and source[i - 1] == "r"
            j = i + len(quote)
            depth = 0
            while j < n:
                if depth == 0 and source.startswith(quote, j):
                    break
                if source[j] == "\\" and not raw:
                    j += 2
                    continue
                if source.startswith("${", j) and not raw:
                    depth += 1
                    j += 2
                    continue
                if depth and source[j] == "{":
                    depth += 1
                elif depth and source[j] == "}":
                    depth -= 1
                j += 1
            j = min(n, j + len(quote))
            blank(i, j, True)
            i = j
        else:
            i += 1
    return "".join(code), "".join(strings)


def extract_paren_block(code: str, open_paren_index: int) -> str:
    """Return the substring inside ``(...)`` starting at ``open_paren_index``."""
    depth = 0
    for idx in range(open_paren_index, len(code)):
        ch = code[idx]
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
            if depth == 0:
                return code[open_paren_index + 1:idx]
    return code[open_paren_index + 1:min(len(code), open_paren_index + 1200)]


def line_of(source: str, offset: int) -> int:
    return source.count("\n", 0, offset) + 1


def _strip_nested_widgets(block: str) -> str:
    """Return top-level text inside a ``children: [...]`` list for direct-child checks."""
    out: list[str] = []
    depth = 0
    for ch in block:
        if ch in "([{":
            depth += 1
            if depth == 1:
                out.append(ch)
        elif ch in ")]}":
            if depth == 1:
                out.append(ch)
            depth = max(0, depth - 1)
        elif depth == 0:
            out.append(ch)
    return "".join(out)


def _compute_scores(counts: dict[str, int], metrics: dict[str, Any]) -> dict[str, Any]:
    """Compute transparent 0..100 UX health scores per dimension and overall."""
    dim_penalties: dict[str, float] = {
        "accessibility": 0.0,
        "touch_targets": 0.0,
        "responsive": 0.0,
        "design_system": 0.0,
        "forms": 0.0,
        "feedback": 0.0,
        "copy_hygiene": 0.0,
        "safety_hygiene": 0.0,
        "maintainability": 0.0,
    }
    for rule, count in counts.items():
        meta = RULE_META.get(rule)
        if not meta or count <= 0:
            continue
        dim_penalties[meta["dimension"]] += min(70.0, count * float(meta["weight"]))

    # Design-system token adoption bonus/penalty from ratios.
    font_literals = metrics.get("literal_font_size", 0)
    text_themes = metrics.get("text_theme_refs", 0)
    if font_literals + text_themes > 0:
        font_adoption = text_themes / (font_literals + text_themes)
        dim_penalties["design_system"] += (1.0 - font_adoption) * 35.0
    radius_literals = metrics.get("border_radius_literals", 0)
    app_radius = metrics.get("app_radius_refs", 0)
    if radius_literals + app_radius > 0:
        radius_adoption = app_radius / (radius_literals + app_radius)
        dim_penalties["design_system"] += (1.0 - radius_adoption) * 20.0

    dimension_scores = {
        dim: round(max(0.0, 100.0 - min(100.0, penalty)), 1)
        for dim, penalty in dim_penalties.items()
    }
    overall = round(sum(dimension_scores.values()) / max(1, len(dimension_scores)), 1)
    return {"overall": overall, "dimensions": dimension_scores}


def audit(ui_root: Path, baseline_path: Path | None = None) -> dict[str, Any]:
    """Scan ``ui_root`` and return a structured UX & usability audit report."""
    findings: list[UxFinding] = []
    files = sorted(ui_root.rglob("*.dart"))
    counts: Counter[str] = Counter({rule: 0 for rule in RULE_META})
    icon_styles: Counter[str] = Counter()
    icon_names: Counter[str] = Counter()
    metrics: Counter[str] = Counter()

    for path in files:
        source = path.read_text(encoding="utf-8", errors="replace")
        code, strings = split_code_and_strings(source)
        rel = path.relative_to(ui_root).as_posix()
        lines = source.splitlines()
        exempt_style = rel.split("/")[0] in EXEMPT_STYLE_DIRS

        def record(rule: str, offset: int, snippet_override: str | None = None) -> None:
            meta = RULE_META[rule]
            ln = line_of(source, offset)
            snippet = snippet_override if snippet_override is not None else (
                lines[ln - 1].strip()[:160] if 0 < ln <= len(lines) else ""
            )
            findings.append(UxFinding(
                rule=rule,
                standard=meta["standard"],
                dimension=meta["dimension"],
                severity=meta["severity"],
                file=rel,
                line=ln,
                snippet=snippet,
            ))
            counts[rule] += 1

        # File size / monolithic complexity (UX-06)
        if len(lines) > OVERSIZED_LINE_LIMIT and not rel.endswith("_controller.dart") and "_controller_" not in rel:
            record("oversized-screen-file", 0, f"{rel} ({len(lines)} lines > {OVERSIZED_LINE_LIMIT})")

        # 1. IconButton missing tooltip (UX-01)
        for match in ICON_BUTTON_RE.finditer(code):
            block = extract_paren_block(code, match.end() - 1)
            if not re.search(r"\btooltip\s*:", block):
                record("icon-missing-tooltip", match.start())

        # 2. Bright non-AA accent fill used as button/chip background with white text (UX-01)
        for match in NON_AA_FILL_RE.finditer(code):
            window = code[max(0, match.start() - 360):min(len(code), match.end() + 360)]
            # Ignore tinted translucent fills (e.g. .withValues(alpha: 0.15) or .withOpacity(0.15))
            tail = code[match.end():min(len(code), match.end() + 24)]
            if tail.lstrip().startswith(".with"):
                continue
            if ("Colors.white" in window or "AppColors.onFill" in window
                    or "foregroundColor" in window or "ChoiceChip" in window
                    or "pushConfirmation" in window):
                record("non-aa-white-fill", match.start())

        # 3. Compact / shrunk touch targets (UX-02)
        for match in COMPACT_TARGET_RE.finditer(code):
            record("compact-touch-target", match.start())

        # 4. GestureDetector / InkWell without nearby semantics/tooltip/testId (UX-01)
        for match in GESTURE_RE.finditer(code):
            pre_window = code[max(0, match.start() - 260):match.start()]
            block = extract_paren_block(code, match.end() - 1)
            has_label = bool(
                re.search(r"\b(?:Semantics|selectableSemantics|buttonSemantics|Tooltip|testId|ExcludeSemantics)\b", pre_window)
                or re.search(r"\b(?:Semantics|selectableSemantics|buttonSemantics|Tooltip|testId)\b", block[:320])
            )
            # An explicitly excluded tap area duplicates a labelled control inside it.
            if not has_label and not re.search(r"\bexcludeFromSemantics:\s*true\b", block[:320]):
                record("unlabelled-gesture", match.start())

        # 5. Form usability: bare TextField, hint-only InputDecoration, missing textInputAction (UX-05)
        if not exempt_style:
            for match in BARE_TEXT_FIELD_RE.finditer(code):
                record("bare-text-field", match.start())

            for match in ANY_TEXT_FIELD_RE.finditer(code):
                block = extract_paren_block(code, match.end() - 1)
                if not re.search(r"\btextInputAction\s*:", block):
                    record("input-missing-action", match.start())

            for match in INPUT_DECORATION_RE.finditer(code):
                block = extract_paren_block(code, match.end() - 1)
                has_hint = bool(re.search(r"\bhintText\s*:", block))
                has_label = bool(re.search(r"\b(?:labelText|label)\s*:", block))
                if has_hint and not has_label:
                    record("hint-only-input", match.start())

        # 6. Deprecated withOpacity & legacy appSnackBar (UX-04, UX-09)
        for match in WITH_OPACITY_RE.finditer(code):
            record("deprecated-with-opacity", match.start())
        if rel != "design_system/sp_feedback.dart":
            for match in LEGACY_SNACKBAR_RE.finditer(code):
                record("legacy-snackbar", match.start())

        # 7. Unwrapped multiple Text children inside Row (UX-03)
        for match in ROW_RE.finditer(code):
            block = extract_paren_block(code, match.end() - 1)
            children_match = re.search(r"\bchildren\s*:\s*(?:const\s*)?\[", block)
            if not children_match:
                continue
            list_start = children_match.end() - 1
            depth = 0
            list_end = len(block)
            for idx in range(list_start, len(block)):
                if block[idx] == "[":
                    depth += 1
                elif block[idx] == "]":
                    depth -= 1
                    if depth == 0:
                        list_end = idx
                        break
            children_body = block[list_start + 1:list_end]
            top_level = _strip_nested_widgets(children_body)
            direct_texts = len(DIRECT_TEXT_RE.findall(top_level))
            if direct_texts >= 2 and "Expanded" not in top_level and "Flexible" not in top_level:
                record("unwrapped-row-texts", match.start())

        # 8. Technical jargon in user-facing strings (UX-10)
        if not rel.endswith("_controller.dart") and "_controller_" not in rel and "dev_quick_login" not in rel:
            for match in JARGON_COPY_RE.finditer(strings):
                ln = line_of(source, match.start())
                raw_line = lines[ln - 1] if 0 < ln <= len(lines) else ""
                # Ignore logger messages, testIds, route paths, and API endpoints
                if any(tok in raw_line for tok in (
                    "AppLogger.", "debugPrint(", "testId(", "Key(", "/api/",
                    "route", "AppRoutes", "case '", "==", "!=", "Uri.parse",
                    "RegExp(",  # a pattern that strips jargon is not copy
                )):
                    continue
                record("technical-jargon-copy", match.start())

        # 9. Unguarded role simulation in production UI (UX-11)
        uncommented = "".join(s if s != " " else c for c, s in zip(code, strings))
        if "dev_quick_login" not in rel and "login_screen" not in rel and "_controller" not in rel:
            for match in ROLE_SIM_RE.finditer(uncommented):
                ln = line_of(source, match.start())
                context_slice = "\n".join(lines[max(0, ln - 18):ln + 2])
                if not re.search(r"\b(?:isTestMode|kShowDevTools|kDebugMode)\b", context_slice):
                    record("unguarded-role-simulation", match.start())

        # 10. Prefilled hardcoded email credential outside test branch (UX-11)
        if "login_screen" in rel:
            for match in PREFILLED_EMAIL_RE.finditer(uncommented):
                ln = line_of(source, match.start())
                context_slice = "\n".join(lines[max(0, ln - 10):ln + 1])
                if not re.search(r"\b(?:isTest|isTestMode|kShowDevTools|kDebugMode)\b", context_slice):
                    record("prefilled-credential", match.start())

        # Token & icon inventory metrics
        if not exempt_style:
            metrics["literal_font_size"] += len(LITERAL_FONT_RE.findall(code))
            metrics["raw_color"] += len(RAW_COLOR_RE.findall(code))
            metrics["edge_insets_literals"] += len(EDGE_INSETS_RE.findall(code))
            metrics["app_spacing_refs"] += len(APP_SPACING_RE.findall(code))
            metrics["border_radius_literals"] += len(BORDER_RADIUS_RE.findall(code))
            metrics["app_radius_refs"] += len(APP_RADIUS_RE.findall(code))
            metrics["text_theme_refs"] += len(TEXT_THEME_RE.findall(code))

        for icon_match in ICON_USAGE_RE.finditer(code):
            name = icon_match.group(1)
            icon_names[name] += 1
            if name.endswith("_outlined"):
                icon_styles["outlined"] += 1
            elif name.endswith("_rounded"):
                icon_styles["rounded"] += 1
            elif name.endswith("_sharp"):
                icon_styles["sharp"] += 1
            else:
                icon_styles["filled_default"] += 1

    # Hotspot summary by file
    by_file: Counter[str] = Counter(f.file for f in findings)
    hotspots = [{"file": file, "findings": count} for file, count in by_file.most_common(15)]

    # Duplicate semantic icon families
    duplicate_icon_groups = {}
    semantic_groups = {
        "close": ("close", "close_rounded", "clear", "cancel", "cancel_outlined"),
        "delete": ("delete", "delete_outline", "delete_forever", "delete_rounded"),
        "person_add": ("person_add", "person_add_alt", "person_add_alt_1", "person_add_outlined"),
        "key": ("key", "key_rounded", "vpn_key", "vpn_key_outlined", "vpn_key_rounded"),
        "edit": ("edit", "edit_outlined", "edit_rounded", "mode_edit"),
        "info": ("info", "info_outline", "info_outlined", "info_rounded"),
    }
    for concept, variants in semantic_groups.items():
        present = {v: icon_names[v] for v in variants if icon_names[v] > 0}
        if len(present) > 1:
            duplicate_icon_groups[concept] = present

    metrics_dict: dict[str, Any] = dict(sorted(metrics.items()))
    metrics_dict["icon_styles"] = dict(sorted(icon_styles.items()))
    metrics_dict["unique_icons"] = len(icon_names)
    metrics_dict["duplicate_icon_concepts"] = duplicate_icon_groups

    counts_dict = dict(sorted(counts.items()))
    scores = _compute_scores(counts_dict, metrics_dict)

    baseline: dict[str, int] = {}
    ratchet_exceeded: list[dict[str, Any]] = []
    if baseline_path and baseline_path.exists():
        baseline = json.loads(baseline_path.read_text(encoding="utf-8"))
        for rule, count in counts_dict.items():
            allowed = baseline.get(rule)
            if allowed is not None and count > int(allowed):
                ratchet_exceeded.append({"rule": rule, "count": count, "allowed": int(allowed)})

    return {
        "passed": not ratchet_exceeded,
        "files_scanned": len(files),
        "total_findings": len(findings),
        "scores": scores,
        "counts": counts_dict,
        "metrics": metrics_dict,
        "hotspots": hotspots,
        "baseline": baseline,
        "ratchet_exceeded": ratchet_exceeded,
        "findings": [asdict(f) for f in findings],
    }


def format_human(report: dict[str, Any], details_limit: int = 10) -> str:
    lines: list[str] = []
    lines.append(
        f"SitePulse UX & Usability Static Audit — {report['files_scanned']} UI files, "
        f"{report['total_findings']} findings, UX Score: {report['scores']['overall']}/100"
    )
    lines.append("")
    lines.append("Dimension Scores (0-100):")
    for dim, score in report["scores"]["dimensions"].items():
        lines.append(f"  {dim:<18} {score:>5.1f}")
    lines.append("")
    lines.append("Rule Counts:")
    for rule, count in report["counts"].items():
        meta = RULE_META[rule]
        lines.append(f"  [{meta['standard']}] {rule:<28} {count:>4}  ({meta['severity']})")
    lines.append("")
    lines.append("Design-System Token & Icon Adoption:")
    m = report["metrics"]
    lines.append(
        f"  TextTheme vs fontSize literals : {m.get('text_theme_refs', 0)} vs {m.get('literal_font_size', 0)}"
    )
    lines.append(
        f"  AppSpacing vs EdgeInsets       : {m.get('app_spacing_refs', 0)} vs {m.get('edge_insets_literals', 0)}"
    )
    lines.append(
        f"  AppRadius vs BorderRadius      : {m.get('app_radius_refs', 0)} vs {m.get('border_radius_literals', 0)}"
    )
    lines.append(f"  Icon styles ({m.get('unique_icons', 0)} unique)       : {m.get('icon_styles', {})}")
    if report["hotspots"]:
        lines.append("")
        lines.append("Top Hotspot Files:")
        for item in report["hotspots"][:10]:
            lines.append(f"  {item['findings']:>4}  {item['file']}")
    if details_limit > 0 and report["findings"]:
        lines.append("")
        lines.append(f"Sample Findings (first {min(details_limit, len(report['findings']))} high-priority):")
        sev_order = {"critical": 0, "high": 1, "medium": 2, "low": 3}
        ordered = sorted(report["findings"], key=lambda f: (sev_order.get(f["severity"], 9), f["file"], f["line"]))
        for f in ordered[:details_limit]:
            lines.append(f"  [{f['severity'].upper()}][{f['standard']}:{f['rule']}] {f['file']}:{f['line']} — {f['snippet']}")
    if report["ratchet_exceeded"]:
        lines.append("")
        lines.append("RATCHET EXCEEDED:")
        for item in report["ratchet_exceeded"]:
            lines.append(f"  {item['rule']}: {item['count']} > allowed {item['allowed']}")
    return "\n".join(lines)


def format_markdown(report: dict[str, Any]) -> str:
    out = [
        f"### UX & Usability Static Audit (Score: {report['scores']['overall']}/100)",
        "",
        "| Standard | Rule | Severity | Count | Description |",
        "| --- | --- | --- | ---: | --- |",
    ]
    for rule, count in report["counts"].items():
        meta = RULE_META[rule]
        out.append(f"| {meta['standard']} | `{rule}` | {meta['severity']} | {count} | {meta['summary']} |")
    return "\n".join(out)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--root", type=Path, default=DEFAULT_UI, help="Flutter UI root directory")
    parser.add_argument("--baseline", type=Path, default=None, help="Optional ratchet baseline JSON")
    parser.add_argument("--check", action="store_true", help="Exit 1 if ratchet baseline is exceeded (or findings exist without baseline)")
    parser.add_argument("--update-baseline", action="store_true", help="Write current rule counts to --baseline")
    parser.add_argument("--json", action="store_true", help="Emit machine-readable JSON")
    parser.add_argument("--markdown", action="store_true", help="Emit Markdown summary table")
    parser.add_argument("--details", type=int, default=15, help="Number of sample findings in human output (default: 15)")
    args = parser.parse_args(argv)

    if not args.root.is_dir():
        print(f"ux_usability_audit: directory not found: {args.root}", file=sys.stderr)
        return 2

    baseline = args.baseline or (DEFAULT_BASELINE if args.update_baseline else None)
    report = audit(args.root, baseline)

    if args.update_baseline:
        target = baseline or DEFAULT_BASELINE
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(json.dumps(report["counts"], indent=2) + "\n", encoding="utf-8")
        report = audit(args.root, target)

    if args.json:
        print(json.dumps(report, indent=2, ensure_ascii=False))
    elif args.markdown:
        print(format_markdown(report))
    else:
        print(format_human(report, details_limit=args.details))

    if args.check:
        if baseline is not None:
            if not baseline.exists():
                print(f"ux_usability_audit: baseline file not found: {baseline}", file=sys.stderr)
                return 2
            return 0 if report["passed"] else 1
        return 0 if report["total_findings"] == 0 else 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
