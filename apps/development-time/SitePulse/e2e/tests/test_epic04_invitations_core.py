"""EPIC-04 invitations: P1 scenarios (unit invite links, rejection, first login of an approved resident)."""
import re

import pytest

from pages import ManagerCockpit, ResidentHome, Shell
from support.flutter import by_id, fill, text_of, wait_for_clipboard
from support.stack import web_base



def _open_unit_invite(page) -> tuple[str, str]:
    by_id(page, "resident_action_invite").click()
    by_id(page, "invite_link_text").wait_for(timeout=10_000)
    return text_of(by_id(page, "invite_link_text")), text_of(by_id(page, "invite_security_notice"))


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.gui_id("GUI-04-01")
@pytest.mark.covers("SC-04-01-01")
@pytest.mark.covers("SC-04-02-01")
def test_manager_shares_a_site_invite_link(login_as, page):
    login_as("manager")
    ManagerCockpit(page).wait()
    by_id(page, "btn_invite_resident_link").wait_for(timeout=10_000)
    assert by_id(page, "btn_invite_resident_link").count() == 1
    by_id(page, "btn_invite_resident_link").click()
    by_id(page, "invite_link_text").wait_for(timeout=10_000)
    invite_link = text_of(by_id(page, "invite_link_text"))
    assert re.fullmatch(rf"{re.escape(web_base())}/#/join/[^/?]+\?token=SP-INV-[A-Za-z0-9]+", invite_link), invite_link


@pytest.mark.core
@pytest.mark.role_homeowner
@pytest.mark.gui_id("GUI-04-06")
@pytest.mark.covers("SC-04-07-01")
def test_unit_invite_link_is_shown_and_copied(login_as, page, browser_name):
    login_as("homeowner")
    ResidentHome(page).wait()
    link, _ = _open_unit_invite(page)
    assert re.fullmatch(rf"{re.escape(web_base())}/#/join/[^/?]+/units/[^/?]+\?token=SP-HANE-[A-Za-z0-9]+", link), link

    by_id(page, "btn_copy_invite_link").click()
    if browser_name == "chromium":
        assert wait_for_clipboard(page, link) == link


@pytest.mark.core
@pytest.mark.role_homeowner
@pytest.mark.gui_id("GUI-04-06")
@pytest.mark.covers("SC-04-07-01")
def test_unit_invite_link_targets_the_right_site_and_unit(login_as, page, stack):
    login_as("homeowner")
    ResidentHome(page).wait()
    link, notice = _open_unit_invite(page)
    a14 = stack.sql("SELECT u.id FROM units u JOIN blocks b ON b.id = u.block_id "
                    "WHERE b.block_name = 'A Blok' AND u.unit_number = 14;")

    assert f"/join/begonya-sitesi/units/{a14}?token=" in link, link
    assert "A Blok D:14" in notice, notice
    token = link.rsplit("token=", 1)[1]
    # Only the SHA-256 digest of the token is persisted (see auth::token_digest).
    assert stack.sql("SELECT count(*) FROM invitation_tokens "
                     f"WHERE token = encode(sha256('{token}'::bytea), 'hex');") == "1"


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.gui_id("GUI-04-04")
@pytest.mark.covers("SC-04-06-01")
def test_rejected_registration_leaves_the_queue(login_as, page, api, stack, registration_flats):
    request = api.submit_registration("begonya-sitesi", "Kerem Yılmaz", "kerem.yilmaz@e2e.test", "B Blok", 18)
    login_as("manager")
    ManagerCockpit(page).wait()
    reject_btn = by_id(page, f"btn_reject_{request['request_id']}")
    reject_btn.click(timeout=5_000)
    # The optional reason is skipped: confirm straight away.
    by_id(page, f"reject_reason_confirm_{request['request_id']}").click(timeout=5_000)
    reject_btn.wait_for(state="detached", timeout=10_000)
    assert stack.sql(f"SELECT status FROM pending_registrations WHERE request_id = '{request['request_id']}';") \
        == "REJECTED"
    assert stack.sql("SELECT count(*) FROM pending_registrations "
                     f"WHERE request_id = '{request['request_id']}' AND rejection_reason IS NULL;") == "1"


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.gui_id("GUI-04-04")
@pytest.mark.covers("SC-04-06-02")
def test_rejection_reason_is_persisted(login_as, page, api, stack, registration_flats):
    request = api.submit_registration("begonya-sitesi", "Kerem Yılmaz", "kerem.yilmaz@e2e.test", "B Blok", 18)
    login_as("manager")
    ManagerCockpit(page).wait()
    reject_btn = by_id(page, f"btn_reject_{request['request_id']}")
    reject_btn.click(timeout=5_000)
    fill(page, f"reject_reason_input_{request['request_id']}", "Unit is not part of this site")
    # The confirm page hides the cockpit, so the button can detach before the write lands.
    with page.expect_response(
        lambda r: r.url.endswith(f"/api/v1/registration/reject/{request['request_id']}")
        and r.request.method == "POST",
        timeout=15_000,
    ) as rejection:
        by_id(page, f"reject_reason_confirm_{request['request_id']}").click(timeout=5_000)
    assert rejection.value.ok
    reject_btn.wait_for(state="detached", timeout=10_000)
    assert stack.sql("SELECT status || '|' || rejection_reason FROM pending_registrations "
                     f"WHERE request_id = '{request['request_id']}';") == "REJECTED|Unit is not part of this site"


@pytest.mark.core
@pytest.mark.role_homeowner
@pytest.mark.gui_id("GUI-04-05")
@pytest.mark.covers("SC-04-05-02")
def test_approved_resident_first_login(login_as, page, api, registration_flats):
    request = api.submit_registration("begonya-sitesi", "Kerem Yılmaz", "kerem.yilmaz@e2e.test", "B Blok", 18)
    login_as("manager")
    password = ManagerCockpit(page).wait().approve(request["request_id"])
    assert api.login("kerem.yilmaz@e2e.test", password).user["must_change_password"] is True


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.gui_id("GUI-04-02")
@pytest.mark.covers("SC-04-04-03")
def test_returning_to_the_home_tab_reloads_the_queue(login_as, page, api, registration_flats):
    login_as("manager")
    cockpit = ManagerCockpit(page).wait()
    Shell(page).nav("dues")
    by_id(page, "btn_open_unified_dues_center").wait_for(state="detached", timeout=10_000)
    request = api.submit_registration("begonya-sitesi", "Kerem Yılmaz", "kerem.yilmaz@e2e.test", "B Blok", 18)

    Shell(page).nav("home")

    cockpit.pending_card(request["request_id"]).wait_for(timeout=10_000)
    assert cockpit.pending_count() == 1
