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
RUST_IMPORT = re.compile(
    r"\buse\s+[^;{}]*?::([A-Z][A-Z0-9_]*)(?:\s+as\s+([A-Z][A-Z0-9_]*))?\s*;",
    re.DOTALL,
)
CONSTANT_REFERENCE = re.compile(r"(?:\b[A-Za-z_][\w]*::)*([A-Z][A-Z0-9_]*)\b")
TURKISH_CHARACTERS = "çğıöşüÇĞİÖŞÜ"
DART_STRING = re.compile(r"'((?:\\.|[^'\\])*)'")
PLACEHOLDER = re.compile(r"\{[^{}]*\}")


def _matching_delimiter(source: str, opening: int, open_char: str, close_char: str) -> int:
    depth = 0
    quote: str | None = None
    escaped = False
    line_comment = False
    block_comment = False
    index = opening
    while index < len(source):
        character = source[index]
        following = source[index + 1] if index + 1 < len(source) else ""
        if line_comment:
            if character == "\n":
                line_comment = False
        elif block_comment:
            if character == "*" and following == "/":
                block_comment = False
                index += 1
        elif quote:
            if escaped:
                escaped = False
            elif character == "\\":
                escaped = True
            elif character == quote:
                quote = None
        elif character == "/" and following == "/":
            line_comment = True
            index += 1
        elif character == "/" and following == "*":
            block_comment = True
            index += 1
        elif character in ("'", '"'):
            quote = character
        elif character == open_char:
            depth += 1
        elif character == close_char:
            depth -= 1
            if depth == 0:
                return index
        index += 1
    return -1


def _delimited_body(source: str, opening: int, open_char: str, close_char: str) -> str:
    closing = _matching_delimiter(source, opening, open_char, close_char)
    return source[opening + 1 : closing] if closing > opening else ""


def _strip_comments(source: str) -> str:
    output = list(source)
    quote: str | None = None
    escaped = False
    index = 0
    while index < len(source):
        character = source[index]
        following = source[index + 1] if index + 1 < len(source) else ""
        if quote:
            if escaped:
                escaped = False
            elif character == "\\":
                escaped = True
            elif character == quote:
                quote = None
        elif character in ("'", '"'):
            quote = character
        elif character == "/" and following in ("/", "*"):
            block_comment = following == "*"
            output[index] = output[index + 1] = " "
            index += 2
            while index < len(source):
                if (
                    block_comment
                    and source[index] == "*"
                    and index + 1 < len(source)
                    and source[index + 1] == "/"
                ):
                    output[index] = output[index + 1] = " "
                    index += 1
                    break
                if not block_comment and source[index] == "\n":
                    break
                if source[index] != "\n":
                    output[index] = " "
                index += 1
        index += 1
    return "".join(output)


def _rust_constants(source_root: Path) -> dict[str, set[str]]:
    constants: dict[str, set[str]] = {}
    for source_path in source_root.rglob("*.rs"):
        source = source_path.read_text(encoding="utf-8")
        for name, value in STRING_CONSTANT.findall(source):
            constants.setdefault(name, set()).add(value)
    return constants


def _messages_in_error_arguments(
    arguments: str, source: str, constants: dict[str, set[str]]
) -> set[str]:
    messages = set(STRING_LITERAL.findall(arguments))
    imported_names = {
        alias or name: name for name, alias in RUST_IMPORT.findall(source)
    }
    for name in CONSTANT_REFERENCE.findall(arguments):
        # Imported aliases are resolved to their source constant's value by name;
        # globally unique constants also cover fully qualified module references.
        constant_name = imported_names.get(name, name)
        if constant_name in constants and (
            name in imported_names or len(constants[constant_name]) == 1
        ):
            messages.update(constants[constant_name])
    return messages


def backend_error_messages(source_root: Path = BACKEND_SOURCE) -> list[str]:
    constants = _rust_constants(source_root)
    messages: set[str] = set()
    for source_path in source_root.rglob("*.rs"):
        source = source_path.read_text(encoding="utf-8")
        for call in ERROR_CALL.finditer(source):
            opening = source.find("(", call.start())
            arguments = _delimited_body(source, opening, "(", ")")
            messages.update(_messages_in_error_arguments(arguments, source, constants))
    return sorted(messages)


def _localization_method(source: str) -> str:
    source = _strip_comments(source)
    signature = "static String localizeBackendMessage(String message)"
    start = source.find(signature)
    if start < 0:
        return ""
    opening = source.find("{", start + len(signature))
    return _strip_comments(_delimited_body(source, opening, "{", "}"))


def _quoted_strings(source: str) -> set[str]:
    return set(DART_STRING.findall(source))


def _switch_keys(method: str) -> set[str]:
    switch = re.search(
        r"final\s+\w+\s*=\s*switch\s*\(normalized\)\s*\{", method
    )
    if switch is None:
        return set()
    opening = method.find("{", switch.start())
    body = _delimited_body(method, opening, "{", "}")
    keys: set[str] = set()
    for arm_index, arm in enumerate(re.split(r"=>", body)[:-1]):
        if arm_index:
            arm = arm.rsplit(",", maxsplit=1)[-1]
        if re.search(r"(?:^|\s)_\s*$", arm):
            continue
        keys.update(_quoted_strings(arm))
    return {key.lower() for key in keys}


def _contains_needles(method: str) -> set[str]:
    return {
        value.lower()
        for value in re.findall(
            r"(?:normalized|message)\.contains\s*\(\s*'((?:\\.|[^'\\])*)'\s*,?\s*\)",
            method,
        )
    }


def _exact_needles(method: str) -> set[str]:
    return {
        value.lower()
        for value in re.findall(
            r"normalized\s*==\s*'((?:\\.|[^'\\])*)'", method
        )
    }


def _regex_patterns(
    localization_source: str, method: str
) -> list[tuple[str, bool]]:
    localization_source = _strip_comments(localization_source)
    patterns = _reg_exp_literals(method)
    referenced = set(re.findall(r"\b(_\w*Pattern)\b", method))
    for name in referenced:
        declaration = re.search(rf"\b{re.escape(name)}\s*=\s*RegExp\s*\(", localization_source)
        if declaration is None:
            continue
        opening = localization_source.find("(", declaration.start())
        body = _delimited_body(localization_source, opening, "(", ")")
        patterns.extend(_reg_exp_body(body))
    return patterns


def _reg_exp_literals(source: str) -> list[tuple[str, bool]]:
    patterns: list[tuple[str, bool]] = []
    for constructor in re.finditer(r"RegExp\s*\(", source):
        opening = source.find("(", constructor.start())
        patterns.extend(
            _reg_exp_body(_delimited_body(source, opening, "(", ")"))
        )
    return patterns


def _reg_exp_body(body: str) -> list[tuple[str, bool]]:
    case_sensitive = re.search(r"\bcaseSensitive\s*:\s*false\b", body) is None
    return [(pattern, case_sensitive) for pattern in DART_STRING.findall(body)]


def localization_coverage(
    localization_source: str,
) -> tuple[set[str], set[str], set[str], list[str]]:
    method = _localization_method(localization_source)
    return (
        _switch_keys(method),
        _exact_needles(method),
        _contains_needles(method),
        _regex_patterns(localization_source, method),
    )


def uncovered_english_messages(
    messages: list[str], localization_source: str
) -> list[str]:
    switch_keys, exact_needles, contains_needles, regex_patterns = (
        localization_coverage(localization_source)
    )
    compiled_patterns: list[re.Pattern[str]] = []
    for pattern, case_sensitive in regex_patterns:
        try:
            flags = 0 if case_sensitive else re.IGNORECASE
            compiled_patterns.append(re.compile(pattern, flags))
        except re.error:
            continue

    uncovered: list[str] = []
    for message in messages:
        if any(character in message for character in TURKISH_CHARACTERS):
            continue
        original = message.strip()
        normalized = message.lower().strip()
        if normalized in switch_keys or normalized in exact_needles:
            continue
        if any(needle and needle in normalized for needle in contains_needles):
            continue
        if any(pattern.search(original) for pattern in compiled_patterns):
            continue
        placeholders = PLACEHOLDER.findall(normalized)
        placeholder_note = (
            f" (contains unsupported format placeholder(s): {', '.join(placeholders)})"
            if placeholders
            else ""
        )
        uncovered.append(f"{message}{placeholder_note}")
    return uncovered


class BackendErrorLocalizationContractTests(unittest.TestCase):
    def test_backend_error_literals_are_localized_in_the_ui(self) -> None:
        localization_source = APP_STRINGS.read_text(encoding="utf-8")
        uncovered = uncovered_english_messages(
            backend_error_messages(), localization_source
        )

        self.assertEqual([], uncovered, "Add explicit Turkish mappings for backend errors")

    def test_unmapped_generic_text_does_not_count_as_coverage(self) -> None:
        self.assertEqual(
            ["forbidden"],
            uncovered_english_messages(
                ["forbidden"],
                "// 'forbidden' => 'localized'\n"
                "static String localizeBackendMessage(String message) {"
                " final normalized = message.toLowerCase();"
                " final fixed = switch (normalized) {"
                " 'other message' => 'forbidden',"
                " 'another message' => 'other translation', _ => null, };"
                " return '...'; }",
            ),
        )

    def test_switch_contains_and_regex_mappings_are_accepted(self) -> None:
        source = """
        static String localizeBackendMessage(String message) {
          final normalized = message.toLowerCase();
          final fixed = switch (normalized) {
            'resource not found' => 'Turkish',
            _ => null,
          };
          if (normalized.contains('server rejected login input')) return 'Turkish';
          if (RegExp(
              r'^you can only move your own \\((.+)\\) advance$',
              caseSensitive: false,
          ).hasMatch(message)) return 'Turkish';
        }
        """
        self.assertEqual(
            [],
            uncovered_english_messages(
                [
                    "resource not found",
                    "The server rejected login input.",
                    "You can only move your own (A-12) advance",
                ],
                source,
            ),
        )

    def test_regex_case_sensitivity_matches_the_dart_mapper(self) -> None:
        source = """
        static String localizeBackendMessage(String message) {
          if (RegExp(r'^forbidden$').hasMatch(message)) return 'Turkish';
        }
        """
        self.assertEqual(
            ["Forbidden"], uncovered_english_messages(["Forbidden"], source)
        )

    def test_cross_file_imported_constant_is_inventoried(self) -> None:
        from tempfile import TemporaryDirectory

        with TemporaryDirectory() as temporary_directory:
            root = Path(temporary_directory)
            (root / "messages.rs").write_text(
                'pub const ACCESS_DENIED: &str = "A restricted resource";\n',
                encoding="utf-8",
            )
            (root / "handler.rs").write_text(
                "use crate::messages::ACCESS_DENIED as DENIAL_TEXT;\n"
                "fn reject() { return Err(AppError::forbidden(DENIAL_TEXT)); }\n",
                encoding="utf-8",
            )
            self.assertEqual(
                ["A restricted resource"], backend_error_messages(root)
            )

    def test_named_and_positional_placeholders_are_reported_clearly(self) -> None:
        self.assertEqual(
            [
                "Access denied for {name} (contains unsupported format placeholder(s): {name})",
                "Invalid resource {0} (contains unsupported format placeholder(s): {0})",
                "Unable to inspect {path:?} (contains unsupported format placeholder(s): "
                "{path:?})",
            ],
            uncovered_english_messages(
                [
                    "Access denied for {name}",
                    "Invalid resource {0}",
                    "Unable to inspect {path:?}",
                ],
                "static String localizeBackendMessage(String message) { return '...'; }",
            ),
        )


if __name__ == "__main__":
    unittest.main()
