"""Guard the UI translations for literal backend auth and business errors."""

from __future__ import annotations

import re
import unittest
from pathlib import Path


SITEPULSE_ROOT = Path(__file__).resolve().parents[2]
BACKEND_SOURCE = SITEPULSE_ROOT / "backend" / "src"
APP_STRINGS = SITEPULSE_ROOT / "flutter" / "lib" / "l10n" / "app_strings.dart"
ERROR_CALL = re.compile(
    r"(?:AppError::(?:forbidden|unauthorized|business_rule|Forbidden|Unauthorized|BusinessRule)"
    r"|(?:FinanceError|IdentityError|PaymentError|ExitSettlementDbError)::"
    r"(?:Forbidden|Unauthorized|BusinessRule))\s*\("
)
STRING_LITERAL = re.compile(r'"((?:\\.|[^"\\])*)"')
STRING_CONSTANT = re.compile(
    r'\bconst\s+([A-Z][A-Z0-9_]*)\s*:\s*&str\s*=\s*"((?:\\.|[^"\\])*)"'
)
CONSTANT_NAME = re.compile(r"\b[A-Z][A-Z0-9_]{2,}\b")
TURKISH_CHARACTERS = "çğıöşüÇĞİÖŞÜ"


def _parenthesized_body(source: str, opening: int) -> str:
    depth = 0
    in_string = False
    escaped = False
    for index in range(opening, len(source)):
        character = source[index]
        if in_string:
            if escaped:
                escaped = False
            elif character == "\\":
                escaped = True
            elif character == '"':
                in_string = False
            continue
        if character == '"':
            in_string = True
        elif character == "(":
            depth += 1
        elif character == ")":
            depth -= 1
            if depth == 0:
                return source[opening + 1 : index]
    return ""


def backend_error_messages(source_root: Path = BACKEND_SOURCE) -> list[str]:
    messages: set[str] = set()
    for source_path in source_root.rglob("*.rs"):
        source = source_path.read_text(encoding="utf-8")
        constants = dict(STRING_CONSTANT.findall(source))
        for call in ERROR_CALL.finditer(source):
            opening = source.find("(", call.start())
            arguments = _parenthesized_body(source, opening)
            messages.update(STRING_LITERAL.findall(arguments))
            messages.update(
                constants[name]
                for name in CONSTANT_NAME.findall(arguments)
                if name in constants
            )
    return sorted(messages)


def uncovered_english_messages(messages: list[str], localization_source: str) -> list[str]:
    localized_source = localization_source.lower().replace(r"\(", "(").replace(r"\)", ")")
    uncovered: list[str] = []
    for message in messages:
        if any(character in message for character in TURKISH_CHARACTERS):
            continue
        normalized = message.lower()
        candidates = [normalized]
        without_qualifier = normalized.removesuffix(" (four-eyes)")
        if without_qualifier != normalized:
            candidates.append(without_qualifier)
        candidates.extend(candidate.rstrip(".!?") for candidate in tuple(candidates))
        if any(candidate in localized_source for candidate in candidates):
            continue
        if "{}" in normalized:
            prefix, suffix = normalized.split("{}", maxsplit=1)
            if prefix in localized_source and suffix in localized_source:
                continue
        uncovered.append(message)
    return uncovered


class BackendErrorLocalizationContractTests(unittest.TestCase):
    def test_backend_error_literals_are_localized_in_the_ui(self) -> None:
        localization_source = APP_STRINGS.read_text(encoding="utf-8")
        uncovered = uncovered_english_messages(
            backend_error_messages(), localization_source
        )

        self.assertEqual([], uncovered, "Add Turkish mappings for backend errors")

    def test_unmapped_backend_message_is_reported(self) -> None:
        self.assertEqual(
            ["New access-denied detail"],
            uncovered_english_messages(
                ["New access-denied detail"],
                "static String localizeBackendMessage(String message) => '...';",
            ),
        )


if __name__ == "__main__":
    unittest.main()
