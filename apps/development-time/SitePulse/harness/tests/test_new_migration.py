"""new_migration.py names migrations so parallel branches cannot collide."""

import sys
import tempfile
import unittest
from datetime import datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))

import new_migration  # noqa: E402

NOW = datetime(2026, 12, 26, 9, 5, 7, tzinfo=timezone.utc)


class NewMigrationTest(unittest.TestCase):
    def test_name_carries_the_utc_timestamp(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = new_migration.create("Add unit-floor", Path(tmp), NOW)
            self.assertEqual(path.name, "V20261226090507__add_unit_floor.sql")
            self.assertEqual(path.read_text(encoding="utf-8"), "-- add unit floor\n")

    def test_same_second_and_empty_name_are_refused(self):
        with tempfile.TemporaryDirectory() as tmp:
            new_migration.create("first", Path(tmp), NOW)
            for name in ("second", "--"):
                with self.assertRaises(ValueError):
                    new_migration.create(name, Path(tmp), NOW)


if __name__ == "__main__":
    unittest.main()
