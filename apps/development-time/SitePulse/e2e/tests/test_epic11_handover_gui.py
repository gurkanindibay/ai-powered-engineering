"""EPIC-11 / STORY-11-12: a manager records an election with a handover overlap and sees its end date."""
from __future__ import annotations

import json
from datetime import date, timedelta

import pytest

from pages import ManagerCockpit
from support.flutter import by_id, text_of

OVERLAP_DAYS = 7


def _dotted(day: date) -> str:
    return day.strftime("%d.%m.%Y")


@pytest.mark.covers("SC-11-12-23")
@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.area_auth
def test_election_with_overlap_shows_the_end_date_of_the_handover(login_as, page, api, actors, stack):
    manager = api.login(**actors["manager"])
    today = date.fromisoformat(stack.fixture_today)
    decision = api.call("POST", "/api/v1/assembly/decisions", manager.token, body={
        "decided_on": today.isoformat(), "title": "Yeni yönetici seçimi", "text": "Genel kurul yeni yönetici seçti.",
    })
    successor = stack.sql(f"SELECT id FROM users WHERE email = '{actors['homeowner']['email']}';")
    outgoing = str(manager.user["id"])

    login_as("manager")
    ManagerCockpit(page).wait()
    assert by_id(page, "handover_notice").count() == 0, "no handover notice before an election overlap exists"
    # Recording an election is step-up gated; verify the browser's own session first.
    token = json.loads(page.evaluate("() => window.localStorage.getItem('sitepulse.e2e_session')"))["access_token"]
    api.call("POST", "/api/v1/auth/step-up", token, body={"password": actors["manager"]["password"]})

    by_id(page, "management_terms_open").click()
    by_id(page, "election_decision").wait_for(timeout=15_000)
    by_id(page, "election_decision").click()
    by_id(page, f"election_decision_{decision['id']}").click()
    by_id(page, "election_add_manager").click()
    by_id(page, f"election_candidate_{successor}").click()
    by_id(page, "election_handover_days_7").click()
    by_id(page, "election_save").click()

    end = today + timedelta(days=OVERLAP_DAYS)
    by_id(page, "handover_notice").wait_for(timeout=20_000)
    shown = text_of(by_id(page, "handover_notice"))
    assert "Geçici devir süreci" in shown
    assert _dotted(end) in shown, shown

    rows = stack.sql(
        "SELECT user_id || '|' || starts_on || '|' || COALESCE(ends_before::text, '') FROM management_terms "
        f"WHERE role = 'SITE_MANAGER' AND site_id = {manager.user['site_id']} ORDER BY user_id;"
    ).split("\n")
    assert f"{successor}|{today}|" in rows, "the elected manager's term starts on the decision date"
    assert any(r.startswith(f"{outgoing}|") and r.endswith(f"|{end}") for r in rows), \
        "the outgoing manager's term ends when the overlap ends"
