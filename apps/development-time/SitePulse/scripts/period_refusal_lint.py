#!/usr/bin/env python3
"""Lint: Enforces that every period/fiscal-year refusal carries an RC-1..RC-10 code.

Checks:
1. `missing-rc-code`: Any period/fiscal-year refusal in backend services
   (e.g. closed period accrual/charge/edit, reopen order, locked year,
   close order/checks) must reference `PeriodRefusalCode::Rc...` or an explicit
   `RC-1`..`RC-10` code in the error message.
2. `catalogue-completeness`: Both Rust (`period_refusal.rs`) and Flutter
   (`period_refusal_catalogue.dart`) must define all 10 codes `RC-1`..`RC-10`.

3. `screen-bypasses-catalogue` (FB-3), in `flutter/lib`:
   - no hand-written `RC-N` code or backend refusal wording, import or not;
   - a file calling `PeriodRefusalCatalogue.parseCode` also calls
     `forCode`/`resolve`, or names the file that does with
     `// period-refusal: shown by <file>.dart`.

Usage:
    python3 scripts/period_refusal_lint.py
    python3 scripts/period_refusal_lint.py --json
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from dataclasses import asdict, dataclass
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RUST_CATALOGUE = (
    ROOT / "backend" / "crates" / "sitepulse-domain" / "src" / "domain" / "period_refusal.rs"
)
FLUTTER_CATALOGUE = (
    ROOT
    / "flutter"
    / "packages"
    / "sitepulse_domain"
    / "lib"
    / "domain"
    / "errors"
    / "period_refusal_catalogue.dart"
)
BACKEND_SRC = ROOT / "backend" / "src"
FLUTTER_LIB = ROOT / "flutter" / "lib"
TEXT_LOOKUP_RE = re.compile(r"PeriodRefusalCatalogue\s*\.\s*(?:forCode|resolve)\b")
SHOWN_BY_RE = re.compile(r"// period-refusal: shown by ([\w]+\.dart)")
# Backend wording that must never be matched or shown by a Flutter screen itself.
SCREEN_REFUSAL_PHRASES = (
    "reopen later billing periods first",
    "a locked fiscal year cannot be reopened",
    "is closed and cannot be accrued",
    "open a period before posting",
    "close earlier billing periods first",
)

RC_CODE_RE = re.compile(r"\bRC-(?:10|[1-9])\b|PeriodRefusalCode::Rc(?:10|[1-9])\b")

# Period refusal messages that must carry an RC code (RC-1..RC-10).
# Limitation: matches known period-refusal phrases across all of `backend/src/`.
PERIOD_REFUSAL_PHRASES = (
    "is closed and cannot be accrued",
    "is closed. Record the payment",
    "is closed; add the missing liability",
    "open a period before posting",
    "Reopen later billing periods first",
    "locked fiscal year cannot be reopened",
    "Close earlier billing periods first",
    "Billing period close checks are not satisfied",
    "kapalı bir aya ait",
)


@dataclass
class Finding:
    rule: str
    file: str
    line: int
    text: str


def check_catalogue_completeness(root: Path = ROOT) -> list[Finding]:
    findings: list[Finding] = []
    rust_path = root / RUST_CATALOGUE.relative_to(ROOT)
    dart_path = root / FLUTTER_CATALOGUE.relative_to(ROOT)
    for label, path in (("rust-catalogue", rust_path), ("flutter-catalogue", dart_path)):
        if not path.exists():
            findings.append(
                Finding(
                    rule="catalogue-completeness",
                    file=str(path.relative_to(root)),
                    line=1,
                    text=f"Missing {label} file",
                )
            )
            continue
        content = path.read_text(encoding="utf-8")
        for idx in range(1, 11):
            token = f'"RC-{idx}"' if label == "rust-catalogue" else f"'RC-{idx}'"
            if token not in content:
                findings.append(
                    Finding(
                        rule="catalogue-completeness",
                        file=str(path.relative_to(root)),
                        line=1,
                        text=f"Missing {token} in {label}",
                    )
                )
    return findings


def scan_service_file(path: Path, root: Path = ROOT) -> list[Finding]:
    findings: list[Finding] = []
    lines = path.read_text(encoding="utf-8").splitlines()
    for idx, line in enumerate(lines, start=1):
        if any(phrase in line for phrase in PERIOD_REFUSAL_PHRASES):
            window_start = max(0, idx - 4)
            window_end = min(len(lines), idx + 3)
            window = "\n".join(lines[window_start:window_end])
            if not RC_CODE_RE.search(window):
                findings.append(
                    Finding(
                        rule="missing-rc-code",
                        file=str(path.relative_to(root)),
                        line=idx,
                        text=line.strip(),
                    )
                )
    return findings


def _resolves_text(content: str) -> bool:
    return bool(TEXT_LOOKUP_RE.search(content))


def scan_flutter_file(path: Path, root: Path = ROOT) -> list[Finding]:
    """Flags Flutter code that handles a period refusal without its text (FB-3).

    Static only: a screen that drops the server error without reading its code
    (no `parseCode`, no refusal wording) cannot be seen here. Widget and
    controller tests cover those paths. It also checks per file, not per call:
    one `forCode`/`resolve` clears every `parseCode` in that file, and only the
    first `shown by` comment is read.
    """
    if path.name == "period_refusal_catalogue.dart":
        return []
    content = path.read_text(encoding="utf-8")
    rel = str(path.relative_to(root))
    findings: list[Finding] = []
    handed_off = False
    shown_by = SHOWN_BY_RE.search(content)
    if shown_by:
        lib_dir = root / FLUTTER_LIB.relative_to(ROOT)
        handed_off = any(
            _resolves_text(target.read_text(encoding="utf-8"))
            for target in lib_dir.rglob(shown_by.group(1))
        )
    for idx, line in enumerate(content.splitlines(), start=1):
        if line.lstrip().startswith("//"):
            continue
        lowered = line.lower()
        hand_written = RC_CODE_RE.search(line) or any(
            p in lowered for p in SCREEN_REFUSAL_PHRASES
        )
        dropped = (
            "PeriodRefusalCatalogue.parseCode(" in line
            and not handed_off
            and not _resolves_text(content)
        )
        if hand_written or dropped:
            findings.append(
                Finding(
                    rule="screen-bypasses-catalogue",
                    file=rel,
                    line=idx,
                    text=line.strip(),
                )
            )
    return findings


def run_lint(root: Path = ROOT) -> list[Finding]:
    findings = check_catalogue_completeness(root)
    src_dir = root / BACKEND_SRC.relative_to(ROOT)
    if src_dir.exists():
        for target in sorted(src_dir.rglob("*.rs")):
            findings.extend(scan_service_file(target, root))
    lib_dir = root / FLUTTER_LIB.relative_to(ROOT)
    if lib_dir.exists():
        for target in sorted(lib_dir.rglob("*.dart")):
            findings.extend(scan_flutter_file(target, root))
    return findings


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--json", action="store_true", help="Output JSON report")
    args = parser.parse_args(argv)

    findings = run_lint(ROOT)
    if args.json:
        print(
            json.dumps(
                {
                    "ok": len(findings) == 0,
                    "findings": [asdict(f) for f in findings],
                },
                indent=2,
            )
        )
    else:
        if findings:
            for f in findings:
                print(f"{f.file}:{f.line}: [{f.rule}] {f.text}", file=sys.stderr)
            print(f"FAILED: {len(findings)} period refusal violation(s).", file=sys.stderr)
        else:
            print("PASSED: All period refusals carry RC-1..RC-10 codes and catalogues are complete.")
    return 0 if not findings else 1


if __name__ == "__main__":
    raise SystemExit(main())
