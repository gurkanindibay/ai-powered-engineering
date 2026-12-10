"""STORY-07-15: a manager closes a clean month from the dashboard in three taps."""
from __future__ import annotations

import pytest

from support.flutter import by_id, text_of
from support.journey_gui import journey_site, sign_in_manager


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.covers("SC-07-15-01")
@pytest.mark.gui_id("GUI-07-12")
def test_clean_month_closes_in_three_taps_from_the_dashboard(
    request, api, actors, stack, page, login_page,
):
    with journey_site(request, api, actors, stack, "F5") as fixture:
        site_id = int(fixture.site_id)
        period_id = stack.sql(
            f"SELECT id FROM dues_periods WHERE site_id = {site_id} AND period_name = 'Eylül 2026';"
        )
        sign_in_manager(page, login_page, fixture)

        by_id(page, "cockpit_close_month").click()
        by_id(page, f"period_close_next_{period_id}").click()
        by_id(page, f"period_close_confirm_{period_id}").click()

        result = by_id(page, f"period_close_result_{period_id}")
        result.wait_for(timeout=15_000)
        assert "kapatıldı" in text_of(result)
        assert stack.sql(
            f"SELECT count(*) FROM dues_period_snapshots WHERE site_id = {site_id} AND period_key = '2026-09';"
        ) == "1"
