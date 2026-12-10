"""STORY-07-14: a manager downloads a closed month's closing pack from the browser."""
from __future__ import annotations

from pathlib import Path

import pytest

from support.flutter import by_id
from support.journey_gui import journey_site, open_dues_segment, sign_in_manager


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.covers("SC-07-14-06")
@pytest.mark.gui_id("GUI-07-11")
def test_closed_month_page_downloads_the_closing_pack(
    request, api, actors, stack, page, login_page, tmp_path: Path,
):
    with journey_site(request, api, actors, stack, "F7") as fixture:
        period_id = stack.sql(
            "SELECT id FROM dues_periods "
            f"WHERE site_id = {int(fixture.site_id)} AND period_name = 'Eylül 2026';"
        )
        sign_in_manager(page, login_page, fixture)
        open_dues_segment(page, 0).open_periods()
        by_id(page, f"period_details_{period_id}").click()

        with page.expect_download() as download_info:
            by_id(page, "closing_pack_download_v1").click()
        download = download_info.value

        assert download.suggested_filename.startswith("kapanis-paketi-")
        assert download.suggested_filename.endswith("-v1.pdf")
        saved = tmp_path / "closing-pack.pdf"
        download.save_as(saved)
        assert saved.read_bytes().startswith(b"%PDF")
