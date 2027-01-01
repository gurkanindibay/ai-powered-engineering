"""STORY-07-21 / STORY-07-15: the manager runs the billing period actions from the management page.

Every action under test (accrue, close, request a reopen) is pressed in the browser; the periods
themselves are only created through the API as the starting state, and each outcome is checked
against the database.
"""
from __future__ import annotations

import pytest

from pages import DuesManagement, ManagerCockpit
from support.flutter import by_id, fill, text_of

PERIOD, DUE = "Ekim 2026", "2026-10-15"
REASON = "Tutarlar yanlis girildi, duzeltme gerekiyor."


def _period_id(stack) -> str:
    return stack.sql(f"SELECT id FROM dues_periods WHERE period_name = '{PERIOD}';")


@pytest.fixture
def manager_session(api, actors):
    return api.login(**actors["manager"])


def _open_management(login_as, page) -> DuesManagement:
    login_as("manager")
    ManagerCockpit(page).wait()
    return DuesManagement(page).open().open_periods()


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.area_finance
@pytest.mark.covers("SC-07-07-01")
def test_draft_period_is_accrued_from_its_row_and_then_offers_close(login_as, page, api, manager_session, stack):
    api.create_period(manager_session, PERIOD, DUE)
    units = stack.sql("SELECT count(*) FROM units WHERE site_id = 1 AND deleted_at IS NULL;")
    period_id = _period_id(stack)
    assert stack.sql(f"SELECT status FROM dues_periods WHERE id = {period_id};") == "DRAFT"

    _open_management(login_as, page)
    assert by_id(page, f"period_action_accrue_{period_id}").is_enabled()
    assert not by_id(page, f"period_action_close_{period_id}").is_enabled(), "a draft cannot be closed"
    assert not by_id(page, f"period_action_reopen_{period_id}").is_enabled()

    by_id(page, f"period_action_accrue_{period_id}").click()
    by_id(page, "btn_confirm_period_accrual").wait_for(timeout=10_000)
    by_id(page, "btn_confirm_period_accrual").click()
    by_id(page, "snackbar_accrual_result").wait_for(timeout=15_000)

    assert stack.wait_sql(f"SELECT status FROM dues_periods WHERE id = {period_id};", "OPEN") == "OPEN"
    assert stack.sql(f"SELECT count(*) FROM dues_liabilities WHERE period = '{PERIOD}';") == units
    by_id(page, "snackbar_accrual_result").wait_for(state="detached", timeout=15_000)
    assert "Tüm daireler tahakkuk edildi" in text_of(by_id(page, f"period_action_accrue_{period_id}"))
    assert by_id(page, f"period_action_close_{period_id}").is_enabled()


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.area_finance
@pytest.mark.covers("SC-07-15-01")
@pytest.mark.covers("SC-07-19-09")
def test_open_period_is_closed_then_a_reopen_request_is_filed(login_as, page, api, manager_session, stack):
    api.create_period(manager_session, PERIOD, DUE)
    api.accrue_period(manager_session, PERIOD, None, DUE)
    period_id = _period_id(stack)

    _open_management(login_as, page)
    by_id(page, f"period_action_close_{period_id}").click()
    by_id(page, f"period_close_next_{period_id}").click()
    by_id(page, f"period_close_confirm_{period_id}").click()
    by_id(page, f"period_close_done_{period_id}").click()
    by_id(page, f"period_status_{period_id}").wait_for(timeout=15_000)
    page.wait_for_function(
        "id => document.querySelector(`[flt-semantics-identifier=\"${id}\"]`)?.textContent.includes('Ay kapalı')"
        " || document.querySelector(`[flt-semantics-identifier=\"${id}\"]`)?.getAttribute('aria-label')?.includes('Ay kapalı')",
        arg=f"period_status_{period_id}",
        timeout=15_000,
    )
    assert stack.sql(f"SELECT status FROM dues_periods WHERE id = {period_id};") == "CLOSED"
    assert stack.sql(f"SELECT count(*) FROM dues_period_snapshots WHERE period_key = '2026-10';") == "1"
    assert not by_id(page, f"period_action_close_{period_id}").is_enabled()
    assert by_id(page, f"period_action_reopen_{period_id}").is_enabled()

    by_id(page, f"period_action_reopen_{period_id}").click()
    by_id(page, f"period_reopen_reason_{period_id}").wait_for(timeout=15_000)
    by_id(page, f"period_reopen_hint_{period_id}").wait_for()
    fill(page, f"period_reopen_reason_{period_id}", REASON)
    by_id(page, f"period_reopen_submit_{period_id}").click()

    by_id(page, f"period_open_requests_{period_id}").wait_for(timeout=15_000)
    row = stack.sql(
        "SELECT status || '|' || reason FROM dues_period_reopen_requests "
        f"WHERE period_id = {period_id};"
    )
    assert row == f"PENDING|{REASON}"
    assert stack.sql(f"SELECT status FROM dues_periods WHERE id = {period_id};") == "CLOSED", \
        "the period stays closed until a second manager approves"
    assert not by_id(page, f"period_action_reopen_{period_id}").is_enabled(), "one pending request at a time"


@pytest.mark.role_manager
@pytest.mark.edge
@pytest.mark.area_finance
@pytest.mark.covers("SC-07-19-10")
def test_reopen_request_with_a_short_reason_is_not_sent(login_as, page, api, manager_session, stack):
    api.create_period(manager_session, PERIOD, DUE)
    api.accrue_period(manager_session, PERIOD, None, DUE)
    period_id = _period_id(stack)
    api.close_period(manager_session, period_id)

    _open_management(login_as, page)
    by_id(page, f"period_action_reopen_{period_id}").click()
    by_id(page, f"period_reopen_reason_{period_id}").wait_for(timeout=15_000)
    fill(page, f"period_reopen_reason_{period_id}", "kisa")
    by_id(page, f"period_reopen_submit_{period_id}").click()

    by_id(page, f"period_reopen_reason_error_{period_id}").wait_for(timeout=10_000)
    assert "20 karakter" in text_of(by_id(page, f"period_reopen_reason_error_{period_id}"))
    assert by_id(page, f"period_reopen_reason_{period_id}").count() == 1, "the form stays open"
    assert stack.sql(f"SELECT count(*) FROM dues_period_reopen_requests WHERE period_id = {period_id};") == "0"
