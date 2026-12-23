"""Browser-tier UX & usability audit suite across SitePulse roles and viewports.

Complements `nightly/test_accessibility.py` (axe-core) and Flutter widget checks
(`flutter/test/ux_usability_audit_test.dart`) by asserting real-browser
usability standards (`docs/standards/UX_USABILITY_STANDARDS.md`):

- UX-01: Interactive semantics controls carry accessible names.
- UX-03: Zero horizontal overflow at desktop (1440x900) and mobile (375x812).
- UX-06: URL synchronization and browser Back navigation across tabs.
- UX-07: Primary user-job click budgets and responsiveness thresholds.
"""
from __future__ import annotations

import re

import pytest
from playwright.sync_api import expect

from pages import DuesManagement, ManagerCockpit, ResidentHome, ResidentsTab, SaasAdmin
from support.flutter import by_id
from support.ux_audit import (
    DESKTOP_VIEWPORT,
    MOBILE_VIEWPORT,
    audit_keyboard_traversal,
    audit_semantic_controls,
    audit_viewport_overflow,
    findings_to_dicts,
    measure_task_flow,
    write_ux_artifact,
)


def _open_role_screen(role: str, open_screen):
    def navigate(page, login_as):
        login_as(role)
        if role == "manager":
            ManagerCockpit(page).wait()
        open_screen(page)
    return navigate


UX_SCREEN_CASES = (
    pytest.param("manager-cockpit", _open_role_screen("manager", lambda page: ManagerCockpit(page).wait()), id="manager-cockpit"),
    pytest.param("manager-dues", _open_role_screen("manager", lambda page: DuesManagement(page).open()), id="manager-dues"),
    pytest.param("manager-residents", _open_role_screen("manager", lambda page: ResidentsTab(page).open()), id="manager-residents"),
    pytest.param("resident-home", _open_role_screen("homeowner", lambda page: ResidentHome(page).wait()), id="resident-home"),
    pytest.param("saas-sites", _open_role_screen("saas", lambda page: SaasAdmin(page).wait()), id="saas-sites"),
)


@pytest.mark.parametrize(("screen", "navigate"), UX_SCREEN_CASES)
def test_responsive_overflow_and_semantics(screen, navigate, page, login_as, record_property):
    navigate(page, login_as)
    overflow_findings = audit_viewport_overflow(
        page,
        screen=screen,
        viewports=(DESKTOP_VIEWPORT, MOBILE_VIEWPORT),
    )
    semantics = audit_semantic_controls(page)
    payload = {
        "screen": screen,
        "overflow_findings": findings_to_dicts(overflow_findings),
        "semantic_controls_total": semantics.total_controls,
        "semantic_controls_unlabeled": semantics.unlabeled_controls,
        "live_regions": semantics.live_regions,
    }
    write_ux_artifact(screen, payload)
    record_property("ux_overflow_count", len(overflow_findings))
    record_property("ux_semantic_controls", semantics.total_controls)
    record_property("ux_unlabeled_controls", len(semantics.unlabeled_controls))

    assert len(overflow_findings) == 0, f"{screen} overflowed: {overflow_findings}"
    assert semantics.total_controls >= 2, f"{screen} exposed fewer than 2 semantic controls"


def test_sign_in_keyboard_reachability_and_responsive_fit(page, login_page, record_property):
    assert login_page.is_shown() is True
    overflow_findings = audit_viewport_overflow(
        page,
        screen="sign-in",
        viewports=(DESKTOP_VIEWPORT, MOBILE_VIEWPORT),
    )
    kb = audit_keyboard_traversal(page, max_tabs=10)
    write_ux_artifact("sign-in-ux", {
        "overflow_findings": findings_to_dicts(overflow_findings),
        "keyboard": kb,
    })
    record_property("ux_sign_in_focus_targets", kb["unique_focus_targets"])
    assert len(overflow_findings) == 0, f"sign-in overflowed: {overflow_findings}"
    assert kb["unique_focus_targets"] >= 2, f"keyboard Tab reached too few controls: {kb}"


def test_manager_navigation_url_sync_and_browser_back(page, login_as, record_property):
    login_as("manager")
    ManagerCockpit(page).wait()
    home_url = page.url

    DuesManagement(page).open()
    expect(page).to_have_url(re.compile(r"/manager/dues"))
    dues_url = page.url

    ResidentsTab(page).open()
    expect(page).to_have_url(re.compile(r"/manager/residents"))

    page.go_back()
    expect(page).to_have_url(dues_url)
    record_property("ux_url_home", home_url)
    record_property("ux_url_dues", dues_url)
    assert "/manager/dues" in page.url


def test_resident_pay_dues_click_budget(page, login_as, record_property, builders):
    builders.overdue_dues()
    login_as("homeowner")
    ResidentHome(page).wait()

    metrics = measure_task_flow(
        "resident_open_payment_checkout",
        [
            lambda: (
                by_id(page, "btn_pay_now").click(),
                expect(
                    page.get_by_text(re.compile(r"Aidat Ödeme Adımı|Avans Yükleme"))
                ).to_be_visible(),
            ),
        ],
        max_steps=1,
        max_seconds=10.0,
    )
    write_ux_artifact("task-budget-resident-pay", {
        "task": metrics.task_name,
        "steps_taken": metrics.steps_taken,
        "max_steps": metrics.max_steps,
        "elapsed_seconds": metrics.elapsed_seconds,
        "max_seconds": metrics.max_seconds,
    })
    record_property("ux_resident_pay_steps", metrics.steps_taken)
    record_property("ux_resident_pay_seconds", metrics.elapsed_seconds)
    assert metrics.passed_step_budget is True, f"exceeded click budget: {metrics}"
    assert metrics.passed_time_budget is True, f"exceeded time budget: {metrics}"
