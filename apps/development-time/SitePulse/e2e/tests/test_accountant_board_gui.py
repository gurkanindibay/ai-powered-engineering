"""STORY-07-18: an accountant signs in to the board across sites and opens a site."""
from __future__ import annotations

import pytest

from support.flutter import by_id
from support.journey_gui import journey_site
from support.professionals import activate, invite, manager_session

ACCOUNTANT_EMAIL = "muhasebe.board@e2e.test"


ACCOUNTANT_PASSWORD = "Journey-Accountant-5"


def _accountant_of_two_sites(api, stack, fixture) -> None:
    """Both sites' managers invite the same accountant; the year row is SQL arrange."""
    first = manager_session(api, fixture.manager_email, fixture.manager_password)
    invite(api, first, ACCOUNTANT_EMAIL, "ACCOUNTANT")
    activate(api, stack, ACCOUNTANT_EMAIL, ACCOUNTANT_PASSWORD)
    second = manager_session(api, "mehmet.demir@begonya.com", "mehmet123")
    invite(api, second, ACCOUNTANT_EMAIL, "ACCOUNTANT")
    site_id = int(fixture.site_id)
    stack.sql(
        f"DELETE FROM fiscal_years WHERE site_id = {site_id}; "
        "INSERT INTO fiscal_years (site_id, fiscal_year, start_month, start_date, end_date, status) "
        f"VALUES ({site_id}, 2025, 1, '2025-01-01', '2025-12-31', 'CLOSING');"
    )
    stack.restart_backend()


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.covers("SC-07-18-07")
@pytest.mark.gui_id("GUI-07-15")
def test_accountant_works_from_the_board(
    request, api, actors, stack, page, login_page,
):
    with journey_site(request, api, actors, stack, "F7") as fixture:
        site_id = int(fixture.site_id)
        _accountant_of_two_sites(api, stack, fixture)
        login_page.login(ACCOUNTANT_EMAIL, ACCOUNTANT_PASSWORD)

        by_id(page, f"accountant_status_{site_id}").wait_for(state="attached")
        by_id(page, "accountant_status_1").wait_for(state="attached")
        # The journey site's year 2025 is still closing: it is year-end due.
        by_id(page, "accountant_filter_yearEndDue").click()
        by_id(page, f"accountant_status_{site_id}").wait_for(state="attached")

        by_id(page, f"accountant_open_{site_id}").click()
        by_id(page, "fiscal_year_open").wait_for(state="attached")
        by_id(page, "fiscal_year_open").click()
        by_id(page, "fiscal_year_state").wait_for(state="attached")

        assert stack.sql(
            "SELECT s.site_id FROM auth_sessions s JOIN users u ON u.id = s.user_id "
            f"WHERE u.email = '{ACCOUNTANT_EMAIL}' AND s.revoked_at IS NULL "
            "ORDER BY s.created_at DESC LIMIT 1;"
        ) == str(site_id)
