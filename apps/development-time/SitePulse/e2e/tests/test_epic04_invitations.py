"""EPIC-04 Invitation & approval workflow."""
from urllib.parse import urlparse

import pytest

from pages import ManagerCockpit
from support import stack as st
from support.flutter import by_id, fill, text_of, wait_for_app



@pytest.fixture
def two_registrations(api, registration_flats):
    """Two self-registrations waiting for the manager (STORY-04-03 public form, via the API)."""
    return [
        api.submit_registration("begonya-sitesi", "Kerem Yılmaz", "kerem.yilmaz@e2e.test", "B Blok", 18, floor=5),
        api.submit_registration("begonya-sitesi", "Selin Ak", "selin.ak@e2e.test", "A Blok", 7, floor=2,
                                is_resident=True),
    ]


@pytest.mark.smoke
@pytest.mark.role_manager
@pytest.mark.gui_id("GUI-04-02")
@pytest.mark.covers("SC-04-04-01")
def test_pending_registrations_are_listed_for_the_manager(login_as, page, two_registrations):
    login_as("manager")
    cockpit = ManagerCockpit(page).wait()
    for request in two_registrations:
        cockpit.pending_card(request["request_id"]).wait_for(timeout=10_000)
    assert cockpit.pending_count() == 2
    for request in two_registrations:
        assert cockpit.pending_card(request["request_id"]).count() == 1


@pytest.mark.smoke
@pytest.mark.role_manager
@pytest.mark.gui_id("GUI-04-03")
@pytest.mark.covers("SC-04-05-01")
def test_approving_a_registration_creates_an_active_account(login_as, page, two_registrations, api, stack):
    login_as("manager")
    cockpit = ManagerCockpit(page).wait()
    kerem = two_registrations[0]
    cockpit.pending_card(kerem["request_id"]).wait_for(timeout=10_000)

    temporary_password = cockpit.approve(kerem["request_id"])

    page.wait_for_function("() => document.querySelector('[flt-semantics-identifier=\"pending_count_badge\"]')"
                           "?.textContent.trim() === '1'", timeout=10_000)
    assert stack.sql("SELECT count(*) FROM users WHERE email = 'kerem.yilmaz@e2e.test';") == "1"
    assert api.login("kerem.yilmaz@e2e.test", temporary_password).user["must_change_password"] is True


@pytest.mark.core
@pytest.mark.covers("SC-04-03-01")
@pytest.mark.layer("api")
def test_home_owner_submits_online_registration(api, registration_flats):
    req = api.submit_registration("begonya-sitesi", "Kerem Yılmaz", "kerem.submit@e2e.test", "B Blok", 18)
    assert req.get("status") == "PENDING"
    assert req.get("request_id") is not None


@pytest.mark.core
@pytest.mark.covers("SC-04-03-02")
@pytest.mark.covers("SC-04-03-03")
@pytest.mark.allow_client_errors(400, url=r"/api/v1/registration/submit/begonya-sitesi$")  # second half submits an invalid token on purpose
def test_signed_out_visitor_opens_generated_invite_link_and_submits(page, api, actors, stack, registration_flats):
    manager = api.login(**actors["manager"])
    stack.sql(
        "INSERT INTO invitation_tokens(token, token_type, site_id, invite_url, expires_at) "
        "VALUES ('expired-site-test', 'SITE', 1, '', now() - interval '1 day');"
    )
    invite = api.call("GET", "/api/v1/registration/invite-link?site_id=1", manager.token)
    assert stack.sql("SELECT count(*) FROM invitation_tokens WHERE token = 'expired-site-test';") == "0"
    parsed = urlparse(invite["join_url"])
    invite_url = f"{st.web_base().rstrip('/')}{parsed.path}?{parsed.query}"

    page.goto(invite_url, wait_until="domcontentloaded")
    wait_for_app(page)
    by_id(page, "public_registration_submit_button").wait_for(timeout=15_000)

    fill(page, "public_registration_block_field", "B Blok")
    fill(page, "public_registration_unit_no_field", "18")
    fill(page, "public_registration_floor_field", "4")
    fill(page, "public_registration_full_name_field", "Kerem Browser")
    fill(page, "public_registration_email_field", "kerem.browser@e2e.test")
    fill(page, "public_registration_phone_field", "0532 123 45 67")
    submit_btn = by_id(page, "public_registration_submit_button")
    submit_btn.scroll_into_view_if_needed()
    submit_btn.click()

    pending_card = by_id(page, "public_registration_pending_success")
    pending_card.wait_for(timeout=15_000)
    assert "Başvurunuz Alındı" in text_of(pending_card)
    assert stack.sql("SELECT count(*) FROM pending_registrations WHERE email = 'kerem.browser@e2e.test';") == "1"

    invalid_url = f"{st.web_base().rstrip('/')}/join/begonya-sitesi?token=SP-INV-INVALID"
    page.goto(invalid_url, wait_until="domcontentloaded")
    wait_for_app(page)
    by_id(page, "public_registration_submit_button").wait_for(timeout=15_000)
    fill(page, "public_registration_block_field", "B Blok")
    fill(page, "public_registration_unit_no_field", "19")
    fill(page, "public_registration_full_name_field", "Kerem Invalid")
    fill(page, "public_registration_email_field", "kerem.invalid@e2e.test")
    fill(page, "public_registration_phone_field", "0532 123 45 68")
    submit_btn = by_id(page, "public_registration_submit_button")
    submit_btn.scroll_into_view_if_needed()
    submit_btn.click()

    invalid_card = by_id(page, "public_registration_invalid_token")
    invalid_card.wait_for(timeout=15_000)
    assert "Geçersiz" in text_of(invalid_card)
    assert stack.sql("SELECT count(*) FROM pending_registrations WHERE email = 'kerem.invalid@e2e.test';") == "0"

