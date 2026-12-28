import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "e2e"))

from support.browser import chromium_fallback  # noqa: E402


def playwright_with(executable: Path):
    return SimpleNamespace(chromium=SimpleNamespace(executable_path=str(executable)))


class ChromiumFallbackTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.present = Path(directory.name) / "present"
        self.present.touch()
        self.missing = Path(directory.name) / "missing"

    def test_keeps_the_playwright_build_when_it_is_installed(self):
        self.assertEqual({}, chromium_fallback(playwright_with(self.present), self.present))

    def test_uses_the_preinstalled_build_when_the_playwright_build_is_missing(self):
        self.assertEqual(
            {"executable_path": str(self.present)},
            chromium_fallback(playwright_with(self.missing), self.present),
        )

    def test_changes_nothing_when_neither_build_exists(self):
        self.assertEqual({}, chromium_fallback(playwright_with(self.missing), self.missing))


if __name__ == "__main__":
    unittest.main()
