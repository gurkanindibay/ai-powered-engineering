"""Load reviewed journey charters and resolve them against the test catalogue."""

from __future__ import annotations

import json
import re
from dataclasses import dataclass
from decimal import Decimal
from pathlib import Path

from pm_scenarios import EXPECTED_TOTALS, PERSONAS


VIEWPORTS = {"desktop": (1280, 800), "mobile": (375, 812)}
UX_STANDARDS = {f"UX-{number:02d}" for number in range(1, 13)}
RESIDENTS = {person["key"]: person for person in PERSONAS["reference_residents"]}
ROLES = {
    "manager_simple_site": "manager",
    "manager_reviewer": "manager",
    "accountant": "accountant",
    "auditor": "auditor",
    "saas_admin": "saas_admin",
    **{f"resident_{key}": "resident" for key in RESIDENTS},
}
DECIMAL_STRING = re.compile(r"-?\d+\.\d{2}")
RESIDENT_PRESETS = {"F2", "F4", "F5", "F6", "F7", "F8", "F8_CAPITAL", "F9", "F9_RECON", "F10", "F10_GOVERNANCE"}


def read_yaml(path: Path) -> object:
    raw = path.read_text(encoding="utf-8")
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        try:
            import yaml
        except ImportError as error:
            raise ValueError("Install the E2E requirements to read YAML charters.") from error
        try:
            return yaml.safe_load(raw)
        except yaml.YAMLError as error:
            raise ValueError(f"{path.name}: {error}") from error


@dataclass(frozen=True)
class ScreenCheck:
    screen: str
    text: str
    total: str | None = None
    amount: Decimal | None = None


@dataclass(frozen=True)
class Charter:
    id: str
    persona: str
    preset: str
    goal: str
    success: tuple[ScreenCheck, ...]
    clicks: int
    minutes: int
    tokens: int
    covers: tuple[str, ...]
    ux_focus: tuple[str, ...]
    viewports: tuple[str, ...]

    @property
    def role(self) -> str:
        return ROLES[self.persona]


def text_field(data: dict, key: str) -> str:
    value = data.get(key)
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{key} must be a nonempty string")
    return value.strip()


def choices(data: dict, key: str, known: set[str]) -> tuple[str, ...]:
    values = data.get(key)
    if not isinstance(values, list) or not values:
        raise ValueError(f"{key} must be a nonempty list")
    normalized = []
    for value in values:
        item = value.removeprefix("@") if key == "covers" and isinstance(value, str) else value
        if not isinstance(item, str) or item not in known:
            raise ValueError(f"Unknown {key} entry {value!r}")
        if item in normalized:
            raise ValueError(f"Duplicate {key} entry {value!r}")
        normalized.append(item)
    return tuple(normalized)


def screen_check(row: object, preset: str) -> ScreenCheck:
    if not isinstance(row, dict) or row.keys() - {"screen", "text", "total", "amount"}:
        raise ValueError("Success checks require screen and text with an optional total or amount")
    screen = text_field(row, "screen")
    text = text_field(row, "text")
    if "total" in row:
        total = text_field(row, "total")
        expected = EXPECTED_TOTALS[preset].get(total)
        if "amount" in row or not isinstance(expected, (str, Decimal)):
            raise ValueError(f"Invalid monetary preset total {total!r}")
        return ScreenCheck(screen, text, total=total)
    if "amount" in row:
        amount = row["amount"]
        if not isinstance(amount, str) or not DECIMAL_STRING.fullmatch(amount):
            raise ValueError("amount must be a quoted Decimal string with two decimal places")
        return ScreenCheck(screen, text, amount=Decimal(amount))
    return ScreenCheck(screen, text)


def parse_charter(data: object, scenario_ids: set[str]) -> Charter:
    if not isinstance(data, dict):
        raise ValueError("Charter must be a mapping")
    unknown = data.keys() - {"id", "title", "persona", "preset", "goal", "success", "budgets", "covers", "ux_focus", "viewports"}
    if unknown:
        raise ValueError(f"Unknown charter fields: {sorted(map(str, unknown))}")
    journey_id = text_field(data, "id")
    if not re.fullmatch(r"J-[A-Z0-9]+(?:-[A-Z0-9]+)*-\d{2,}", journey_id):
        raise ValueError(f"Invalid journey ID {journey_id!r}")
    persona = text_field(data, "persona")
    preset = text_field(data, "preset")
    if persona not in ROLES:
        raise ValueError(f"Unknown persona {persona!r}")
    if preset not in EXPECTED_TOTALS:
        raise ValueError(f"Unknown preset {preset!r}")
    if persona.startswith("resident_") and preset not in RESIDENT_PRESETS:
        raise ValueError(f"Preset {preset} does not seed resident accounts")
    if persona == "manager_reviewer" and preset not in {"F6", "F9", "F9_RECON"}:
        raise ValueError(f"Preset {preset} does not seed a second manager")
    budgets = data.get("budgets")
    if not isinstance(budgets, dict) or budgets.keys() - {"clicks", "minutes", "tokens"}:
        raise ValueError("budgets must contain clicks and minutes and may specify tokens")
    limits = (budgets.get("clicks"), budgets.get("minutes"), budgets.get("tokens", 120000))
    if any(type(limit) is not int or limit <= 0 for limit in limits):
        raise ValueError("Click, time and token budgets must be positive integers")
    success = data.get("success")
    if not isinstance(success, list) or not success:
        raise ValueError("success must be a nonempty list of screen checks")
    return Charter(
        journey_id, persona, preset, text_field(data, "goal"),
        tuple(screen_check(row, preset) for row in success), *limits,
        choices(data, "covers", scenario_ids),
        choices(data, "ux_focus", UX_STANDARDS),
        choices(data, "viewports", VIEWPORTS.keys()),
    )


def load_charters(directory: Path, scenario_ids: set[str]) -> dict[str, Charter]:
    charters = {}
    for path in sorted(directory.glob("*.yaml")):
        try:
            charter = parse_charter(read_yaml(path), scenario_ids)
            if charter.id in charters:
                raise ValueError(f"Duplicate journey ID {charter.id}")
            charters[charter.id] = charter
        except ValueError as error:
            raise ValueError(f"{path.name}: {error}") from error
    if not charters:
        raise ValueError(f"No journey charters in {directory}")
    return charters


def load_rubric(path: Path) -> dict:
    rubric = read_yaml(path)
    if not isinstance(rubric, dict) or not rubric:
        raise ValueError(f"{path.name}: rubric must be a nonempty mapping")
    covered = set()
    for name, dimension in rubric.items():
        if not isinstance(name, str) or not name.strip() or not isinstance(dimension, dict):
            raise ValueError(f"{path.name}: invalid rubric dimension {name!r}")
        standards = choices(dimension, "standards", UX_STANDARDS)
        anchors = dimension.get("anchors")
        if not isinstance(anchors, list) or len(anchors) != 5 or not all(
            isinstance(anchor, str) and anchor.strip() for anchor in anchors
        ):
            raise ValueError(f"{path.name}: {name} must have five nonempty score anchors")
        covered.update(standards)
    if missing := UX_STANDARDS - covered:
        raise ValueError(f"{path.name}: missing UX standards {', '.join(sorted(missing))}")
    return rubric


def persona_account(charter: Charter, manifest: dict) -> dict:
    people = manifest["personas"]
    if charter.persona == "manager_simple_site":
        return people[0]
    if charter.persona == "manager_reviewer":
        return people[1]
    if charter.role == "resident":
        resident = RESIDENTS[charter.persona.removeprefix("resident_")]
        for person in people:
            if person.get("unit") == resident["unit"] and person.get("role") == resident["role"]:
                return person
    for person in people:
        if person.get("role") == charter.role.upper():
            return person
    raise ValueError(f"Preset {charter.preset} has no account for {charter.persona}")
