"""STORY-07-18: the period list tells the manager what happens next and why not."""
from __future__ import annotations

import pytest

from support.flutter import by_id, text_of
from support.journey_gui import journey_site, open_dues_segment, sign_in_manager


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.covers("SC-07-18-08")
@pytest.mark.covers("SC-07-18-09")
@pytest.mark.gui_id("GUI-07-13")
def test_closed_month_names_its_next_step_and_refused_action(
    request, api, actors, stack, page, login_page,
):
    with journey_site(request, api, actors, stack, "F7") as fixture:
        period_id = stack.sql(
            "SELECT id FROM dues_periods "
            f"WHERE site_id = {int(fixture.site_id)} AND period_name = 'Eylül 2026';"
        )
        sign_in_manager(page, login_page, fixture)
        open_dues_segment(page, 0).open_periods()

        next_step = text_of(by_id(page, f"period_next_step_{period_id}"))
        assert "inceleyin" in next_step
        assert "Denetçi" in next_step
        assert "Tahakkuk:" in text_of(by_id(page, f"period_unavailable_{period_id}"))

        year_step = text_of(by_id(page, "fiscal_year_next_step_2026"))
        assert "Sıradaki" in year_step
        assert "Yönetici" in year_step
        assert by_id(page, "fiscal_year_strip_2026").count() == 1
