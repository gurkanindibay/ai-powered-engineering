import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))

import po_journey_session as session  # noqa: E402


def node(role, text, identifier=""):
    return {"role": role, "text": text, "id": identifier, "value": "", "flags": "",
            "x": 0, "y": 0, "w": 10, "h": 10}


class PoJourneySessionTest(unittest.TestCase):
    def test_testers_get_separate_ports_and_databases(self):
        self.assertEqual(session.ports(3), {"api": 8103, "web": 9103, "control": 7003})
        self.assertNotEqual(session.database(1), session.database(2))
        with self.assertRaises(ValueError):
            session.ports(0)

    def test_bundle_is_retargeted_or_refused(self):
        self.assertEqual(session.point_bundle_at('a="http://localhost:8180"', 8102),
                         'a="http://localhost:8102"')
        with self.assertRaises(ValueError):
            session.point_bundle_at('a="http://localhost:9999"', 8102)

    def test_exact_button_label_wins_over_partial_text(self):
        nodes = [node("", "Kaydet ve kapat"), node("button", "Kaydet", "btn_save")]
        self.assertIs(session.find_node(nodes, "text=Kaydet"), nodes[1])
        self.assertIs(session.find_node(nodes, "id=btn_save"), nodes[1])
        self.assertIs(session.find_node(nodes, "0"), nodes[0])
        for missing in ("text=Sil", "id=none", "9"):
            with self.assertRaises(ValueError):
                session.find_node(nodes, missing)

    def test_tree_listing_keeps_indexes_when_filtered(self):
        nodes = [node("button", "Sil"), node("button", "Kaydet")]
        self.assertTrue(session.describe(nodes, "kaydet").startswith("[1] button"))


if __name__ == "__main__":
    unittest.main()
