"""Review detection never auto-stops unless an idle timeout is requested."""
import unittest

from scripts import harness_coordinator as cli


class IdleTimeoutDefaultTests(unittest.TestCase):
    def test_review_commands_never_auto_stop_by_default(self) -> None:
        parser = cli.build_parser()
        for command in ("review-serve", "review-event"):
            with self.subTest(command=command):
                self.assertEqual(parser.parse_args([command]).idle_timeout, 0)

    def test_idle_timeout_can_still_be_set(self) -> None:
        parser = cli.build_parser()
        self.assertEqual(parser.parse_args(["review-serve", "--idle-timeout", "60"]).idle_timeout, 60)


if __name__ == "__main__":
    unittest.main()
