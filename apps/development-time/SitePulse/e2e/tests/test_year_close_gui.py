"""STORY-07-17: a manager closes a fiscal year from the year page's wizard."""
from __future__ import annotations

import pytest

from support.flutter import ID_ATTR, by_id, by_id_prefix, fill
from support.journey_gui import journey_site, open_dues_segment, sign_in_manager


def _year_waiting_for_close(stack, site_id: int) -> None:
    """Fiscal year 2025 in CLOSING with every month closed and reviewed (Arrange only)."""
    stack.sql(
        "INSERT INTO dues_periods (site_id, period_name, period_key, due_date, status, review_status) "
        f"SELECT {site_id}, to_char(m, 'YYYY-MM'), to_char(m, 'YYYY-MM'), m::date + 14, 'CLOSED', 'REVIEWED' "
        "FROM generate_series('2025-01-01'::date, '2025-12-01'::date, '1 month') AS m; "
        f"UPDATE site_bank_accounts SET is_active = FALSE WHERE site_id = {site_id}; "
        f"DELETE FROM fiscal_years WHERE site_id = {site_id}; "
        "INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status) "
        f"VALUES ({site_id}, 2025, 1, '2025-01-01', '2025-12-31', 'CLOSING');"
    )
    stack.restart_backend()


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.covers("SC-07-17-10")
@pytest.mark.gui_id("GUI-07-14")
def test_manager_closes_the_fiscal_year_from_the_wizard(
    request, api, actors, stack, page, login_page,
):
    with journey_site(request, api, actors, stack, "F7") as fixture:
        site_id = int(fixture.site_id)
        _year_waiting_for_close(stack, site_id)
        sign_in_manager(page, login_page, fixture)
        open_dues_segment(page, 0).open_periods()
        by_id(page, "fiscal_year_open").click()
        by_id(page, "year_close_start").click()
        by_id(page, "year_close_to_preview").click()

        # YC6 (and YC5 on some sites) are warnings: each needs a written reason.
        by_id(page, "year_close_to_warnings").click()
        reason_ids = by_id_prefix(page, "year_close_reason_")
        reason_ids.first.wait_for(state="attached")
        for test_id in reason_ids.evaluate_all(
            "(nodes, attr) => nodes.map(node => node.getAttribute(attr))", ID_ATTR
        ):
            fill(page, test_id, "Yönetim kurulunda kararlaştırıldı")
        by_id(page, "year_close_to_confirm").click()
        by_id(page, "year_close_confirm").click()
        by_id(page, "year_close_result").wait_for(state="attached")

        assert stack.sql(
            f"SELECT status FROM fiscal_years WHERE site_id = {site_id} AND fiscal_year = 2025;"
        ) == "CLOSED"
        assert stack.sql(
            f"SELECT COUNT(*) FROM fiscal_year_snapshots WHERE site_id = {site_id} AND fiscal_year = 2025;"
        ) == "1"
