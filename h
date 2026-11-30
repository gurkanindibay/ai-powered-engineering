#!/usr/bin/env python3
"""Short phone-friendly controls for the local engineering harness."""

from __future__ import annotations

import argparse
import json
import sys
import urllib.error
import urllib.request
from pathlib import Path


BASE_URL = "http://127.0.0.1:9096"


def request(path: str, payload: dict[str, str] | None = None) -> dict:
    headers = {"Accept": "application/json"}
    data = None
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        headers.update(
            {
                "Content-Type": "application/json",
                "Origin": BASE_URL,
                "Sec-Fetch-Site": "same-origin",
            }
        )
    req = urllib.request.Request(f"{BASE_URL}{path}", data=data, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=8) as response:
            return json.loads(response.read())
    except urllib.error.HTTPError as exc:
        try:
            detail = json.loads(exc.read()).get("error", str(exc))
        except (ValueError, OSError):
            detail = str(exc)
        raise RuntimeError(str(detail)) from exc
    except (urllib.error.URLError, TimeoutError) as exc:
        raise RuntimeError("Harness console is offline; start it with ./h up") from exc


def main() -> int:
    parser = argparse.ArgumentParser(prog="h", description="Short harness controls")
    parser.add_argument("command", choices=("s", "status", "rr", "restart-review", "up"))
    parser.add_argument("--json", action="store_true", help="print machine-readable output")
    args = parser.parse_args()

    if args.command in {"s", "status"}:
        data = request("/api/services")
        services = data.get("services", {})
        if args.json:
            print(json.dumps(data, indent=2, sort_keys=True))
            return 0
        for name in ("console", "coordinator", "review_dispatcher"):
            state = services.get(name, {})
            label = "review" if name == "review_dispatcher" else name
            print(f"{label}: {state.get('status', 'unknown')}")
        return 0

    if args.command == "up":
        root = Path(__file__).resolve().parent
        import subprocess

        result = subprocess.run(
            [sys.executable, str(root / "scripts/harness_stack.py"), "up", "--json"],
            cwd=root,
            check=False,
        )
        return result.returncode

    result = request(
        "/api/services/action",
        {
            "service": "review_dispatcher",
            "action": "restart",
            "confirm": "RESTART REVIEW_DISPATCHER",
            "actor": "phone-shell",
        },
    )
    if args.json:
        print(json.dumps(result, indent=2, sort_keys=True))
        return 0
    print(f"review: {result.get('status', 'restart requested')}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except RuntimeError as exc:
        print(f"h: {exc}", file=sys.stderr)
        raise SystemExit(1)
