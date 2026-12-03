#!/usr/bin/env python3
"""Check that literal Flutter API routes exist in the committed OpenAPI contract."""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
FLUTTER_LIB = ROOT / "flutter" / "lib"
DATA_LIB = ROOT / "flutter" / "packages" / "sitepulse_data" / "lib"
OPENAPI = ROOT / "docs" / "api" / "openapi.json"
ROUTE_LITERAL = re.compile(r"['\"]([^'\"\r\n]*?/api/v1/[^'\"\r\n]*)['\"]")
INTERPOLATION = re.compile(r"\$\{[^}]+\}|\$[A-Za-z_][A-Za-z0-9_]*")


def _route_template(value: str) -> str:
    """Convert Dart interpolation to a path parameter and drop query strings."""
    route = value[value.index("/api/v1/") :].split("?", 1)[0].split("#", 1)[0]
    route = INTERPOLATION.sub("{param}", route)
    return route.rstrip("/") or "/"


def _same_route(candidate: str, declared: str) -> bool:
    candidate_parts = candidate.strip("/").split("/")
    declared_parts = declared.strip("/").split("/")
    if len(candidate_parts) != len(declared_parts):
        return False
    return all(
        actual.startswith("{") and actual.endswith("}")
        or expected.startswith("{") and expected.endswith("}")
        or actual == expected
        for actual, expected in zip(candidate_parts, declared_parts)
    )


def check_contract(
    flutter_lib: Path = FLUTTER_LIB, openapi_path: Path = OPENAPI
) -> dict[str, Any]:
    """Return machine-readable route coverage results."""
    spec = json.loads(openapi_path.read_text(encoding="utf-8"))
    declared = sorted(
        path for path in spec.get("paths", {}) if path.startswith("/api/v1/")
    )
    calls: set[tuple[str, str]] = set()
    source_roots = [flutter_lib]
    if flutter_lib == FLUTTER_LIB and DATA_LIB.exists():
        source_roots.append(DATA_LIB)
    for source_root in source_roots:
        for source in sorted(source_root.rglob("*.dart")):
            content = source.read_text(encoding="utf-8")
            content = "\n".join(
                line for line in content.splitlines() if not line.lstrip().startswith("//")
            )
            for match in ROUTE_LITERAL.finditer(content):
                try:
                    file = source.relative_to(ROOT).as_posix()
                except ValueError:
                    file = source.relative_to(source_root).as_posix()
                calls.add((_route_template(match.group(1)), file))

    missing = [
        {"route": route, "file": file}
        for route, file in sorted(calls)
        if not any(_same_route(route, endpoint) for endpoint in declared)
    ]
    return {
        "passed": not missing,
        "openapi": openapi_path.relative_to(ROOT).as_posix()
        if openapi_path.is_relative_to(ROOT)
        else str(openapi_path),
        "routes_checked": len(calls),
        "declared_routes": len(declared),
        "missing": missing,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--json", action="store_true", help="Print JSON report")
    parser.add_argument("--check", action="store_true", help="Exit nonzero when routes are missing")
    args = parser.parse_args()
    report = check_contract()
    if args.json:
        print(json.dumps(report, indent=2, sort_keys=True))
    else:
        print(
            f"openapi-flutter-contract: {report['routes_checked']} Flutter routes, "
            f"{report['declared_routes']} OpenAPI routes, "
            f"{len(report['missing'])} missing"
        )
        for item in report["missing"]:
            print(f"  {item['file']}: {item['route']}")
    return 0 if report["passed"] or not args.check else 1


if __name__ == "__main__":
    sys.exit(main())
