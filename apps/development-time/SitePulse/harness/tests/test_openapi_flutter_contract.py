"""Unit tests for Flutter route coverage in the OpenAPI contract."""

from __future__ import annotations

import json
import tempfile
import unittest
from pathlib import Path

import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))

from openapi_flutter_contract import check_contract


class OpenApiFlutterContractTests(unittest.TestCase):
    def test_interpolated_flutter_routes_match_openapi_templates(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            flutter_lib = root / "lib"
            flutter_lib.mkdir()
            (flutter_lib / "api.dart").write_text(
                "final path = '/api/v1/residents/$unitId/payment-intents';\n",
                encoding="utf-8",
            )
            openapi_path = root / "openapi.json"
            openapi_path.write_text(
                json.dumps({"paths": {"/api/v1/residents/{id}/payment-intents": {}}}),
                encoding="utf-8",
            )

            report = check_contract(flutter_lib, openapi_path)

        self.assertTrue(report["passed"])
        self.assertEqual(report["routes_checked"], 1)

    def test_route_missing_from_openapi_fails_contract(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            flutter_lib = root / "lib"
            flutter_lib.mkdir()
            (flutter_lib / "api.dart").write_text(
                "final path = '/api/v1/residents/search';\n",
                encoding="utf-8",
            )
            openapi_path = root / "openapi.json"
            openapi_path.write_text(json.dumps({"paths": {}}), encoding="utf-8")

            report = check_contract(flutter_lib, openapi_path)

        self.assertFalse(report["passed"])
        self.assertEqual(report["missing"][0]["route"], "/api/v1/residents/search")


if __name__ == "__main__":
    unittest.main()
