"""STORY-07-23: the manager's mode switch decides what the dashboard shows."""
from __future__ import annotations

import pytest

from pages.manager import DuesManagement
from pages.shell import Shell
from support.flutter import by_id
from support.journey_gui import journey_site, sign_in_manager
from support.journey_snapshots import audit_mark


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.covers("SC-07-23-16")
@pytest.mark.gui_id("GUI-07-17")
def test_switching_to_standard_mode_removes_the_year_card(
    request, api, actors, stack, page, login_page,
):
    with journey_site(request, api, actors, stack, "F5") as fixture:
        site_id = int(fixture.site_id)
        sign_in_manager(page, login_page, fixture)
        # No accountant is assigned, so the site starts in simple mode.
        by_id(page, "cockpit_year_card").wait_for(timeout=15_000)

        # Audit rows outlive stack resets, so count only the ones written from here on.
        seen = audit_mark(stack, site_id)
        dues = DuesManagement(page).open().open_periods()
        by_id(page, "site_mode_standard").click()
        assert stack.wait_sql(
            f"SELECT site_mode FROM sites WHERE id = {site_id};", "STANDARD",
        ) == "STANDARD"
        dues.close_periods()
        Shell(page).nav("home")

        by_id(page, "btn_open_unified_dues_center").wait_for(timeout=15_000)
        by_id(page, "cockpit_year_card").wait_for(state="detached", timeout=15_000)
        by_id(page, "cockpit_year_strip").wait_for(timeout=15_000)
        assert stack.sql(
            "SELECT changes->>'from' || '>' || (changes->>'to') FROM audit_events "
            f"WHERE site_id = {site_id} AND event_id > {seen} AND action = 'SITE_MODE_CHANGED';"
        ) == "SIMPLE>STANDARD"
