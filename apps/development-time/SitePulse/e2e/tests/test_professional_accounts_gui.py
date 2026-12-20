"""STORY-07-22: a manager invites an owner as auditor, the owner switches role, then loses it."""
from __future__ import annotations

import pytest

from support.api import ApiError, raw_call
from support.journey_snapshots import journey_site
from support.flutter import by_id, fill
from support.professionals import invite, manager_session

MANAGER_EMAIL = "mehmet.demir@begonya.com"
MANAGER_PASSWORD = "mehmet123"


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.covers("SC-07-22-08")
@pytest.mark.gui_id("GUI-07-16")
def test_an_owner_invited_as_auditor_switches_role(api, stack, page, login_page):
    owner_email, owner_id, owner_person, owner_name = stack.sql(
        "SELECT u.email || '|' || u.id || '|' || p.id || '|' || p.full_name FROM users u "
        "JOIN persons p ON p.id = u.person_id WHERE u.role = 'HOME_OWNER' AND u.site_id = 1 "
        "AND u.is_active AND u.password_hash IS NOT NULL AND lower(p.email) = lower(u.email) "
        "ORDER BY u.id LIMIT 1;"
    ).split("|")
    # The owner signs in with the manager's password for this test.
    stack.sql(
        "UPDATE users SET password_hash = (SELECT password_hash FROM users "
        f"WHERE email = '{MANAGER_EMAIL}'), must_change_password = false WHERE id = {int(owner_id)};"
    )
    stack.restart_backend()

    login_page.login(MANAGER_EMAIL, MANAGER_PASSWORD)
    by_id(page, "btn_open_profile").click()
    by_id(page, "btn_open_professionals").click()
    by_id(page, "btn_invite_professional").click()
    by_id(page, "invite_role_auditor").click()
    by_id(page, "sp_person_field").click()
    fill(page, "sp_person_search", owner_name)
    by_id(page, f"sp_person_result_{owner_person}").click()
    by_id(page, "btn_send_invitation").click()
    # Granting access asks for the password again.
    fill(page, "step_up_password", MANAGER_PASSWORD)
    by_id(page, "btn_step_up_verify").click()
    by_id(page, f"professional_auditor_{owner_email}").wait_for(state="attached")

    page.context.clear_cookies()
    page.evaluate("() => { localStorage.clear(); sessionStorage.clear(); }")
    page.reload()
    login_page.login(owner_email, MANAGER_PASSWORD)
    by_id(page, "btn_open_profile").click()
    by_id(page, "profile_auditor_1").click()
    by_id(page, "finance_tab_ledger").wait_for(timeout=20_000)
    assert stack.wait_sql(
        "SELECT active_role FROM auth_sessions "
        f"WHERE user_id = {int(owner_id)} AND revoked_at IS NULL ORDER BY created_at DESC LIMIT 1;",
        "AUDITOR",
    ) == "AUDITOR"

    # Back to the owner's own role, with the same session.
    by_id(page, "btn_open_profile").click()
    by_id(page, "profile_homeOwner_1").click()
    by_id(page, "hero_balance_amount").wait_for(timeout=20_000)

    auditor = api.login(owner_email, MANAGER_PASSWORD)
    api.call("POST", "/api/v1/auth/switch-profile", auditor.token, body={"site_id": "1", "role": "AUDITOR"})
    api.call("GET", "/api/v1/accounting/trial-balance", auditor.token)
    manager = manager_session(api, MANAGER_EMAIL, MANAGER_PASSWORD)
    api.call("DELETE", f"/api/v1/site-admin/professionals/{owner_id}/AUDITOR", manager.token)
    with pytest.raises(ApiError, match="-> 40[13]"):
        api.call("GET", "/api/v1/accounting/trial-balance", auditor.token)
    assert api.login(owner_email, MANAGER_PASSWORD).user["role"] == "HOME_OWNER"


@pytest.mark.role_manager
@pytest.mark.covers("SC-07-22-09")
@pytest.mark.layer("api")
def test_an_owner_auditor_decides_reopens_in_the_database(request, api, actors, stack):
    """The reopen roster comes from SQL: an owner chosen as auditor holds the role in a row only."""
    with journey_site(request, api, actors, stack, "F2") as (fixture, _):
        site, manager = fixture.site_id, fixture.manager
        api.create_period(manager, "Ekim 2026", "2026-10-10")
        api.accrue_period(manager, "Ekim 2026", None, "2026-10-10")
        period = stack.sql(f"SELECT id FROM dues_periods WHERE site_id = {int(site)};")
        api.close_period(manager, int(period))
        api.call("POST", "/api/v1/auth/step-up", manager.token, body={"password": fixture.manager_password})

        owner_id, owner_email = stack.sql(
            f"SELECT id || '|' || email FROM users WHERE site_id = {int(site)} "
            "AND role = 'HOME_OWNER' AND is_active ORDER BY id LIMIT 1;"
        ).split("|")
        invite(api, manager, owner_email, "AUDITOR")
        stack.sql(
            "UPDATE users SET must_change_password = false, password_hash = (SELECT password_hash "
            f"FROM users WHERE id = {int(manager.user['id'])}) WHERE id = {int(owner_id)};"
        )
        api.call(
            "POST", f"/api/v1/dues/periods/{period}/reopen", manager.token,
            body={"site_id": site, "reason": "Amounts were entered wrongly"},
        )
        pending = stack.sql(f"SELECT id FROM dues_period_reopen_requests WHERE site_id = {int(site)};")
        decide = f"/api/v1/dues/period-reopen-requests/{pending}/decide"

        status, answer = raw_call(api, "POST", decide, manager.token, {"approve": True})
        assert status == 403, f"The manager must not bypass the auditor: {status} {answer}"

        owner = api.login(owner_email, fixture.manager_password)
        api.call(
            "POST", "/api/v1/auth/switch-profile", owner.token,
            body={"site_id": site, "role": "AUDITOR"},
        )
        status, answer = raw_call(api, "POST", decide, owner.token, {"approve": True})
        assert status == 200, f"The owner-auditor approves: {status} {answer}"



def _professionals(api, actors, stack, site: int = 1):
    """A signed-in platform administrator and that site's professionals route."""
    saas = api.login(**actors["saas"])
    api.call("POST", "/api/v1/auth/step-up", saas.token, body={"password": actors["saas"]["password"]})
    return saas, f"/api/v1/saas/sites/{site}/professionals"


@pytest.mark.role_saas
@pytest.mark.layer("api")
def test_the_platform_administrator_manages_professionals_in_the_database(api, actors, stack):
    saas, base = _professionals(api, actors, stack)
    email = "platform-accountant@e2e.test"
    answer = api.call("POST", base, saas.token, body={
        "email": email, "full_name": "Platform Accountant", "role": "ACCOUNTANT",
    })
    assert answer["status"] == "INVITED"
    holder = next(item for item in api.call("GET", base, saas.token) if item["email"] == email)
    item = f"{base}/{holder['user_id']}"

    for method, path, body in (
        ("PUT", f"{item}/agreement", {"signed_on": "2025-01-05", "reference": "DPA-SAAS"}),
        ("POST", f"{item}/ACCOUNTANT/resend", {}),
        ("DELETE", f"{item}/ACCOUNTANT", None),
    ):
        status, text = raw_call(api, method, path, saas.token, body)
        assert status in {200, 204}, f"{method} {path}: {status} {text}"
    assert all(item["email"] != email for item in api.call("GET", base, saas.token))


@pytest.mark.role_saas
@pytest.mark.layer("api")
def test_the_database_refuses_a_manager_as_auditor_of_the_same_site(api, actors, stack):
    saas, base = _professionals(api, actors, stack)
    status, text = raw_call(api, "POST", base, saas.token, {
        "email": MANAGER_EMAIL, "full_name": "Site Manager", "role": "AUDITOR",
    })
    assert status == 409 and "cannot also be the auditor" in text, f"{status} {text}"

    # The other direction: a site's auditor is never made its manager.
    api.call("POST", base, saas.token, body={
        "email": "platform-auditor@e2e.test", "full_name": "Platform Auditor", "role": "AUDITOR",
    })
    with pytest.raises(Exception) as refusal:
        stack.sql("UPDATE users SET role = 'SITE_MANAGER' WHERE email = 'platform-auditor@e2e.test';")
    assert "cannot also be the auditor" in str(refusal.value)


@pytest.mark.role_saas
@pytest.mark.layer("api")
def test_an_address_of_a_deactivated_account_is_invited_like_any_other(api, actors, stack):
    saas, base = _professionals(api, actors, stack)
    invitation = {"email": "left-earlier@e2e.test", "full_name": "Left Earlier", "role": "AUDITOR"}
    api.call("POST", base, saas.token, body=invitation)
    stack.sql(f"UPDATE users SET is_active = false WHERE email = '{invitation['email']}';")
    stack.restart_backend()
    saas, base = _professionals(api, actors, stack)

    status, text = raw_call(api, "POST", base, saas.token, invitation)

    assert status == 200 and '"INVITED"' in text, f"{status} {text}"


@pytest.mark.role_manager
@pytest.mark.layer("api")
def test_removing_a_role_keeps_the_persons_other_sessions(api, actors, stack):
    manager = manager_session(api, MANAGER_EMAIL, MANAGER_PASSWORD)
    owner_email, owner_id = stack.sql(
        "SELECT email || '|' || id FROM users WHERE role = 'HOME_OWNER' AND site_id = 1 "
        "AND is_active AND password_hash IS NOT NULL ORDER BY id LIMIT 1;"
    ).split("|")
    stack.sql(
        "UPDATE users SET password_hash = (SELECT password_hash FROM users "
        f"WHERE email = '{MANAGER_EMAIL}'), must_change_password = false WHERE id = {int(owner_id)};"
    )
    invite(api, manager, owner_email, "AUDITOR")
    as_owner = api.login(owner_email, MANAGER_PASSWORD)
    as_auditor = api.login(owner_email, MANAGER_PASSWORD)
    api.call(
        "POST", "/api/v1/auth/switch-profile", as_auditor.token,
        body={"site_id": "1", "role": "AUDITOR"},
    )

    api.call("DELETE", f"/api/v1/site-admin/professionals/{owner_id}/AUDITOR", manager.token)

    assert raw_call(api, "GET", "/api/v1/auth/me", as_auditor.token)[0] == 401
    status, text = raw_call(api, "GET", "/api/v1/auth/me", as_owner.token)
    assert status == 200, f"The owner session must survive: {status} {text}"
