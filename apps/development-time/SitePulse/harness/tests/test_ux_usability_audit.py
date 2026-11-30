"""Self-tests for scripts/ux_usability_audit.py and e2e/support/ux_audit.py."""
from __future__ import annotations

import importlib.util
import json
import sys
import tempfile
import unittest
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parents[2]
AUDIT_SCRIPT = PROJECT_ROOT / "scripts" / "ux_usability_audit.py"
E2E_UX_HELPER = PROJECT_ROOT / "e2e" / "support" / "ux_audit.py"


def _load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


ux_audit = _load("sitepulse_ux_usability_audit", AUDIT_SCRIPT)
e2e_ux = _load("sitepulse_e2e_ux_audit", E2E_UX_HELPER)


def _run_audit(files: dict[str, str], baseline: dict[str, int] | None = None) -> dict:
    with tempfile.TemporaryDirectory() as tmp:
        ui = Path(tmp) / "ui"
        for rel, source in files.items():
            target = ui / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(source, encoding="utf-8")
        base_path = None
        if baseline is not None:
            base_path = Path(tmp) / "baseline.json"
            base_path.write_text(json.dumps(baseline), encoding="utf-8")
        return ux_audit.audit(ui, base_path)


class UxUsabilityAuditTests(unittest.TestCase):
    def test_detects_missing_icon_tooltip_and_compact_touch_target(self):
        report = _run_audit({
            "sample.dart": (
                "Widget build() => Row(children: [\n"
                "  IconButton(icon: Icon(Icons.edit), onPressed: () {}),\n"
                "  TextButton(style: TextButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap), "
                "onPressed: () {}, child: Text('Düzenle')),\n"
                "]);\n"
            ),
        })
        self.assertEqual(report["counts"]["icon-missing-tooltip"], 1)
        self.assertEqual(report["counts"]["compact-touch-target"], 1)

    def test_detects_non_aa_white_fill_and_ignores_translucent_tint(self):
        report = _run_audit({
            "chips.dart": (
                "Widget bad() => ChoiceChip(selectedColor: AppColors.accentCyan, "
                "labelStyle: TextStyle(color: Colors.white), label: Text('A'), selected: true);\n"
                "Widget ok() => Container(color: AppColors.accentCyan.withValues(alpha: 0.15));\n"
            ),
        })
        self.assertEqual(report["counts"]["non-aa-white-fill"], 1)

    def test_unlabelled_gesture_accepts_semantic_wrappers_and_excluded_duplicates(self):
        filler = "// padding\n" + "var x = 1;\n" * 40
        flagged = "Widget a() => InkWell(onTap: go, child: Container());\n"
        accepted = (
            "Widget b() => buttonSemantics(child: InkWell(onTap: go, child: Container()));\n"
            + filler
            + "Widget c() => InkWell(excludeFromSemantics: true, onTap: go, child: Container());\n"
        )
        report = _run_audit({"flagged.dart": flagged, "accepted.dart": accepted})
        self.assertEqual(report["counts"]["unlabelled-gesture"], 1)

    def test_jargon_matches_any_case_but_not_constants_or_patterns(self):
        report = _run_audit({
            "copy.dart": (
                "final a = Text('Çok kiracılı (multi-tenant) kurulum');\n"
                "final b = Text('saas paneli');\n"
                "final c = Text('MULTI-AUTH');\n"
            ),
            "ignored.dart": (
                "const relation = 'TENANT';\n"
                "final d = message.replaceFirst(RegExp(r'^Exception: '), '');\n"
            ),
        })
        self.assertEqual(report["counts"]["technical-jargon-copy"], 3)

    def test_role_simulation_guard_covers_the_renamed_heading(self):
        report = _run_audit({"sheet.dart": "final a = Text('Rol Önizleme (Hızlı Değiştir)');\n"})
        self.assertEqual(report["counts"]["unguarded-role-simulation"], 1)

    def test_detects_form_usability_gaps(self):
        report = _run_audit({
            "form.dart": (
                "Widget bad() => TextField(decoration: InputDecoration(hintText: 'E-posta'));\n"
                "Widget good() => TextFormField(\n"
                "  textInputAction: TextInputAction.done,\n"
                "  decoration: InputDecoration(labelText: 'E-posta', hintText: 'ornek@site.com'),\n"
                ");\n"
            ),
        })
        self.assertEqual(report["counts"]["bare-text-field"], 1)
        self.assertEqual(report["counts"]["hint-only-input"], 1)
        self.assertEqual(report["counts"]["input-missing-action"], 1)

    def test_detects_unguarded_role_simulation_and_prefilled_credential(self):
        report = _run_audit({
            "components/profile_role_sheet.dart": (
                "Widget build() => Column(children: [\n"
                "  Text('Rol Simülasyonu (Hızlı Değiştir)'),\n"
                "  ChoiceChip(onSelected: (_) => widget.controller.switchSessionRole(role)),\n"
                "]);\n"
            ),
            "auth/login_screen.dart": (
                "final ctrl = TextEditingController(text: 'admin@sitepulse.io');\n"
            ),
        })
        self.assertEqual(report["counts"]["unguarded-role-simulation"], 2)
        self.assertEqual(report["counts"]["prefilled-credential"], 1)
        self.assertEqual(report["counts"]["technical-jargon-copy"], 1)

    def test_guarded_role_simulation_and_comments_do_not_trigger(self):
        report = _run_audit({
            "components/profile_role_sheet.dart": (
                "// widget.controller.switchSessionRole(role)\n"
                "if (kShowDevTools) {\n"
                "  widget.controller.switchSessionRole(role);\n"
                "}\n"
            ),
            "auth/login_screen.dart": (
                "// TextEditingController(text: 'admin@sitepulse.io')\n"
                "if (widget.controller.isTestMode) {\n"
                "  _ctrl = TextEditingController(text: 'admin@sitepulse.io');\n"
                "}\n"
            ),
        })
        self.assertEqual(report["counts"]["unguarded-role-simulation"], 0)
        self.assertEqual(report["counts"]["prefilled-credential"], 0)

    def test_check_with_missing_baseline_returns_error(self):
        with tempfile.TemporaryDirectory() as tmp:
            ui = Path(tmp) / "ui"
            ui.mkdir()
            (ui / "clean.dart").write_text("class A {}", encoding="utf-8")
            missing = Path(tmp) / "missing.json"
            rc = ux_audit.main(["--root", str(ui), "--check", "--baseline", str(missing)])
            self.assertEqual(rc, 2)

    def test_ratchet_blocks_increases_above_baseline(self):
        report = _run_audit(
            {"a.dart": "final c = Colors.black.withOpacity(0.2); final d = Colors.white.withOpacity(0.1);"},
            baseline={"deprecated-with-opacity": 1},
        )
        self.assertFalse(report["passed"])
        self.assertEqual(len(report["ratchet_exceeded"]), 1)
        self.assertEqual(report["ratchet_exceeded"][0]["rule"], "deprecated-with-opacity")
        self.assertEqual(report["ratchet_exceeded"][0]["count"], 2)

    def test_clean_code_scores_100(self):
        report = _run_audit({
            "clean.dart": (
                "Widget build(BuildContext context) => Column(children: [\n"
                "  IconButton(tooltip: 'Yenile', onPressed: () {}, icon: Icon(Icons.refresh)),\n"
                "  TextFormField(textInputAction: TextInputAction.done, "
                "decoration: InputDecoration(labelText: 'Ad Soyad')),\n"
                "]);\n"
            ),
        })
        self.assertEqual(report["total_findings"], 0)
        self.assertEqual(report["scores"]["overall"], 100.0)
        self.assertTrue(report["passed"])

    def test_real_ui_audit_returns_valid_structure(self):
        report = ux_audit.audit(ux_audit.DEFAULT_UI)
        self.assertGreater(report["files_scanned"], 50)
        self.assertGreaterEqual(report["scores"]["overall"], 0.0)
        self.assertLessEqual(report["scores"]["overall"], 100.0)
        self.assertIn("dimensions", report["scores"])
        self.assertIn("icon_styles", report["metrics"])


class E2eUxHelperTests(unittest.TestCase):
    def test_evaluate_viewport_overflow_respects_tolerance(self):
        self.assertFalse(e2e_ux.evaluate_viewport_overflow({"scrollWidth": 376, "clientWidth": 375}, tolerance_px=2))
        self.assertTrue(e2e_ux.evaluate_viewport_overflow({"scrollWidth": 412, "clientWidth": 375}, tolerance_px=2))

    def test_summarize_semantic_controls_flags_unlabeled_and_excludes_disabled_textarea(self):
        summary = e2e_ux.summarize_semantic_controls([
            {"tag": "flt-semantics", "role": "button", "label": "Aidat Öde", "text": "", "disabled": False},
            {"tag": "flt-semantics", "role": "button", "label": "", "text": "", "testId": "btn_orphan", "disabled": False},
            {"tag": "textarea", "role": "textbox", "label": "", "text": "", "disabled": True},
            {"tag": "div", "role": "", "label": "", "text": "Offline", "ariaLive": "polite", "disabled": False},
        ])
        self.assertEqual(summary.total_controls, 2)
        self.assertEqual(len(summary.unlabeled_controls), 1)
        self.assertEqual(summary.unlabeled_controls[0]["testId"], "btn_orphan")
        self.assertEqual(summary.live_regions, 1)

    def test_evaluate_task_budget_checks_steps_and_time(self):
        ok = e2e_ux.evaluate_task_budget("pay_dues", steps_taken=2, max_steps=2, elapsed_seconds=1.45, max_seconds=5.0)
        self.assertTrue(ok.passed_step_budget)
        self.assertTrue(ok.passed_time_budget)

        slow = e2e_ux.evaluate_task_budget("pay_dues", steps_taken=4, max_steps=2, elapsed_seconds=6.2, max_seconds=5.0)
        self.assertFalse(slow.passed_step_budget)
        self.assertFalse(slow.passed_time_budget)

    def test_write_ux_artifact_persists_json(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = e2e_ux.write_ux_artifact("resident-home", {"screen": "resident-home", "ok": True}, Path(tmp))
            self.assertTrue(out.is_file())
            parsed = json.loads(out.read_text(encoding="utf-8"))
            self.assertEqual(parsed["screen"], "resident-home")
            self.assertTrue(parsed["ok"])


if __name__ == "__main__":
    unittest.main()
