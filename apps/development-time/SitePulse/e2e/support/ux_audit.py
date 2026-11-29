"""Reusable Playwright UX and usability audit helpers for SitePulse Web E2E.

Designed to complement axe-core (`e2e/nightly/test_accessibility.py`) by
measuring real browser usability properties defined in
`docs/standards/UX_USABILITY_STANDARDS.md`:

- UX-01: Semantic tree interactive controls have non-empty accessible labels.
- UX-03: Zero horizontal document overflow across desktop and mobile viewports.
- UX-06: URL synchronization and browser Back/Forward history integrity.
- UX-07: Task click-budget and responsiveness SLO measurement.
- UX-12: Structured JSON evidence artifacts under `e2e/.artifacts/ux/`.
"""
from __future__ import annotations

import json
import time
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import TYPE_CHECKING, Any, Callable, Sequence

if TYPE_CHECKING:
    from playwright.sync_api import Page

ARTIFACTS_DIR = Path(__file__).resolve().parents[1] / ".artifacts" / "ux"


@dataclass(frozen=True)
class ViewportSpec:
    name: str
    width: int
    height: int


DESKTOP_VIEWPORT = ViewportSpec("desktop-1440", 1440, 900)
MOBILE_VIEWPORT = ViewportSpec("mobile-375", 375, 812)
SMALL_PHONE_VIEWPORT = ViewportSpec("small-phone-320", 320, 640)


@dataclass
class BrowserUxFinding:
    rule_id: str
    severity: str
    screen: str
    viewport: str
    detail: str


@dataclass
class TaskFlowMetrics:
    task_name: str
    steps_taken: int
    max_steps: int
    elapsed_seconds: float
    max_seconds: float
    passed_step_budget: bool
    passed_time_budget: bool


@dataclass
class SemanticControlSummary:
    total_controls: int
    unlabeled_controls: list[dict[str, Any]] = field(default_factory=list)
    live_regions: int = 0


def evaluate_viewport_overflow(metrics: dict[str, Any], tolerance_px: int = 2) -> bool:
    """Return True when document scrollWidth exceeds clientWidth beyond tolerance."""
    scroll_w = int(metrics.get("scrollWidth", 0))
    client_w = int(metrics.get("clientWidth", 0))
    return scroll_w > client_w + tolerance_px


def summarize_semantic_controls(nodes: Sequence[dict[str, Any]]) -> SemanticControlSummary:
    """Classify semantic interactive nodes into total and unlabeled counts."""
    unlabeled: list[dict[str, Any]] = []
    live_regions = 0
    total = 0
    for node in nodes:
        if node.get("ariaLive"):
            live_regions += 1
        role = str(node.get("role") or "").lower()
        tag = str(node.get("tag") or "").lower()
        is_interactive = role in ("button", "link", "textbox", "checkbox", "switch", "tab", "menuitem", "radio") or tag in ("button", "input", "textarea", "a")
        if not is_interactive:
            continue
        if node.get("disabled") and tag == "textarea":
            # Exclude Flutter Web's disabled hidden text-input bridge proxy.
            continue
        total += 1
        label = str(node.get("label") or "").strip()
        text = str(node.get("text") or "").strip()
        if not label and not text:
            unlabeled.append({
                "role": role or tag,
                "testId": node.get("testId") or "",
                "bounds": node.get("bounds") or {},
            })
    return SemanticControlSummary(
        total_controls=total,
        unlabeled_controls=unlabeled,
        live_regions=live_regions,
    )


def evaluate_task_budget(
    task_name: str,
    steps_taken: int,
    max_steps: int,
    elapsed_seconds: float,
    max_seconds: float,
) -> TaskFlowMetrics:
    """Build a deterministic task-budget evaluation record."""
    return TaskFlowMetrics(
        task_name=task_name,
        steps_taken=steps_taken,
        max_steps=max_steps,
        elapsed_seconds=round(elapsed_seconds, 3),
        max_seconds=max_seconds,
        passed_step_budget=steps_taken <= max_steps,
        passed_time_budget=elapsed_seconds <= max_seconds,
    )


def audit_viewport_overflow(
    page: "Page",
    screen: str,
    viewports: Sequence[ViewportSpec] = (DESKTOP_VIEWPORT, MOBILE_VIEWPORT),
) -> list[BrowserUxFinding]:
    """Resize the page across `viewports` and report horizontal overflow findings."""
    findings: list[BrowserUxFinding] = []
    original = page.viewport_size
    try:
        for vp in viewports:
            page.set_viewport_size({"width": vp.width, "height": vp.height})
            metrics = page.evaluate(
                """() => ({
                    scrollWidth: document.documentElement.scrollWidth,
                    clientWidth: document.documentElement.clientWidth,
                    innerWidth: window.innerWidth
                })"""
            )
            if evaluate_viewport_overflow(metrics):
                findings.append(BrowserUxFinding(
                    rule_id="UX-03-BROWSER-OVERFLOW",
                    severity="high",
                    screen=screen,
                    viewport=vp.name,
                    detail=(
                        f"Horizontal overflow: scrollWidth={metrics['scrollWidth']}px > "
                        f"clientWidth={metrics['clientWidth']}px"
                    ),
                ))
    finally:
        if original:
            page.set_viewport_size(original)
    return findings


def audit_semantic_controls(page: "Page") -> SemanticControlSummary:
    """Inspect Flutter Web's rendered semantics DOM for unlabeled interactive nodes."""
    nodes = page.evaluate(
        """() => {
            const selectors = [
                'flt-semantics[role]',
                'button', 'a[href]', 'input', 'textarea',
                '[role="button"]', '[role="tab"]', '[role="textbox"]',
                '[role="checkbox"]', '[role="switch"]', '[aria-live]'
            ].join(',');
            const seen = new Set();
            const out = [];
            for (const el of document.querySelectorAll(selectors)) {
                if (seen.has(el)) continue;
                seen.add(el);
                const rect = el.getBoundingClientRect();
                if (rect.width === 0 && rect.height === 0 && !el.getAttribute('aria-live')) continue;
                out.push({
                    tag: el.tagName.toLowerCase(),
                    role: el.getAttribute('role') || '',
                    label: el.getAttribute('aria-label') || el.getAttribute('title') || '',
                    text: (el.innerText || el.textContent || '').trim().slice(0, 80),
                    testId: el.getAttribute('flt-semantics-identifier') || '',
                    ariaLive: el.getAttribute('aria-live') || '',
                    disabled: Boolean(el.disabled || el.getAttribute('aria-disabled') === 'true'),
                    bounds: {w: Math.round(rect.width), h: Math.round(rect.height)}
                });
            }
            return out;
        }"""
    )
    return summarize_semantic_controls(nodes)


def audit_keyboard_traversal(page: "Page", max_tabs: int = 12) -> dict[str, Any]:
    """Press Tab up to `max_tabs` times and verify focus advances without trapping."""
    visited: list[str] = []
    for _ in range(max_tabs):
        page.keyboard.press("Tab")
        active = page.evaluate(
            """() => {
                const el = document.activeElement;
                if (!el || el === document.body) return 'BODY';
                const tag = el.tagName.toLowerCase();
                const role = el.getAttribute('role') || '';
                const id = el.getAttribute('flt-semantics-identifier') || '';
                const label = (el.getAttribute('aria-label') || el.innerText || '').trim().slice(0, 40);
                return `${tag}:${role}:${id}:${label}`;
            }"""
        )
        visited.append(str(active))
    unique_non_body = {item for item in visited if item != "BODY"}
    return {
        "tabs_pressed": max_tabs,
        "unique_focus_targets": len(unique_non_body),
        "sample_targets": sorted(unique_non_body)[:8],
    }


def measure_task_flow(
    task_name: str,
    steps: Sequence[Callable[[], None]],
    *,
    max_steps: int,
    max_seconds: float,
) -> TaskFlowMetrics:
    """Execute user task steps sequentially and score against click & latency budgets."""
    started = time.monotonic()
    for step in steps:
        step()
    elapsed = time.monotonic() - started
    return evaluate_task_budget(
        task_name=task_name,
        steps_taken=len(steps),
        max_steps=max_steps,
        elapsed_seconds=elapsed,
        max_seconds=max_seconds,
    )


def write_ux_artifact(name: str, payload: dict[str, Any], directory: Path | None = None) -> Path:
    """Persist structured JSON UX audit evidence for CI upload."""
    target_dir = directory or ARTIFACTS_DIR
    target_dir.mkdir(parents=True, exist_ok=True)
    path = target_dir / f"{name}.json"
    path.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return path


def findings_to_dicts(findings: Sequence[BrowserUxFinding]) -> list[dict[str, Any]]:
    return [asdict(f) for f in findings]
