"""The harness mutation catalogue must keep matching the harness code."""
import importlib.util
import os
from pathlib import Path
import sys
import unittest

ROOT = Path(__file__).resolve().parents[2]
CATALOGUE = ROOT / "config" / "engineering-harness" / "mutation-scenarios.toml"


def load_runner():
    spec = importlib.util.spec_from_file_location("harness_mutation_runner",
                                                  ROOT / "scripts" / "mutation_scenarios.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


class HarnessMutationCatalogueTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.runner = load_runner()
        cls.catalogue = cls.runner.load_catalogue(CATALOGUE)

    # Without this skip the drift check itself would "kill" every applied mutant.
    @unittest.skipIf(os.environ.get("SITEPULSE_MUTATION_ACTIVE"), "a mutant is applied; drift is expected")
    def test_every_scenario_applies_to_the_current_code(self):
        self.assertTrue(self.catalogue.scenarios)
        self.assertEqual(self.runner.validate(self.catalogue, ROOT), [])

    def test_every_scenario_targets_the_engineering_harness(self):
        for scenario in self.catalogue.scenarios:
            self.assertTrue(scenario.file.startswith((
                "scripts/engineering_harness/",
                "scripts/harness_console/",
                "scripts/harness_coordinator.py",
            )), scenario.id)
            self.assertTrue(scenario.intent.strip(), scenario.id)
