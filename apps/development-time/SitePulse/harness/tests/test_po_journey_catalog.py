import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))

import po_journey_catalog as catalog  # noqa: E402

BUILD = "abcdef12"


def journey(name: str, **changes) -> dict:
    return {"id": name, "rev": 1, "status": "active", "persona": "site manager", "preset": "F5",
            "goal": "See who is late", "stories": "02-01", "ux_focus": "UX-07"} | changes


class CatalogueTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.save([journey("J-MGR-01"), journey("J-MGR-02")])

    def save(self, rows):
        path = self.root / "catalogue" / "manager.json"
        path.parent.mkdir(exist_ok=True)
        path.write_text(json.dumps({"title": "Manager", "issue": "#1", "journeys": rows}))

    def found(self):
        return catalog.problems(self.root, charters=self.root / "none")

    def scored_run(self, day, experience):
        name = catalog.new_run(self.root, BUILD, day, [])
        catalog.record(self.root, name, "J-MGR-01", "scored", 90, experience, [7])
        return name

    def test_committed_catalogue_and_generated_files_are_current(self):
        self.assertEqual(catalog.main(["lint"]), 0)

    def test_changed_goal_needs_a_new_revision(self):
        self.scored_run("2027-01-01", 60)
        self.save([journey("J-MGR-01", goal="Remind late payers"), journey("J-MGR-02")])
        self.assertIn("raise its rev", self.found()[0])
        self.save([journey("J-MGR-01", goal="Remind late payers", rev=2), journey("J-MGR-02")])
        self.assertEqual(self.found(), [])
        self.assertIn("J-MGR-01", catalog.due(self.root))

    def test_compare_leaves_out_changed_journeys(self):
        old = self.scored_run("2027-01-01", 60)
        same = self.scored_run("2027-02-01", 80)
        self.assertEqual(catalog.compare(self.root, old, same)["ux_grade"], [60, 80])
        self.save([journey("J-MGR-01", preset="F7", rev=2), journey("J-MGR-02")])
        changed = self.scored_run("2027-03-01", 90)
        result = catalog.compare(self.root, old, changed)
        self.assertEqual(result["changed"], ["J-MGR-01"])
        self.assertIsNone(result["ux_grade"])

    def test_retired_journey_keeps_history_and_leaves_new_runs(self):
        self.scored_run("2027-01-01", 60)
        self.save([journey("J-MGR-01", status="retired", retired_reason="Removed"), journey("J-MGR-02")])
        self.assertEqual(self.found(), [])
        name = catalog.new_run(self.root, BUILD, "2027-02-01", [])
        self.assertEqual([row["journey"] for row in catalog.find_run(self.root, name)["results"]], ["J-MGR-02"])

    def test_deleting_a_run_journey_is_refused(self):
        self.scored_run("2027-01-01", 60)
        self.save([journey("J-MGR-02")])
        self.assertIn("retire journeys", self.found()[0])

    def test_scored_result_needs_both_scores_and_runs_are_not_overwritten(self):
        name = catalog.new_run(self.root, BUILD, "2027-01-01", [])
        with self.assertRaises(ValueError):
            catalog.record(self.root, name, "J-MGR-01", "scored", 90, None, [])
        with self.assertRaises(ValueError):
            catalog.new_run(self.root, BUILD, "2027-01-01", [])


if __name__ == "__main__":
    unittest.main()
