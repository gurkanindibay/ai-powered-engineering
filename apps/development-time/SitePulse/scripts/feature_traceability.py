#!/usr/bin/env python3
"""Epic → story → Gherkin scenario → execution traceability, with run history.

Sources
* stories:    .specify/requirements/EPIC-xx-*.md           (`### STORY-xx-yy: title`)
* scenarios:  .specify/features/EPIC-xx/STORY-xx-yy-*.feature
              tags: @EPIC-xx @STORY-xx-yy on the Feature, @SC-xx-yy-nn on each Scenario,
              @layer:<name>, and @pending (no automation yet) or @linked (verified by a
              non-Gherkin test that declares the scenario)
* links:      `covers: SC-xx-yy-nn` comments in backend/tests and flutter/test, and
              `@pytest.mark.covers("SC-xx-yy-nn")` in e2e/tests
* executions: e2e/.artifacts/executions.jsonl, written by e2e/support/executions.py:
              one record per executed test per run (a scenario, or a test not yet linked to
              one), with a status per Gherkin step
* impact map: .specify/features/impact-map.json: which epics a changed file affects
* history:    every recorded run, committed with the task that produced it:
              .specify/executions/runs/<year>/<run id>.jsonl      one record per scenario
              .specify/executions/reports/<year>/<run id>.md      the run as a readable report
              (--store <dir> or --store git:<branch> keeps it somewhere else)

Commands
  check                 static gate: every story of a migrated epic has a scenario, ids are
                        unique and consistent, links point at real scenarios;
                        --require-run (gate `test-run-recorded`) also fails when a task branch
                        that changes behaviour (backend, flutter, e2e, features) has no recorded
                        run, an affected scenario was never executed on the branch, or the latest
                        execution of any test on the branch is FAIL or ERROR
  affected              which tests the changes on this branch call for: full suite, or smoke plus
                        the affected epics (`gui_e2e.py run --affected` uses it)
  record                append the last run's executions to the history and write its report
  task-report           the "Test report" section for the PR description: gate result, plus the
                        latest run of the current task
  report                latest status per epic, story and scenario (--steps for step detail)
  history <ID>          runs over time for an SC-, STORY- or EPIC- id
  runs                  one line per recorded run: what executed, what regressed or was fixed
  html                  dashboard as one self-contained HTML page (e2e/.artifacts/feature-report.html):
                        latest run, run list, scenario x run matrix, and the tree by feature

Scenario status: PASS, FAIL, ERROR (setup failed), DEFECT (strict xfail: a known defect),
SKIPPED, NOT RUN (automated, no execution recorded), PENDING (no automation yet).
A story takes the worst status of its scenarios, or MISSING when it has none.

Examples
  python3 scripts/feature_traceability.py check --json
  python3 scripts/feature_traceability.py record --task issue-123
  python3 scripts/feature_traceability.py task-report
  python3 scripts/feature_traceability.py check --require-run
  python3 scripts/feature_traceability.py report --epic EPIC-10 --steps
  python3 scripts/feature_traceability.py history SC-10-01-01 --limit 20
  python3 scripts/feature_traceability.py history STORY-10-05 --json
  python3 scripts/feature_traceability.py runs --detail --limit 5
  python3 scripts/feature_traceability.py html --out /tmp/report.html

Exit code: `check` 1 on problems; `report` 1 if a story is FAIL, ERROR or MISSING; otherwise 0.
"""
from __future__ import annotations

import argparse
import ast
import io
import html
import json
import os
import re
import subprocess
import sys
import tempfile
import tokenize
from collections import Counter, defaultdict
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from pathlib import Path

SUITE_WRAPPER = "e2e/tests/test_linked_backend_suites.py"

ROOT = Path(__file__).resolve().parent.parent
REQUIREMENTS = ROOT / ".specify" / "requirements"
FEATURES = ROOT / ".specify" / "features"
EXECUTIONS = ROOT / "e2e" / ".artifacts" / "executions.jsonl"
HTML_REPORT = ROOT / "e2e" / ".artifacts" / "feature-report.html"
RECENT_RUNS = 30
LINK_SOURCES = (("backend/tests", "*.rs"), ("flutter/test", "*.dart"), ("e2e/tests", "*.py"), ("e2e/nightly", "*.py"),
                ("harness/tests", "*.py"), ("scripts", "*.py"))
# Files that quote `covers:` markers as fixtures or documentation, never as real links.
LINK_EXCLUDE = frozenset({"harness/tests/test_feature_traceability.py", "scripts/feature_traceability.py"})
DEFAULT_STORE = str(ROOT / ".specify" / "executions")
# Whether a task branch must commit a recorded run (gate `test-run-recorded`). Off while CI runs
# the suite on every PR and uploads the report as an artifact (scripts/ci_test_report.py).
# $SITEPULSE_REQUIRE_RECORDED_RUN (1/true/yes or 0/false/no) overrides the file.
SETTINGS = ROOT / ".specify" / "executions" / "settings.json"
REQUIRE_RUN_ENV = "SITEPULSE_REQUIRE_RECORDED_RUN"

EPIC_FILE = re.compile(r"^(EPIC-\d{2})-")
EPIC_TITLE = re.compile(r"^#\s+(?:Epic:\s*)?(.+?)\s*$")
STORY_HEADING = re.compile(r"^###\s+(STORY-\d{2}-\d{2}):\s*(.+?)\s*$")
# Read-time aliases preserve append-only execution records after scenario IDs move between stories.
LEGACY_SCENARIO_IDS = {"SC-13-01-14": "SC-13-27-01"}
SCENARIO_ID = re.compile(r"SC-(\d{2})-(\d{2})-\d{2}")
SCENARIO_LINE = re.compile(r"^(Scenario Outline|Scenario Template|Scenario|Example):\s*(.*)$")
STEP_LINE = re.compile(r"^(Given|When|Then|And|But|\*)\s+(.*)$")
COVER_COMMENT = re.compile(r"^\s*(?://|#)\s*covers:")
TEST_NAME = re.compile(r"""(?:fn|def)\s+(\w+)|(?:test|testWidgets)\(\s*['"](.+?)['"]\s*,""")

SCENARIO_ORDER = ["FAIL", "ERROR", "NOT RUN", "DEFECT", "PENDING", "SKIPPED", "PASS"]
STORY_ORDER = ["FAIL", "ERROR", "MISSING", "NOT RUN", "DEFECT", "PENDING", "SKIPPED", "PASS"]
FAILING = {"FAIL", "ERROR", "MISSING"}
STATUS_CLASS = re.compile(r"^[A-Za-z0-9_-]{1,40}$")
BEHAVIOUR_PATHS = ("backend/", "flutter/lib/", "flutter/test/", "e2e/", ".specify/features/")
MAIN_BRANCHES = {"master", "main", "HEAD", ""}
IMPACT_MAP = FEATURES / "impact-map.json"
EPIC_IN_PATH = re.compile(r"epic[-_]?(\d{2})", re.I)


# ---------------------------------------------------------------- catalogue

@dataclass
class Scenario:
    id: str
    name: str
    tags: list[str]
    file: str
    line: int
    steps: list[str] = field(default_factory=list)
    feature_tags: list[str] = field(default_factory=list)
    pending_note: str = ""

    @property
    def all_tags(self) -> set[str]:
        return set(self.tags) | set(self.feature_tags)

    @property
    def mode(self) -> str:
        return "pending" if "pending" in self.all_tags else "linked" if "linked" in self.all_tags else "gherkin"

    @property
    def layer(self) -> str:
        return next((t.split(":", 1)[1] for t in sorted(self.all_tags) if t.startswith("layer:")), "")


def parents_of(scenario_id: str) -> tuple[str, str]:
    """'SC-10-01-02' -> ('EPIC-10', 'STORY-10-01')."""
    m = SCENARIO_ID.fullmatch(scenario_id)
    if not m:
        raise ValueError(f"not a scenario id: {scenario_id!r}")
    return f"EPIC-{m.group(1)}", f"STORY-{m.group(1)}-{m.group(2)}"


def _pending_note(comments: list[str]) -> str:
    """The `# Pending:` reason (with its continuation lines) from the comment block above a scenario's tags."""
    for index, text in enumerate(comments):
        if text.lower().startswith("pending:"):
            return " ".join(comments[index:])[len("pending:"):].strip()
    return ""


def parse_feature(text: str, file: str) -> tuple[list[str], list[Scenario], list[str]]:
    """Returns (feature tags, scenarios, problems). Reads tags, scenario titles and step lines only."""
    feature_tags: list[str] = []
    scenarios: list[Scenario] = []
    problems: list[str] = []
    pending_tags: list[str] = []
    comments: list[str] = []
    pending_note = ""
    current: Scenario | None = None
    in_docstring = False
    for number, raw in enumerate(text.splitlines(), start=1):
        line = raw.strip()
        if line.startswith(('"""', "```")):
            in_docstring = not in_docstring
            continue
        if in_docstring or line.startswith("|"):
            continue
        if not line:
            comments = []
            continue
        if line.startswith("#"):
            comments.append(line.lstrip("#").strip())
            continue
        if line.startswith("@"):
            if comments:
                pending_note = _pending_note(comments)
                comments = []
            pending_tags += [t[1:] for t in line.split() if t.startswith("@")]
            continue
        if line.startswith("Feature:"):
            feature_tags, pending_tags = pending_tags, []
            continue
        m = SCENARIO_LINE.match(line)
        if m:
            ids = [t for t in pending_tags if SCENARIO_ID.fullmatch(t)]
            if len(ids) != 1:
                problems.append(f"{file}:{number}: scenario '{m.group(2)}' needs exactly one @SC-xx-yy-nn tag")
            current = Scenario(ids[0] if ids else "", m.group(2), pending_tags, file, number,
                               feature_tags=feature_tags, pending_note=pending_note)
            scenarios.append(current)
            pending_tags, pending_note = [], ""
            comments = []
            continue
        if line.startswith(("Background:", "Rule:", "Examples:", "Scenarios:")):
            current, pending_tags = None, []
            continue
        m = STEP_LINE.match(line)
        if m and current is not None:
            current.steps.append(f"{m.group(1)} {m.group(2)}")
    return feature_tags, scenarios, problems


def load_stories(requirements: Path = REQUIREMENTS) -> tuple[dict[str, str], dict[str, str]]:
    """Returns ({epic id: title}, {story id: title}) from the epic documents."""
    epics: dict[str, str] = {}
    stories: dict[str, str] = {}
    for path in sorted(requirements.glob("EPIC-*.md")):
        m = EPIC_FILE.match(path.name)
        if not m:
            continue
        for line in path.read_text(encoding="utf-8").splitlines():
            title = EPIC_TITLE.match(line)
            if title and m.group(1) not in epics:
                epics[m.group(1)] = title.group(1)
            story = STORY_HEADING.match(line)
            if story:
                stories[story.group(1)] = story.group(2)
        epics.setdefault(m.group(1), path.stem)
    return epics, stories


def duplicate_story_headings(requirements: Path = REQUIREMENTS) -> list[str]:
    """Find duplicate story IDs and identify every heading's source line."""
    locations: dict[str, list[str]] = defaultdict(list)
    for path in sorted(requirements.glob("EPIC-*.md")):
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
            story = STORY_HEADING.match(line)
            if story:
                locations[story.group(1)].append(f"{path.name}:{number}")
    return [f"{story}: duplicate story headings at {', '.join(sources)}"
            for story, sources in sorted(locations.items()) if len(sources) > 1]


def cover_declarations(path: Path, text: str) -> list[tuple[int, str]]:
    """Read markers from comments and pytest calls, including multiline markers."""
    if "covers" not in text:
        return []
    if path.suffix != ".py":
        return [(line, match.group()) for line, content in enumerate(text.splitlines(), 1)
                if COVER_COMMENT.match(content) for match in SCENARIO_ID.finditer(content)]
    declarations = []
    try:
        tokens = tokenize.generate_tokens(io.StringIO(text).readline)
        declarations.extend((token.start[0], match.group()) for token in tokens
                            if token.type == tokenize.COMMENT and COVER_COMMENT.match(token.string)
                            for match in SCENARIO_ID.finditer(token.string))
        tree = ast.parse(text) if "pytest.mark.covers" in text else None
    except (IndentationError, SyntaxError, tokenize.TokenError):
        # A malformed registered test fails its own suite. A comment still needs evidence.
        return declarations
    if tree is not None:
        declarations.extend((node.lineno, argument.value) for node in ast.walk(tree)
                            if isinstance(node, ast.Call) and ast.unparse(node.func) == "pytest.mark.covers"
                            for argument in node.args
                            if isinstance(argument, ast.Constant) and isinstance(argument.value, str)
                            and SCENARIO_ID.fullmatch(argument.value))
    return sorted(declarations)


def load_links(root: Path = ROOT) -> dict[str, list[dict]]:
    """{scenario id: [{file, line, test}]} from explicit covers declarations."""
    links: dict[str, list[dict]] = defaultdict(list)
    for directory, pattern in LINK_SOURCES:
        for path in sorted((root / directory).rglob(pattern)):
            file = path.relative_to(root).as_posix()
            if file in LINK_EXCLUDE:
                continue
            content = path.read_text(encoding="utf-8", errors="replace")
            declarations = cover_declarations(path, content)
            if not declarations:
                continue
            lines = content.splitlines()
            for line, scenario in declarations:
                match = next((m for m in map(TEST_NAME.search, lines[line - 1:line + 5]) if m), None)
                name = (match.group(1) or match.group(2)) if match else ""
                links[scenario].append({"file": file, "line": line, "test": name})
    return dict(links)


@dataclass
class Catalogue:
    epics: dict[str, str]
    stories: dict[str, str]
    scenarios: list[Scenario]
    links: dict[str, list[dict]]
    problems: list[str]
    root: Path = ROOT
    # Derived data, cached because the resolver reads every test file once. The catalogue is
    # built and then read: change `scenarios` or `links` before the first resolve, not after.
    _evidence: tuple | None = field(default=None, repr=False, compare=False)
    _resolved_links: dict[str, list[dict]] | None = field(default=None, repr=False, compare=False)

    @property
    def migrated_epics(self) -> list[str]:
        return sorted({parents_of(s.id)[0] for s in self.scenarios if s.id})

    def resolved_links(self) -> dict[str, list[dict]]:
        """Each link with the test name the evidence resolver attaches to it.

        A report must not show a link as unnamed when the resolver the gate uses can name
        it; only a declaration with no test attached stays without a name. The resolver is
        authoritative: the five-line scan's name is used only for a link the resolver did
        not return, because that scan gives a marker inside a helper body the next test's
        name, which is the misattribution this method removes.
        """
        if self._resolved_links is None:
            resolved, _, _ = scenario_evidence(self)
            names = {
                (scenario_id, entry["ref"]["file"], entry["ref"]["line"]):
                    (entry["test"] or {}).get("name", "")
                for scenario_id, entries in resolved.items() for entry in entries
            }
            self._resolved_links = {
                scenario_id: [
                    {**ref, "test": names.get((scenario_id, ref["file"], ref["line"]), ref["test"])}
                    for ref in refs
                ]
                for scenario_id, refs in self.links.items()
            }
        return self._resolved_links

    def by_story(self) -> dict[str, list[Scenario]]:
        grouped: dict[str, list[Scenario]] = defaultdict(list)
        for scenario in self.scenarios:
            if scenario.id:
                grouped[parents_of(scenario.id)[1]].append(scenario)
        return grouped


def load_catalogue(root: Path = ROOT) -> Catalogue:
    features = root / ".specify" / "features"
    epics, stories = load_stories(root / ".specify" / "requirements")
    scenarios: list[Scenario] = []
    problems: list[str] = []
    for path in sorted(features.rglob("*.feature")):
        rel = path.relative_to(features).as_posix()
        feature_tags, found, parse_problems = parse_feature(path.read_text(encoding="utf-8"), rel)
        problems += parse_problems
        scenarios += found
        story_tags = [t for t in feature_tags if t.startswith("STORY-")]
        epic_tags = [t for t in feature_tags if t.startswith("EPIC-")]
        if len(story_tags) != 1 or len(epic_tags) != 1:
            problems.append(f"{rel}: the Feature needs exactly one @EPIC-xx and one @STORY-xx-yy tag")
            continue
        if story_tags[0] not in stories:
            problems.append(f"{rel}: {story_tags[0]} is not a story in .specify/requirements")
        if not rel.startswith(f"{epic_tags[0]}/{story_tags[0]}-"):
            problems.append(f"{rel}: expected path {epic_tags[0]}/{story_tags[0]}-<slug>.feature")
        for scenario in found:
            if scenario.id and parents_of(scenario.id) != (epic_tags[0], story_tags[0]):
                problems.append(f"{rel}:{scenario.line}: {scenario.id} does not belong to {story_tags[0]}")
    problems.extend(duplicate_story_headings(root / ".specify" / "requirements"))
    return Catalogue(epics, stories, scenarios, load_links(root), problems, root)


def scenario_evidence(catalogue: Catalogue) -> tuple[dict, list[str], int]:
    if catalogue._evidence is not None:
        return catalogue._evidence
    # The CLI is also invoked via a symlink and loaded directly by the harness tests.
    scripts = str(Path(__file__).resolve().parent)
    if scripts not in sys.path:
        sys.path.insert(0, scripts)
    from test_strategy_scan import inventory, resolve_links, scenario_verdict, verified_count

    root = catalogue.root.resolve()
    repo = root.parents[2] if root.parent.name == "development-time" else root
    tests = inventory(repo, root)["tests"]
    resolved = resolve_links(root, repo, catalogue.links, tests)
    verdicts = [scenario_verdict(s, resolved.get(s.id, [])) for s in catalogue.scenarios]
    catalogue._evidence = (resolved, verdicts, verified_count(verdicts))
    return catalogue._evidence


GUI_BASELINE = FEATURES / "gui-browser-baseline.json"


def load_gui_baseline(path: Path | None = None) -> list[str]:
    """Scenario ids allowed to carry @layer:gui without a browser-backed Playwright test (ratchet: only shrinks)."""
    path = path or GUI_BASELINE
    if not path.exists():
        return []
    return list(json.loads(path.read_text(encoding="utf-8")).get("scenarios", []))


def browser_backed(scenario: Scenario, links: list[dict], e2e: dict[str, dict]) -> bool:
    """True when the scenario runs in a browser: a pytest-bdd (gherkin) scenario or a linked e2e test that opens Playwright."""
    if scenario.mode == "gherkin":
        return True
    for link in links:
        test, ref_file = link.get("test"), link["ref"]["file"]
        if link["problem"] or not test or not ref_file.startswith("e2e/tests/"):
            continue
        module = ".".join(Path(ref_file).with_suffix("").parts[1:])
        row = e2e.get(f"{module}::{test['name']}") or e2e.get(f"{module}::*")
        # `inferred` is what the test really requests; a declared layer("gui") marker alone is not browser evidence.
        if row and row["layer"] == "gui" and row.get("inferred", "gui") == "gui":
            return True
    return False


def gui_browser_problems(catalogue: Catalogue, resolved: dict, baseline: list[str],
                         e2e: dict[str, dict] | None = None) -> list[str]:
    """Ratchet: every non-pending @layer:gui scenario needs browser evidence unless it is in the shrink-only baseline."""
    if e2e is None:
        scripts = str(Path(__file__).resolve().parent)
        if scripts not in sys.path:
            sys.path.insert(0, scripts)
        from test_layers import classify_e2e_tests
        tests_dir = catalogue.root / "e2e" / "tests"
        e2e = classify_e2e_tests(tests_dir) if tests_dir.exists() else {}
    allowed = set(baseline)
    gui_ids = set()
    problems = []
    for scenario in catalogue.scenarios:
        if scenario.layer != "gui" or scenario.mode == "pending" or not scenario.id:
            continue
        gui_ids.add(scenario.id)
        backed = browser_backed(scenario, resolved.get(scenario.id, []), e2e)
        where = f"{scenario.file}:{scenario.line}: {scenario.id}"
        if not backed and scenario.id not in allowed:
            problems.append(f"{where} is @layer:gui but no Playwright browser test covers it; link a browser test, "
                            "retag it @layer:backend/@layer:flutter/@layer:api, or mark it @pending")
        elif backed and scenario.id in allowed:
            problems.append(f"{where} now has browser evidence; remove it from {GUI_BASELINE.name} (the baseline only shrinks)")
    for sid in sorted(allowed - gui_ids):
        problems.append(f"{GUI_BASELINE.name}: {sid} is no longer a non-pending @layer:gui scenario; remove it from the baseline")
    return problems


def check(catalogue: Catalogue, evidence: tuple[dict, list[str], int] | None = None,
          gui_baseline: list[str] | None = None) -> list[str]:
    resolved, verdicts, _ = evidence if evidence is not None else scenario_evidence(catalogue)
    problems = list(catalogue.problems)
    known = Counter(s.id for s in catalogue.scenarios if s.id)
    problems += [f"{sid}: used by {count} scenarios (ids must be unique)" for sid, count in known.items() if count > 1]
    by_story = catalogue.by_story()
    for story in sorted(catalogue.stories):
        epic = "EPIC-" + story.split("-")[1]
        if epic in catalogue.migrated_epics and story not in by_story:
            problems.append(f"{story}: no scenario under .specify/features/{epic}")
    for scenario, verdict in zip(catalogue.scenarios, verdicts):
        where = f"{scenario.file}:{scenario.line}: {scenario.id or scenario.name}"
        if not scenario.steps:
            problems.append(f"{where} has no steps")
        if scenario.mode != "pending" and not scenario.layer:
            problems.append(f"{where} needs a @layer:<name> tag")
        if scenario.mode == "pending" and not scenario.pending_note:
            problems.append(f"{where} is @pending but has no `# Pending: <reason>` comment above its tags")
        if scenario.mode == "linked":
            if verdict == "NO-LINK":
                problems.append(f"{where} is @linked but no test declares `covers: {scenario.id}`")
            elif verdict == "LINKED-WEAK-ONLY":
                problems.append(f"{where} is @linked but no named CI test has an explicit, meaningful assertion")
    for sid, refs in sorted(catalogue.links.items()):
        if sid not in known:
            problems += [f"{ref['file']}:{ref['line']}: covers unknown scenario {sid}" for ref in refs]
    for sid, links in sorted(resolved.items()):
        for link in links:
            if link["problem"]:
                ref = link["ref"]
                problems.append(f"{ref['file']}:{ref['line']}: covers {sid}: {link['problem']}")
    baseline = load_gui_baseline(catalogue.root / ".specify" / "features" / GUI_BASELINE.name) \
        if gui_baseline is None else gui_baseline
    problems += gui_browser_problems(catalogue, resolved, baseline)
    return problems


ISSUE_REFERENCE = re.compile(r"#(\d+)\b")


def closed_issue_warnings(catalogue: Catalogue, closed: set[int]) -> list[str]:
    """Warnings for @pending scenarios whose `# Pending:` reason cites an issue that is already closed."""
    warnings = []
    for scenario in catalogue.scenarios:
        if scenario.mode != "pending":
            continue
        cited = sorted({int(n) for n in ISSUE_REFERENCE.findall(scenario.pending_note)} & closed)
        if cited:
            refs = ", ".join(f"#{n}" for n in cited)
            warnings.append(f"{scenario.file}:{scenario.line}: {scenario.id} is @pending on closed issue {refs}; "
                            "automate it or name the open blocker")
    return warnings


def fetch_closed_issues() -> set[int] | None:
    """Numbers of closed GitHub issues via `gh`; None when gh is missing, offline or unauthenticated."""
    try:
        result = subprocess.run(["gh", "issue", "list", "--state", "closed", "--limit", "1000",
                                 "--json", "number"], capture_output=True, text=True, timeout=60, check=True)
        return {int(item["number"]) for item in json.loads(result.stdout)}
    except (OSError, subprocess.SubprocessError, ValueError, KeyError):
        return None


# ---------------------------------------------------------------- history store

def _git(args: list[str], cwd: Path, stdin: str | None = None, env: dict | None = None, check_rc: bool = True) -> str:
    proc = subprocess.run(["git", *args], cwd=cwd, input=stdin, capture_output=True, text=True,
                          env={**os.environ, **(env or {})})
    if check_rc and proc.returncode != 0:
        raise RuntimeError(f"git {' '.join(args)} failed: {proc.stderr.strip()}")
    return proc.stdout.strip() if proc.returncode == 0 else ""


class DirStore:
    """Run files in a plain directory."""

    def __init__(self, path: Path):
        self.path = path

    def describe(self) -> str:
        return self.path.relative_to(ROOT).as_posix() if self.path.is_relative_to(ROOT) else str(self.path)

    def write(self, rel: str, text: str, message: str) -> None:
        target = self.path / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text, encoding="utf-8")

    def read_runs(self, limit: int) -> list[str]:
        files = sorted((self.path / "runs").rglob("*.jsonl"), key=lambda p: p.name) if self.path.exists() else []
        return [p.read_text(encoding="utf-8") for p in files[-limit:]]


class GitStore:
    """Run files as commits on a git branch, written with plumbing so no checkout is touched."""

    IDENTITY = {"GIT_AUTHOR_NAME": "sitepulse-test-history", "GIT_AUTHOR_EMAIL": "test-history@sitepulse.invalid",
                "GIT_COMMITTER_NAME": "sitepulse-test-history", "GIT_COMMITTER_EMAIL": "test-history@sitepulse.invalid"}

    def __init__(self, repo: Path, branch: str):
        self.repo, self.branch, self.ref = repo, branch, f"refs/heads/{branch}"

    def describe(self) -> str:
        return f"git branch {self.branch}"

    def _head(self) -> str:
        return _git(["rev-parse", "--verify", "--quiet", self.ref], self.repo, check_rc=False)

    def write(self, rel: str, text: str, message: str) -> None:
        parent = self._head()
        with tempfile.TemporaryDirectory() as tmp:
            env = {"GIT_INDEX_FILE": str(Path(tmp) / "index"), **self.IDENTITY}
            if parent:
                _git(["read-tree", parent], self.repo, env=env)
            blob = _git(["hash-object", "-w", "--stdin"], self.repo, stdin=text)
            _git(["update-index", "--add", "--cacheinfo", f"100644,{blob},{rel}"], self.repo, env=env)
            tree = _git(["write-tree"], self.repo, env=env)
            commit = _git(["commit-tree", tree, *(["-p", parent] if parent else []), "-m", message], self.repo, env=env)
        _git(["update-ref", self.ref, commit, *([parent] if parent else [])], self.repo)

    def read_runs(self, limit: int) -> list[str]:
        if not self._head():
            return []
        names = sorted(_git(["ls-tree", "-r", "--full-tree", "--name-only", self.ref, "runs/"], self.repo).splitlines(),
                       key=lambda n: n.rsplit("/", 1)[-1])
        return [_git(["show", f"{self.ref}:{name}"], self.repo) for name in names[-limit:]]

    def push(self, remote: str) -> None:
        _git(["push", remote, f"{self.ref}:{self.ref}"], self.repo)


def open_store(spec: str, repo: Path = ROOT):
    return GitStore(repo, spec[4:]) if spec.startswith("git:") else DirStore(Path(spec))


def run_metadata(repo: Path = ROOT, trigger: str | None = None, now: datetime | None = None,
                 task: str | None = None) -> dict:
    """Identity of a run. `task` names the piece of work it verifies (default: $SITEPULSE_TASK, else the branch)."""
    now = now or datetime.now(timezone.utc)
    commit = _git(["rev-parse", "HEAD"], repo, check_rc=False)
    branch = _git(["rev-parse", "--abbrev-ref", "HEAD"], repo, check_rc=False)
    return {
        "run_id": f"{now.strftime('%Y%m%dT%H%M%SZ')}-{commit[:7] or 'nogit'}",
        "started_at": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "commit": commit,
        "branch": branch,
        "task": task or os.environ.get("SITEPULSE_TASK") or branch,
        "dirty": bool(_git(["status", "--porcelain", "--untracked-files=no"], repo, check_rc=False)),
        "trigger": trigger or ("ci" if os.environ.get("CI") else "local"),
    }


def record_run(executions: Path, store, meta: dict) -> int:
    """Stamps every execution record with the run metadata and stores the run. Returns the record count."""
    lines = [line for line in executions.read_text(encoding="utf-8").splitlines() if line.strip()] \
        if executions.exists() else []
    if not lines:
        return 0
    records = [{**meta, **json.loads(line)} for line in lines]
    text = "".join(json.dumps(r, ensure_ascii=False) + "\n" for r in records)
    counts = Counter(r["status"] for r in records)
    summary = ", ".join(f"{n} {status}" for status, n in sorted(counts.items()))
    store.write(f"runs/{meta['run_id'][:4]}/{meta['run_id']}.jsonl", text,
                f"Test run {meta['run_id']}: {len(records)} scenarios ({summary})")
    return len(records)


def load_history(store, limit: int = 200) -> list[dict]:
    """All execution records of the newest `limit` runs, oldest first."""
    records: list[dict] = []
    for text in store.read_runs(limit):
        for line in text.splitlines():
            if not line.strip():
                continue
            record = json.loads(line)
            legacy_scenario = record.get("scenario")
            if legacy_scenario in LEGACY_SCENARIO_IDS:
                record["scenario"] = LEGACY_SCENARIO_IDS[legacy_scenario]
                record["story"] = parents_of(record["scenario"])[1]
            records.append(record)
    return sorted(records, key=lambda r: (r.get("started_at", ""), r.get("run_id", "")))


# ---------------------------------------------------------------- report

def worst(statuses: list[str], order: list[str]) -> str:
    return min(statuses, key=order.index) if statuses else "MISSING"


def failing_step(record: dict) -> str:
    step = next((s for s in record.get("steps", []) if s["status"] in ("FAIL", "UNDEFINED")), None)
    return f"{step['keyword']} {step['text']}" if step else ""


def build_report(catalogue: Catalogue, history: list[dict], epic_filter: str | None = None,
                 story_filter: str | None = None) -> dict:
    by_scenario: dict[str, list[dict]] = defaultdict(list)
    for record in history:
        by_scenario[record["scenario"]].append(record)
    by_story = catalogue.by_story()
    resolved_links = catalogue.resolved_links()
    epics = []
    for epic in sorted(catalogue.epics):
        if epic_filter and epic != epic_filter:
            continue
        number = epic.split("-")[1]
        story_ids = sorted(s for s in catalogue.stories if s.startswith(f"STORY-{number}-"))
        if epic not in catalogue.migrated_epics:
            epics.append({"id": epic, "title": catalogue.epics[epic], "status": "NOT MIGRATED",
                          "story_count": len(story_ids), "stories": []})
            continue
        stories = []
        for story in story_ids:
            if story_filter and story != story_filter:
                continue
            rows = []
            for scenario in sorted(by_story.get(story, []), key=lambda s: s.id):
                runs = by_scenario.get(scenario.id, [])
                last = runs[-1] if runs else None
                status = "PENDING" if scenario.mode == "pending" else last["status"] if last else "NOT RUN"
                rows.append({
                    "id": scenario.id, "name": scenario.name, "mode": scenario.mode, "layer": scenario.layer,
                    "feature_file": scenario.file, "status": status,
                    "runs": len(runs), "passed_runs": sum(r["status"] == "PASS" for r in runs),
                    "last_run": {k: last.get(k) for k in ("run_id", "started_at", "commit", "branch", "dirty",
                                                           "duration_s", "test", "steps", "error")} if last else None,
                    "failing_step": failing_step(last) if last else "",
                    "recent": [{"status": r["status"], "started_at": r["started_at"], "commit": r["commit"][:7],
                                "failing_step": failing_step(r)} for r in runs[-RECENT_RUNS:]],
                    "linked_tests": resolved_links.get(scenario.id, []),
                })
            stories.append({"id": story, "title": catalogue.stories[story],
                            "status": worst([r["status"] for r in rows], STORY_ORDER), "scenarios": rows})
        epics.append({"id": epic, "title": catalogue.epics[epic],
                      "status": worst([s["status"] for s in stories], STORY_ORDER),
                      "story_count": len(story_ids), "stories": stories})
    statuses = Counter(s["status"] for e in epics for s in e["stories"])
    return {"epics": epics, "story_status_counts": dict(statuses)}


def print_report(report: dict, show_steps: bool) -> None:
    for epic in report["epics"]:
        if epic["status"] == "NOT MIGRATED":
            print(f"{epic['id']}  NOT MIGRATED  {epic['story_count']} stories, no feature files  {epic['title']}")
            continue
        print(f"{epic['id']}  {epic['status']}  {epic['title']}")
        for story in epic["stories"]:
            print(f"  {story['id']}  {story['status']:<8} {story['title']}")
            for row in story["scenarios"]:
                last = row["last_run"]
                when = f"{last['started_at'][:16]} {last['commit'][:7]} {last['duration_s']:.1f}s" if last else "-"
                rate = f"{row['passed_runs']}/{row['runs']} runs passed" if row["runs"] else "no runs"
                extra = f"  +{len(row['linked_tests'])} linked" if row["linked_tests"] else ""
                print(f"    {row['id']}  {row['status']:<8} {row['layer'] or '-':<4} {when}  ({rate}){extra}  {row['name']}")
                if row["failing_step"]:
                    print(f"        failed at: {row['failing_step']}")
                if show_steps and last:
                    for step in last["steps"]:
                        print(f"        {step['status']:<9} {step['duration_s']:>6.2f}s  {step['keyword']} {step['text']}")
                if show_steps:
                    for link in row["linked_tests"]:
                        print(f"        linked: {link['file']}:{link['line']} {link['test']}")
    counts = report["story_status_counts"]
    print("stories: " + (", ".join(f"{counts[s]} {s}" for s in STORY_ORDER if s in counts) or "none"))


def build_history(history: list[dict], target: str, limit: int) -> dict:
    """Timeline for a scenario, or per-run status counts for a story or an epic."""
    key = "scenario" if target.startswith("SC-") else "story" if target.startswith("STORY-") else "epic"
    matching = [r for r in history if r.get(key) == target]
    if key == "scenario":
        entries = [{"run_id": r["run_id"], "started_at": r["started_at"], "commit": r["commit"], "branch": r["branch"],
                    "dirty": r.get("dirty", False), "status": r["status"], "duration_s": r["duration_s"],
                    "failing_step": failing_step(r)} for r in matching]
    else:
        runs: dict[str, list[dict]] = defaultdict(list)
        for record in matching:
            runs[record["run_id"]].append(record)
        entries = [{"run_id": run_id, "started_at": rs[0]["started_at"], "commit": rs[0]["commit"],
                    "branch": rs[0]["branch"], "dirty": rs[0].get("dirty", False),
                    "status": worst([r["status"] for r in rs], SCENARIO_ORDER),
                    "counts": dict(Counter(r["status"] for r in rs)),
                    "duration_s": round(sum(r["duration_s"] for r in rs), 3)} for run_id, rs in runs.items()]
    entries = entries[::-1][:limit]  # newest first
    passed = sum(e["status"] == "PASS" for e in entries)
    return {"id": target, "level": key, "runs": len(entries), "passed": passed, "entries": entries}


def print_history(result: dict) -> None:
    print(f"{result['id']}: {result['passed']}/{result['runs']} runs passed (newest first)")
    for entry in result["entries"]:
        detail = entry.get("failing_step") or ", ".join(f"{n} {s}" for s, n in sorted(entry.get("counts", {}).items()))
        dirty = "*" if entry["dirty"] else " "
        print(f"  {entry['started_at'][:16]}  {entry['commit'][:7]}{dirty} {entry['branch'][:28]:<28} "
              f"{entry['status']:<8} {entry['duration_s']:>7.1f}s  {detail}")


def record_key(record: dict) -> str:
    """Identity of an executed test across runs: its scenario id, or the pytest node id when it has none."""
    return record.get("scenario") or record.get("test", "")


def build_runs(history: list[dict], catalogue: Catalogue, limit: int = 30) -> list[dict]:
    """One entry per recorded run, newest first: what executed, and what changed since each scenario's previous run."""
    names = {s.id: s.name for s in catalogue.scenarios}
    automated = sorted(s.id for s in catalogue.scenarios if s.id and s.mode != "pending")
    grouped: dict[str, list[dict]] = {}
    for record in history:  # oldest first
        grouped.setdefault(record["run_id"], []).append(record)
    previous: dict[str, str] = {}
    previous_scenarios: set[str] = set()
    previous_tests: set[str] = set()
    runs = []
    for run_id, records in grouped.items():
        rows = []
        for record in sorted(records, key=record_key):
            before, status = previous.get(record_key(record)), record["status"]
            change = ("new" if before is None else "regressed" if before == "PASS" and status != "PASS"
                      else "fixed" if before != "PASS" and status == "PASS" else "")
            rows.append({"id": record["scenario"] or ", ".join(record.get("gui_ids", [])) or "-",
                         "key": record_key(record), "scenario": record["scenario"], "epic": record.get("epic", ""),
                         "story": record["story"], "gui_ids": record.get("gui_ids", []),
                         "status": status, "change": change,
                         "name": names.get(record["scenario"], record.get("name", "")),
                         "duration_s": record["duration_s"], "failing_step": failing_step(record)})
        previous.update({row["key"]: row["status"] for row in rows})
        first, executed = records[0], {row["scenario"] for row in rows if row["scenario"]}
        test_ids = {record.get("test", "") for record in records if record.get("test")}
        inventory_changes = {
            "scenarios_added": len(executed - previous_scenarios),
            "scenarios_removed": len(previous_scenarios - executed),
            "tests_added": len(test_ids - previous_tests),
            "tests_removed": len(previous_tests - test_ids),
        }
        runs.append({
            "run_id": run_id, "started_at": first["started_at"], "commit": first["commit"], "branch": first["branch"],
            "dirty": first.get("dirty", False), "trigger": first.get("trigger", ""),
            "task": first.get("task") or first["branch"],
            # A skipped test does not make a run worse than the tests that did run.
            "status": worst([row["status"] for row in rows if row["status"] != "SKIPPED"] or ["SKIPPED"], SCENARIO_ORDER),
            "counts": dict(Counter(row["status"] for row in rows)),
            "changes": dict(Counter(row["change"] for row in rows if row["change"])),
            "inventory_changes": inventory_changes,
            "executed": len(executed), "automated": len(automated), "tests": len(rows),
            "not_executed": [sid for sid in automated if sid not in executed],
            "duration_s": round(sum(row["duration_s"] for row in rows), 1), "scenarios": rows})
        previous_scenarios, previous_tests = executed, test_ids
    return runs[::-1][:limit]


def run_markdown(run: dict) -> str:
    """One run as a markdown report: stored next to the run and pasted into the task's PR."""
    counts = ", ".join(f"{run['counts'][s]} {s}" for s in SCENARIO_ORDER if s in run["counts"])
    lines = [f"# Test run {run['run_id']}", "",
             f"- **Task:** {run['task']}",
             f"- **Result:** {run['status']} ({counts})",
             f"- **Executed:** {run['tests']} tests in {run['duration_s']:.0f}s, covering {run['executed']} of "
             f"{run['automated']} automated scenarios",
             f"- **Commit:** `{run['commit'][:10]}`{' plus uncommitted changes' if run['dirty'] else ''} on `{run['branch']}`",
             f"- **Started:** {run['started_at']} ({run['trigger'] or 'local'})"]
    changed = [row for row in run["scenarios"] if row["change"] in ("regressed", "fixed")]
    if changed:
        lines += ["", "## Changed since the previous execution", ""]
        lines += [f"- **{row['change']}**: `{row['id']}` {row['name']}" for row in changed]
    lines += ["", "## Executed tests", "", "| Scenario / GUI id | Status | Change | Time | Name |", "|---|---|---|---|---|"]
    for row in run["scenarios"]:
        at = f" (failed at: {row['failing_step']})" if row["failing_step"] else ""
        lines.append(f"| `{row['id']}` | {row['status']} | {row['change']} | {row['duration_s']:.1f}s | "
                     f"{(row['name'] + at).replace('|', '/')} |")
    lines += ["", "## Automated scenarios not executed in this run", "",
              ", ".join(f"`{sid}`" for sid in run["not_executed"]) or "None: every automated scenario was executed."]
    return "\n".join(lines) + "\n"


def runs_of_task(runs: list[dict], task: str | None, branch: str) -> list[dict]:
    """Runs (newest first) labelled with `task`, or made on `branch` when no task is given."""
    return [r for r in runs if (r["task"] == task if task else r["branch"] == branch)]


def changed_behaviour_paths(repo: Path = ROOT) -> list[str] | None:
    """SitePulse behaviour files this branch changes against the main branch (committed or not); None if unknown."""
    base = next((ref for ref in ("origin/master", "origin/main", "master", "main")
                 if _git(["rev-parse", "--verify", "--quiet", ref], repo, check_rc=False)), None)
    merge_base = _git(["merge-base", base, "HEAD"], repo, check_rc=False) if base else ""
    if not merge_base:
        return None
    names = _git(["diff", "--name-only", "--relative", merge_base], repo, check_rc=False).splitlines()
    names += _git(["ls-files", "--others", "--exclude-standard"], repo, check_rc=False).splitlines()
    return sorted({name for name in names if name.startswith(BEHAVIOUR_PATHS)
                   and (not name.startswith(".specify/features/") or name.endswith((".feature", "impact-map.json")))})


def affected(catalogue: Catalogue, repo: Path = ROOT, impact_map: Path = IMPACT_MAP) -> dict:
    """Which tests the changes on this branch call for.

    mode "none": no behaviour file changed. "targeted": run the smoke set plus the listed epics.
    "full": run everything (shared code changed, or a changed file maps to no epic).
    """
    # gui_e2e.py is the sole writer of execution records. Include scenario-driven GUI
    # cases and scenarios linked to an E2E test; backend, Flutter and harness-linked
    # scenarios are verified by their own test gates and cannot be recorded by this runner.
    wrapper = catalogue.root / SUITE_WRAPPER
    suite_ids = set()
    if wrapper.is_file():
        suite_ids = set(re.findall(r'@pytest\.mark\.suite_covers\("(SC-\d{2}-\d{2}-\d{2})"\)', wrapper.read_text()))
    automated = [s for s in catalogue.scenarios if s.id and s.mode != "pending" and (
        s.mode == "gherkin" or s.id in suite_ids or any(link["file"].startswith("e2e/")
                                                      for link in catalogue.links.get(s.id, [])))]
    changed = changed_behaviour_paths(repo)
    if changed is None:
        return {"mode": "full", "epics": [], "marker": "", "files": [], "scenarios": sorted(s.id for s in automated),
                "reasons": ["no main branch to compare with: cannot tell what changed"]}
    if not changed:
        return {"mode": "none", "epics": [], "marker": "", "files": [], "scenarios": [],
                "reasons": ["no backend, flutter, e2e or feature file changed"]}
    rules = json.loads(impact_map.read_text(encoding="utf-8"))
    epics: set[str] = set()
    reasons: list[str] = []
    full = False
    for name in changed:
        low = name.lower()
        # An epic named in the path (EPIC-10/…, test_epic10_…) is authoritative; keywords are the fallback.
        hits = {f"EPIC-{m.group(1)}" for m in EPIC_IN_PATH.finditer(name)} or \
               {epic for epic, spec in rules["epics"].items() if any(k in low for k in spec["keywords"])}
        if any(re.search(p, name) for p in rules["full_suite_patterns"]):
            full = True
            reasons.append(f"{name}: shared code, full suite")
        elif hits:
            epics |= hits
            reasons.append(f"{name}: {', '.join(sorted(hits))}")
        elif any(re.search(p, name) for p in rules["smoke_only_patterns"]):
            reasons.append(f"{name}: cross-cutting, smoke set only")
        else:
            full = True
            reasons.append(f"{name}: maps to no epic in impact-map.json, full suite")
    if full:
        return {"mode": "full", "epics": [], "marker": "", "files": changed, "reasons": reasons,
                "scenarios": sorted(s.id for s in automated)}
    return {"mode": "targeted", "epics": sorted(epics), "files": changed, "reasons": reasons,
            "marker": " or ".join(["smoke", *(f"epic_{e[5:]}" for e in sorted(epics))]),
            "scenarios": sorted(s.id for s in automated if parents_of(s.id)[0] in epics)}


def latest_execution_rows(runs: list[dict]) -> dict[str, dict]:
    """Resolve latest statuses by scenario and stable GUI identity across link changes."""
    latest: dict[str, dict] = {}
    for run in reversed(runs):  # oldest first, so the newest execution of each test wins
        for row in run["scenarios"]:
            if row.get("scenario"):
                latest[row["scenario"]] = row
            gui_ids = row.get("gui_ids", [])
            if gui_ids:
                latest.update({f"gui:{gui_id}": row for gui_id in gui_ids})
            else:
                latest[row["key"]] = row
    return latest


def recorded_run_required(settings: Path = SETTINGS) -> bool:
    """The switch for gate `test-run-recorded`: $SITEPULSE_REQUIRE_RECORDED_RUN, else settings.json, else on."""
    value = os.environ.get(REQUIRE_RUN_ENV, "").strip().lower()
    if value in {"1", "true", "yes", "on"}:
        return True
    if value in {"0", "false", "no", "off"}:
        return False
    try:
        return bool(json.loads(settings.read_text(encoding="utf-8")).get("require_recorded_run", True))
    except (OSError, ValueError, AttributeError):
        return True


def require_run(catalogue: Catalogue, store, repo: Path = ROOT, impact_map: Path = IMPACT_MAP,
                required: bool | None = None) -> tuple[list[str], str]:
    """The rule every task must meet (AGENTS.md rule 13). Returns (problems, note on why it passed).

    Runs may be targeted: what counts is the latest execution of each test across all runs
    recorded on the branch, and that every scenario the changes affect was executed.
    `required` defaults to recorded_run_required(); when off, the gate passes and CI's report counts.
    """
    if not (recorded_run_required() if required is None else required):
        return [], (f"not required: recorded runs are switched off ({REQUIRE_RUN_ENV} or "
                    f".specify/executions/settings.json); CI runs the suite and uploads the report as "
                    f"artifact `e2e-test-report`")
    branch = run_metadata(repo)["branch"]
    if branch in MAIN_BRANCHES:
        return [], "not required on the main branch (runs arrive with the merged tasks)"
    if changed_behaviour_paths(repo) is None:
        return [], "not required: no main branch to compare this checkout with"
    selection = affected(catalogue, repo, impact_map)
    if selection["mode"] == "none":
        return [], "not required: this branch changes no backend, flutter, e2e or feature file"
    how = "--record" if selection["mode"] == "full" else "--affected --record"
    mine = runs_of_task(build_runs(load_history(store, 10_000), catalogue, limit=10_000), None, branch)
    if not mine:
        return [f"no test run is recorded for branch {branch}, which changes {len(selection['files'])} behaviour "
                f"file(s) (e.g. {selection['files'][0]}): run `python3 scripts/gui_e2e.py run {how} "
                f"--task \"<task>\"` and commit .specify/executions"], ""
    latest = latest_execution_rows(mine)
    problems = []
    failing = sorted(row["id"] for row in latest.values() if row["status"] in FAILING)
    if failing:
        problems.append(f"the latest recorded execution on branch {branch} fails for: {', '.join(failing)}. "
                        f"Fix them, run again with --record and commit the new run")
    missing = [sid for sid in selection["scenarios"] if sid not in latest]
    if missing:
        scope = "the full suite" if selection["mode"] == "full" else ", ".join(selection["epics"])
        problems.append(f"the changes on branch {branch} affect {scope}, but these scenarios were never executed "
                        f"on it: {', '.join(missing)}. Run `python3 scripts/gui_e2e.py run {how} --task \"<task>\"`")
    if problems:
        return problems, ""
    scope = "full suite" if selection["mode"] == "full" else f"smoke + {', '.join(selection['epics']) or 'no epic'}"
    return [], (f"{len(mine)} run(s) recorded on this branch, latest {mine[0]['run_id']} for task '{mine[0]['task']}'; "
                f"required scope: {scope}; {len(latest)} tests executed, none failing, "
                f"{len(selection['scenarios'])} affected scenarios covered")


def print_runs(runs: list[dict], detail: bool) -> None:
    for run in runs:
        counts = ", ".join(f"{run['counts'][s]} {s}" for s in SCENARIO_ORDER if s in run["counts"])
        changes = ", ".join(f"{n} {kind}" for kind, n in sorted(run["changes"].items()) if kind != "new")
        print(f"{run['started_at'][:16]}  {run['commit'][:7]}{'*' if run['dirty'] else ' '} {run['status']:<8} "
              f"{run['tests']} tests, {run['executed']}/{run['automated']} scenarios  {counts}{'  (' + changes + ')' if changes else ''}  "
              f"{run['duration_s']:.0f}s  {run['task']}")
        if detail:
            for row in run["scenarios"]:
                note = f"  {row['change']}" if row["change"] in ("regressed", "fixed") else ""
                at = f"  at: {row['failing_step']}" if row["failing_step"] else ""
                print(f"    {row['id']}  {row['status']:<8}{note}  {row['name']}{at}")
            if run["not_executed"]:
                print(f"    not executed: {', '.join(run['not_executed'])}")
    if not runs:
        print("no runs recorded")


# ---------------------------------------------------------------- html

HTML_STYLE = """
:root{--bg:#f6f7f9;--card:#fff;--text:#1c2330;--muted:#667085;--line:#e3e6eb;
--pass:#1a7f4b;--pass-bg:#e3f4ea;--fail:#b42318;--fail-bg:#fde7e4;--warn:#9a6700;--warn-bg:#fbf0d0;
--idle:#5b6472;--idle-bg:#e9ecf0;--defect:#6941c6;--defect-bg:#ece6fb}
@media (prefers-color-scheme:dark){:root{--bg:#12161c;--card:#1a2029;--text:#e6e9ee;--muted:#98a2b3;--line:#2a323e;
--pass:#5fd38d;--pass-bg:#16382a;--fail:#ff8a7a;--fail-bg:#4a1c17;--warn:#f0c04a;--warn-bg:#40330d;
--idle:#aab3c0;--idle-bg:#2a323e;--defect:#b9a3f5;--defect-bg:#2f2550}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);
font:15px/1.45 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif}
main{max-width:1080px;margin:0 auto;padding:24px 16px 64px}
h1{font-size:22px;margin:0 0 4px}.meta{color:var(--muted);font-size:13px;margin-bottom:20px}
.tiles{display:flex;flex-wrap:wrap;gap:10px;margin-bottom:24px}
.tile{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:10px 16px;min-width:104px}
.tile b{display:block;font-size:24px;font-variant-numeric:tabular-nums}.tile span{font-size:12px;color:var(--muted)}
details{background:var(--card);border:1px solid var(--line);border-radius:10px;margin:10px 0}
details details{border-radius:8px;margin:8px 12px;background:transparent}
summary{cursor:pointer;padding:10px 14px;display:flex;flex-wrap:wrap;align-items:center;gap:8px;list-style:none}
summary::-webkit-details-marker{display:none}
summary::before{content:"\\25B8";color:var(--muted);width:10px}details[open]>summary::before{content:"\\25BE"}
.id{font:600 13px ui-monospace,SFMono-Regular,Menlo,monospace;white-space:nowrap}
.title{flex:1 1 240px;min-width:0}.epic>summary .title{font-weight:600;font-size:16px}
.small{color:var(--muted);font-size:12px;white-space:nowrap}
.badge{font-size:11px;font-weight:700;letter-spacing:.02em;padding:2px 8px;border-radius:999px;white-space:nowrap}
.PASS{color:var(--pass);background:var(--pass-bg)}.FAIL,.ERROR,.MISSING,.UNDEFINED{color:var(--fail);background:var(--fail-bg)}
.NOT-RUN{color:var(--warn);background:var(--warn-bg)}.DEFECT{color:var(--defect);background:var(--defect-bg)}
.PENDING,.SKIPPED,.NOT-MIGRATED{color:var(--idle);background:var(--idle-bg)}
.strip{display:inline-flex;gap:2px}.strip i{width:8px;height:16px;border-radius:2px;display:inline-block}
.strip i.PASS{background:var(--pass)}.strip i.FAIL,.strip i.ERROR{background:var(--fail)}
.strip i.DEFECT{background:var(--defect)}.strip i.SKIPPED{background:var(--idle)}
.body{padding:0 14px 12px 32px;overflow-x:auto}
table{border-collapse:collapse;width:100%;font-size:13px}td{padding:4px 8px 4px 0;vertical-align:top;border-top:1px solid var(--line)}
td.num{text-align:right;white-space:nowrap;color:var(--muted);font-variant-numeric:tabular-nums}
.kw{color:var(--muted);font-weight:600}.note{color:var(--muted);font-size:13px;margin:8px 0 0}
pre{background:var(--fail-bg);color:var(--fail);padding:10px;border-radius:8px;font-size:12px;white-space:pre-wrap;overflow-wrap:anywhere}
h2{font-size:16px;margin:28px 0 6px}.hint{color:var(--muted);font-size:13px;margin:0 0 8px}
.chg{font-size:11px;font-weight:700;padding:1px 6px;border-radius:4px;white-space:nowrap}
.chg.regressed{color:var(--fail);border:1px solid var(--fail)}.chg.fixed{color:var(--pass);border:1px solid var(--pass)}
.chg.new{color:var(--muted);border:1px solid var(--line)}
.chg.added{color:var(--pass);border:1px solid var(--pass);background:var(--pass-bg)}
.chg.removed{color:var(--fail);border:1px solid var(--fail);background:var(--fail-bg)}
.matrix{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:12px;overflow-x:auto}
.matrix table{width:auto}.matrix td,.matrix th{border:0;padding:2px}
.matrix th.run{font:11px ui-monospace,Menlo,monospace;color:var(--muted);writing-mode:vertical-rl;transform:rotate(180deg);
text-align:left;padding-bottom:6px;white-space:nowrap;font-weight:400}
.matrix td.name{padding-right:14px;white-space:nowrap;max-width:420px;overflow:hidden;text-overflow:ellipsis}
.cell{width:18px;height:18px;border-radius:4px;display:block;background:var(--idle-bg);opacity:.45}
.cell.PASS{background:var(--pass);opacity:1}.cell.FAIL,.cell.ERROR{background:var(--fail);opacity:1}
.cell.DEFECT{background:var(--defect);opacity:1}.cell.SKIPPED{background:var(--idle);opacity:1}
.legend{display:flex;flex-wrap:wrap;gap:12px;font-size:12px;color:var(--muted);margin-top:10px;align-items:center}
.legend span{display:inline-flex;gap:5px;align-items:center}
code{font:12px ui-monospace,SFMono-Regular,Menlo,monospace}
.plain{padding:10px 14px;background:var(--card);border:1px solid var(--line);border-radius:10px;margin:10px 0;
display:flex;flex-wrap:wrap;gap:8px;align-items:center}
"""


def _badge(status: str) -> str:
    return f'<span class="badge {_status_css_class(status)}">{html.escape(status)}</span>'


def _status_css_class(status: object) -> str:
    """Return a single safe CSS token for a status originating in execution data."""
    value = status.replace(" ", "-") if isinstance(status, str) else ""
    return value if STATUS_CLASS.fullmatch(value) else "unknown"


def _scenario_html(row: dict, public_safe: bool = False) -> str:
    esc = html.escape
    last = row["last_run"]
    strip = "".join(f'<i class="{_status_css_class(r["status"])}" title="{esc(r["started_at"][:16])} {esc(r["commit"][:7])} '
                    f'{esc(r["status"])}{(" at: " + esc(r["failing_step"])) if (r["failing_step"] and not public_safe) else ""}"></i>'
                    for r in row["recent"])
    when = (f'{esc(last["started_at"][:16].replace("T", " "))} · <code>{esc(last["commit"][:7])}</code>'
            f'{"*" if last.get("dirty") else ""} · {last["duration_s"]:.1f}s') if last else "never run"
    rate = f'{row["passed_runs"]}/{row["runs"]} passed' if row["runs"] else ""
    parts = []
    if last and last["steps"]:
        if public_safe:
            rows = "".join(f'<tr><td>{_badge(s["status"])}</td><td><span class="kw">{esc(s["keyword"])}</span></td>'
                           f'<td class="num">{s["duration_s"]:.2f}s</td></tr>' for s in last["steps"])
        else:
            rows = "".join(f'<tr><td>{_badge(s["status"])}</td><td><span class="kw">{esc(s["keyword"])}</span> {esc(s["text"])}'
                           f'{"<pre>" + esc(s["error"]) + "</pre>" if s.get("error") else ""}</td>'
                           f'<td class="num">{s["duration_s"]:.2f}s</td></tr>' for s in last["steps"])
        parts.append(f"<table>{rows}</table>")
    elif last and public_safe:
        parts.append('<p class="note">Verified by a linked test; step details are withheld in this public report.</p>')
    elif last:
        parts.append(f'<p class="note">Verified by a linked test, so there is no step detail: <code>{esc(last["test"])}</code></p>')
    else:
        parts.append(f'<p class="note">{"Specified, not automated yet." if row["status"] == "PENDING" else "No execution recorded."}'
                     f' Source: <code>{esc(row["feature_file"])}</code></p>')
    if not public_safe and last and last.get("error") and not any(s.get("error") for s in last["steps"]):
        parts.append(f'<pre>{esc(last["error"])}</pre>')
    if row.get("examples") and len(row["examples"]) > 1:
        ex_rows = "".join(f'<tr><td><code>{esc(ex.get("parameter_id") or ex.get("id") or "-")}</code></td>'
                          f'<td>{_badge(ex["status"])}</td>'
                          f'<td class="num">{ex.get("duration_s", 0):.2f}s</td></tr>' for ex in row["examples"])
        parts.append(f'<div class="outline-examples"><span class="small"><b>Outline examples:</b></span>'
                     f'<table><thead><tr><th>Example</th><th>Status</th><th class="num">Duration</th></tr></thead>'
                     f'<tbody>{ex_rows}</tbody></table></div>')
    if row["linked_tests"]:
        links = "".join(f'<tr><td>linked test</td><td><code>{esc(l["file"])}:{l["line"]}</code> {esc(l["test"])}</td></tr>'
                        for l in row["linked_tests"])
        parts.append(f"<table>{links}</table>")
    return (f'<details class="scenario"{" open" if row["status"] in ("FAIL", "ERROR") else ""}><summary>'
            f'<span class="id">{esc(row["id"])}</span>{_badge(row["status"])}<span class="title">{esc(row["name"])}</span>'
            f'<span class="strip">{strip}</span><span class="small">{rate}</span><span class="small">{when}</span>'
            f'</summary><div class="body">{"".join(parts)}</div></details>')


def _run_html(run: dict, is_open: bool, public_safe: bool = False) -> str:
    esc = html.escape
    badges = "".join(f'<span class="badge {s.replace(" ", "-")}">{run["counts"][s]} {s}</span>'
                     for s in SCENARIO_ORDER if s in run["counts"])
    changes = "".join(f'<span class="chg {kind}">{n} {kind}</span>' for kind, n in sorted(run["changes"].items())
                      if kind != "new")
    inventory = run.get("inventory_changes", {})
    inventory_badges = ""
    for kind in ("scenarios", "tests"):
        for direction, css_class, sign in (("added", "added", "+"), ("removed", "removed", "-")):
            amount = inventory.get(f"{kind}_{direction}", 0)
            if amount:
                inventory_badges += f'<span class="chg {css_class}">{sign}{amount} {kind}</span>'
    rows = "".join(
        f'<tr><td><span class="id">{esc(row["id"])}</span></td><td>{_badge(row["status"])}</td>'
        f'<td>{esc(row["name"])}{(" <span class=small>failed at: " + esc(row["failing_step"]) + "</span>") if (row["failing_step"] and not public_safe) else ""}</td>'
        f'<td>{"<span class=\"chg " + row["change"] + "\">" + row["change"] + "</span>" if row["change"] else ""}</td>'
        f'<td class="num">{row["duration_s"]:.1f}s</td></tr>' for row in run["scenarios"])
    missing = (f'<p class="note">Not executed in this run ({len(run["not_executed"])}): '
               f'{", ".join("<code>" + esc(s) + "</code>" for s in run["not_executed"])}</p>') if run["not_executed"] else \
        '<p class="note">Every automated scenario was executed in this run.</p>'
    return (f'<details class="run"{" open" if is_open else ""}><summary>'
            f'<span class="id">{esc(run["started_at"][:16].replace("T", " "))}</span>{_badge(run["status"])}'
            f'<span class="title">{esc(run["task"])}</span>{badges}{changes}{inventory_badges}'
            f'<span class="small">{run["tests"]} tests · {run["executed"]}/{run["automated"]} scenarios</span>'
            f'<span class="small"><code>{esc(run["commit"][:7])}</code>{"*" if run["dirty"] else ""} · {run["duration_s"]:.0f}s</span>'
            f'</summary><div class="body"><table>{rows}</table>{missing}</div></details>')


def _matrix_html(report: dict, runs: list[dict], columns: int = 20) -> str:
    """Scenarios (rows) against the newest runs (columns, oldest to newest)."""
    esc = html.escape
    shown = runs[:columns][::-1]
    by_run = [{row["id"]: row for row in run["scenarios"]} for run in shown]
    head = "".join(f'<th class="run" title="{esc(run["task"])} {esc(run["commit"][:7])}">'
                   f'{esc(run["started_at"][5:16].replace("T", " "))}</th>' for run in shown)
    body = []
    for epic in report["epics"]:
        for story in epic["stories"]:
            body.append(f'<tr><td class="name small" colspan="{len(shown) + 2}">{esc(story["id"])} {esc(story["title"])}</td></tr>')
            for scenario in story["scenarios"]:
                cells = "".join(
                    f'<td><i class="cell {_status_css_class((cell or {}).get("status", ""))}" title="{esc(run["started_at"][:16])} '
                    f'{esc((cell or {}).get("status", "not executed"))}"></i></td>'
                    for run, cell in ((run, lookup.get(scenario["id"])) for run, lookup in zip(shown, by_run)))
                body.append(f'<tr><td class="id">{esc(scenario["id"])}</td><td class="name">{esc(scenario["name"])}</td>{cells}</tr>')
    legend = "".join(f'<span><i class="cell {s}"></i>{label}</span>' for s, label in
                     (("PASS", "passed"), ("FAIL", "failed"), ("DEFECT", "known defect"), ("", "not executed")))
    return (f'<div class="matrix"><table><tr><th></th><th></th>{head}</tr>{"".join(body)}</table>'
            f'<div class="legend">{legend}</div></div>')


def render_html(report: dict, generated_at: str, store: str, runs: list[dict] | None = None,
                public_safe: bool = False, inventory: dict | None = None) -> str:
    """The dashboard as one self-contained page: no scripts, no external resources."""
    runs = runs or []
    esc = html.escape
    scenarios = [row for epic in report["epics"] for story in epic["stories"] for row in story["scenarios"]]
    counts = Counter(row["status"] for row in scenarios)
    tiles = f'<div class="tile"><b>{len(scenarios)}</b><span>scenarios specified</span></div>' + "".join(
        f'<div class="tile"><b>{counts[s]}</b>{_badge(s)}</div>' for s in SCENARIO_ORDER if counts.get(s))
    dashboard = ""
    if runs:
        latest = runs[0]
        tiles = (f'<div class="tile"><b>{latest["tests"]}</b><span>tests in the latest run</span></div>'
                 f'<div class="tile"><b>{latest["executed"]}/{latest["automated"]}</b><span>executed in the latest run</span></div>'
                 + "".join(f'<div class="tile"><b>{latest["counts"][s]}</b>{_badge(s)}</div>'
                           for s in SCENARIO_ORDER if s in latest["counts"])
                 + "".join(f'<div class="tile"><b>{latest["changes"].get(kind, 0)}</b><span class="chg {kind}">{kind}</span></div>'
                           for kind in ("regressed", "fixed"))
                 + f'<div class="tile"><b>{counts.get("PENDING", 0)}</b>{_badge("PENDING")}</div>'
                 + f'<div class="tile"><b>{len(runs)}</b><span>runs recorded</span></div>')
        recent_runs = runs[:5]
        dashboard = (
            '<h2>Recent runs</h2><p class="hint">Showing the latest five runs. Green +N badges mark scenarios or tests '
            'added since the previous run; red -N badges mark removals. "Regressed" and "fixed" compare scenario status.</p>'
            + "".join(_run_html(run, index == 0, public_safe=public_safe) for index, run in enumerate(recent_runs))
            + '<h2>Scenarios by recent run</h2><p class="hint">Each column is one of the latest runs, oldest to newest; hover a cell for details.</p>'
            + _matrix_html(report, recent_runs) + '<h2>By feature</h2>'
            '<p class="hint">Latest status of every story and scenario, with the steps of its last execution.</p>')
    inventory_html = ""
    if inventory:
        suites = inventory.get("suites", [])
        gates = inventory.get("gates", [])
        unmapped = inventory.get("unmapped_cases", [])
        inv_parts = []
        if suites:
            suite_rows = "".join(
                f'<tr><td><b>{esc(s["suite"])}</b></td><td>{esc(s.get("runner", "-"))}</td>'
                f'<td>{esc(s.get("producer", "-"))}</td><td>{_badge(s.get("status", "collected"))}</td>'
                f'<td class="num">{s.get("case_count", 0)}</td>'
                f'<td>{esc(", ".join(s.get("missing_shards", [])) or "—")}</td></tr>' for s in suites)
            inv_parts.append(
                f'<h3>Suites</h3><table><thead><tr><th>Suite</th><th>Runner</th><th>Producer</th><th>Status</th>'
                f'<th class="num">Cases</th><th>Missing shards</th></tr></thead><tbody>{suite_rows}</tbody></table>'
            )
        if gates:
            gate_rows = "".join(
                f'<tr><td><code>{esc(g["gate"])}</code></td><td>{_badge(g.get("status", "passed"))}</td>'
                f'<td class="num">{round(float(g["duration_s"]), 1)}s</td>' if g.get("duration_s") is not None else
                f'<tr><td><code>{esc(g["gate"])}</code></td><td>{_badge(g.get("status", "passed"))}</td><td class="num">—</td>'
                + f'<td>{esc(", ".join(str(x) for x in g.get("exit_codes", [])) or "0")}</td></tr>' for g in gates)
            inv_parts.append(
                f'<h3>Gates</h3><table><thead><tr><th>Gate</th><th>Status</th><th class="num">Duration</th>'
                f'<th>Exit codes</th></tr></thead><tbody>{gate_rows}</tbody></table>'
            )
        if unmapped:
            unmapped_rows = "".join(
                f'<tr><td>{esc(c.get("suite", "-"))}</td><td>{esc(c.get("runner", "-"))}</td>'
                f'<td><code>{esc(c.get("native_id", "-"))}</code></td>'
                f'<td>{esc(c.get("parameter_id") or "—")}</td>'
                f'<td>{_badge(c.get("status", "passed"))}</td>'
                f'<td class="num">{round(float(c["duration_s"]), 2)}s</td></tr>' if c.get("duration_s") is not None else
                f'<tr><td>{esc(c.get("suite", "-"))}</td><td>{esc(c.get("runner", "-"))}</td>'
                f'<td><code>{esc(c.get("native_id", "-"))}</code></td>'
                f'<td>{esc(c.get("parameter_id") or "—")}</td>'
                f'<td>{_badge(c.get("status", "passed"))}</td><td class="num">—</td></tr>'
                for c in unmapped)
            inv_parts.append(
                f'<h3>Unmapped test cases ({len(unmapped)})</h3><table><thead><tr><th>Suite</th><th>Runner</th>'
                f'<th>Test ID</th><th>Parameter / example</th><th>Status</th><th class="num">Duration</th></tr></thead>'
                f'<tbody>{unmapped_rows}</tbody></table>'
            )
        elif suites or gates:
            inv_parts.append('<p class="note">All executed tests are mapped to acceptance scenarios.</p>')
        if inv_parts:
            inventory_html = (
                f'<h2>Test inventory</h2><p class="hint">Suites, gates, and unmapped test cases for this run.</p>'
                f'{"".join(inv_parts)}'
            )
    blocks = []
    for epic in sorted(report["epics"], key=lambda e: e["status"] == "NOT MIGRATED"):  # epics with results first
        if epic["status"] == "NOT MIGRATED":
            blocks.append(f'<div class="plain"><span class="id">{esc(epic["id"])}</span>{_badge("NOT MIGRATED")}'
                          f'<span class="title">{esc(epic["title"])}</span>'
                          f'<span class="small">{epic["story_count"]} stories, no feature files</span></div>')
            continue
        stories = "".join(
            f'<details class="story" open><summary><span class="id">{esc(s["id"])}</span>{_badge(s["status"])}'
            f'<span class="title">{esc(s["title"])}</span><span class="small">{len(s["scenarios"])} scenarios</span></summary>'
            f'{"".join(_scenario_html(row, public_safe=public_safe) for row in s["scenarios"])}</details>' for s in epic["stories"])
        blocks.append(f'<details class="epic" open><summary><span class="id">{esc(epic["id"])}</span>{_badge(epic["status"])}'
                      f'<span class="title">{esc(epic["title"])}</span></summary>{stories}</details>')
    return (f'<!doctype html><html lang="en"><head><meta charset="utf-8">'
            f'<meta name="viewport" content="width=device-width,initial-scale=1"><title>Feature test report</title>'
            f'<style>{HTML_STYLE}</style></head><body><main><h1>Feature test report</h1>'
            f'<div class="meta">Generated {esc(generated_at)} from {esc(store)}. Each bar is one recorded run, oldest to '
            f'newest; hover for its date and commit. A * after a commit means the tree had uncommitted changes.</div>'
            f'<div class="tiles">{tiles}</div>{inventory_html}{dashboard}{"".join(blocks)}</main></body></html>')


# ---------------------------------------------------------------- cli

def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--json", action="store_true", help="machine-readable output")
    parser.add_argument("--store", default=os.environ.get("SITEPULSE_TEST_HISTORY", DEFAULT_STORE),
                        help=f"history store: git:<branch> or a directory (default {DEFAULT_STORE})")
    sub = parser.add_subparsers(dest="command", required=True)
    chk = sub.add_parser("check", help="static consistency gate")
    chk.add_argument("--offline", action="store_true",
                     help="skip the closed-issue warning for @pending notes (it needs the gh CLI)")
    chk.add_argument("--require-run", action="store_true",
                     help="also fail when the current branch has no recorded run in the history")
    sub.add_parser("affected", help="which tests the changes on this branch call for")
    task_report = sub.add_parser("task-report", help="the latest run of the current task as markdown")
    task_report.add_argument("--task", help="task label (default: runs made on the current branch)")
    rec = sub.add_parser("record", help="append the last run to the history")
    rec.add_argument("--executions", type=Path, default=EXECUTIONS)
    rec.add_argument("--trigger", help="who started the run (default: ci when $CI is set, else local)")
    rec.add_argument("--task", help="label of the work this run verifies (default: $SITEPULSE_TASK, else the branch)")
    rec.add_argument("--push", metavar="REMOTE", help="git:<branch> store only: also push the branch to this remote")
    rep = sub.add_parser("report", help="latest status per epic, story and scenario")
    rep.add_argument("--epic")
    rep.add_argument("--story")
    rep.add_argument("--steps", action="store_true", help="show the steps of each scenario's last run")
    hist = sub.add_parser("history", help="runs over time for an SC-, STORY- or EPIC- id")
    hist.add_argument("id")
    hist.add_argument("--limit", type=int, default=20)
    runs_cmd = sub.add_parser("runs", help="one line per recorded run")
    runs_cmd.add_argument("--limit", type=int, default=20)
    runs_cmd.add_argument("--detail", action="store_true", help="list the scenarios of each run")
    page = sub.add_parser("html", help="the report as one self-contained HTML page")
    page.add_argument("--epic")
    page.add_argument("--story")
    page.add_argument("--out", type=Path, default=HTML_REPORT)
    for command in (rep, hist, page, runs_cmd, task_report):
        command.add_argument("--runs", type=int, default=200, help="how many of the newest runs to read")
    args = parser.parse_args(argv)

    if args.command == "check":
        catalogue = load_catalogue()
        evidence = scenario_evidence(catalogue)
        problems = check(catalogue, evidence)
        note = ""
        if args.require_run:
            run_problems, note = require_run(catalogue, open_store(args.store))
            problems += run_problems
        closed = None if args.offline else fetch_closed_issues()
        warnings = closed_issue_warnings(catalogue, closed) if closed is not None else []
        summary = {"migrated_epics": catalogue.migrated_epics, "scenarios": len(catalogue.scenarios),
                   "by_mode": dict(Counter(s.mode for s in catalogue.scenarios)),
                   "linked_tests": sum(len(v) for v in catalogue.links.values()),
                   "verified_scenarios": evidence[2]}
        if args.require_run:
            summary["test_run"] = note
        if args.json:
            print(json.dumps({"status": "FAILED" if problems else "PASSED", "problems": problems,
                              "warnings": warnings, **summary}, indent=2))
        else:
            if warnings:
                print("\n".join(f"warning: {w}" for w in warnings), file=sys.stderr)
            print("\n".join(problems) if problems else
                  f"OK: {summary['scenarios']} scenarios in {', '.join(summary['migrated_epics']) or 'no epic'} "
                  f"({summary['by_mode']}), {summary['linked_tests']} declarations, "
                  f"{summary['verified_scenarios']} verified scenarios"
                  + (f"\ntest run: {note}" if note else ""))
        return 1 if problems else 0

    if args.command == "affected":
        selection = affected(load_catalogue())
        if args.json:
            print(json.dumps(selection, indent=2))
        else:
            scope = {"none": "nothing to run", "full": "full suite"}.get(selection["mode"], f"pytest -m \"{selection.get('marker')}\"")
            print(f"{selection['mode']}: {scope}")
            print("\n".join(f"  {reason}" for reason in selection["reasons"][:40]))
        return 0
    store = open_store(args.store)
    if args.command == "record":
        meta = run_metadata(trigger=args.trigger, task=args.task)
        count = record_run(args.executions, store, meta)
        if count:
            run = next(r for r in build_runs(load_history(store, 10_000), load_catalogue(), limit=10_000)
                       if r["run_id"] == meta["run_id"])
            store.write(f"reports/{meta['run_id'][:4]}/{meta['run_id']}.md", run_markdown(run),
                        f"Test report {meta['run_id']}")
        if count and args.push:
            if not isinstance(store, GitStore):
                parser.error("--push needs a git:<branch> store")
            store.push(args.push)
        result = {"run_id": meta["run_id"], "records": count, "store": store.describe(), "pushed": bool(count and args.push)}
        print(json.dumps(result) if args.json else
              (f"recorded {count} test executions as {meta['run_id']} in {store.describe()}" if count
               else f"nothing to record: {args.executions} has no executions"))
        return 0

    history = load_history(store, args.runs)
    if args.command == "history":
        result = build_history(history, args.id, args.limit)
        print(json.dumps(result, indent=2, ensure_ascii=False)) if args.json else print_history(result)
        return 0
    catalogue = load_catalogue()
    if args.command == "task-report":
        mine = runs_of_task(build_runs(history, catalogue, limit=10_000), args.task, run_metadata()["branch"])
        if not mine:
            print("no run recorded for this task", file=sys.stderr)
            return 1
        if args.json:
            print(json.dumps(mine[0], indent=2, ensure_ascii=False))
            return 0
        problems, note = require_run(catalogue, store)
        body = re.sub(r"(?m)^(#+) ", lambda m: "##" + m.group(1) + " ", run_markdown(mine[0]))
        print("## Test report\n\n"
              f"- **Gate `test-run-recorded`:** {'FAILED: ' + ' '.join(problems) if problems else 'passed: ' + note}\n"
              f"- **Runs recorded for this task:** {len(mine)} (latest below; all under `.specify/executions/reports/`)\n\n"
              + body, end="")
        return 0
    if args.command == "runs":
        runs = build_runs(history, catalogue, args.limit)
        print(json.dumps(runs, indent=2, ensure_ascii=False)) if args.json else print_runs(runs, args.detail)
        return 0
    report = build_report(catalogue, history, args.epic, args.story)
    if args.command == "html":
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(render_html(report, datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC"),
                                        store.describe(), build_runs(history, catalogue)), encoding="utf-8")
        print(json.dumps({"report": str(args.out)}) if args.json else f"wrote {args.out}")
        return 0
    print(json.dumps(report, indent=2, ensure_ascii=False)) if args.json else print_report(report, args.steps)
    return 1 if FAILING & set(report["story_status_counts"]) else 0


if __name__ == "__main__":
    sys.exit(main())
