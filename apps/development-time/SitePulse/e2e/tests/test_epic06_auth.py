"""EPIC-06 Identity & authentication (GUI_TEST_PLAN.md §3)."""
from decimal import Decimal
import pytest
from playwright.sync_api import expect

from pages import LoginPage, ManagerCockpit, ResidentHome, SaasAdmin, Shell
from support.api import ApiError
from support.flutter import by_id, fill, input_value, nav_tab_count, text_of
from support import stack as st
from support.stack import E2E_GOOGLE_TOKEN_KEY
from support.money import parse_try


@pytest.mark.smoke
@pytest.mark.role_manager
@pytest.mark.covers("SC-06-02-02")
@pytest.mark.covers("SC-06-05-03")
@pytest.mark.gui_id("GUI-06-01")
def test_manager_login_reaches_cockpit(login_page, actors, page):
    actor = actors["manager"]
    login_page.login(actor["email"], actor["password"])
    expect(by_id(page, "btn_open_unified_dues_center")).to_be_visible(timeout=20_000)
    assert nav_tab_count(page) == 4
    assert by_id(page, "btn_cockpit_manage_residents").is_visible()
    assert parse_try(text_of(by_id(page, "cockpit_expected_amount"))) >= Decimal("0")


@pytest.mark.smoke
@pytest.mark.role_homeowner
@pytest.mark.covers("SC-06-02-03")
@pytest.mark.gui_id("GUI-06-02")
def test_homeowner_login_reaches_dashboard(login_page, actors, page):
    actor = actors["homeowner"]
    login_page.login(actor["email"], actor["password"])
    expect(by_id(page, "hero_balance_amount")).to_be_visible(timeout=20_000)
    assert nav_tab_count(page) == 2
    assert by_id(page, "btn_open_unified_dues_center").count() == 0
    assert ResidentHome(page).balance() >= Decimal("0")


@pytest.mark.smoke
@pytest.mark.role_manager
@pytest.mark.covers("SC-06-02-04")
@pytest.mark.gui_id("GUI-06-03")
@pytest.mark.allow_client_errors(401, url=r"/api/v1/auth/login$")  # the wrong password is refused on purpose
def test_wrong_password_shows_error_and_stays_on_login(login_page, actors):
    login_page.login(actors["manager"]["email"], "definitely-wrong-password")
    login_page.error_banner.wait_for(timeout=10_000)
    assert login_page.is_shown()


@pytest.mark.core
@pytest.mark.role_homeowner
@pytest.mark.covers("SC-06-05-01")
@pytest.mark.covers("SC-06-05-02")
@pytest.mark.gui_id("GUI-06-11")
def test_google_sign_in_option_completes_with_the_fake_provider(login_page, page, stack):
    # The seeded homeowner owns a linked Google identity; the fake provider
    # returns the mock token the backend verifies outside production.
    stack.sql(
        "UPDATE users SET google_sub = 'e2e-google-sub', auth_provider = 'GOOGLE', "
        "avatar_url = 'https://lh3.googleusercontent.com/a/e2e-google-user' "
        "WHERE email = 'ahmet.yilmaz@begonya.com';")
    # The backend caches users in memory at boot, so reload after the SQL update.
    stack.restart_backend()
    login_page.open()

    google_option = by_id(page, "btn_google_sign_in")
    expect(google_option).to_be_visible()
    google_option.click()

    page.wait_for_url("**/fake-google.html", timeout=15_000)
    page.locator("#fake-google-account").click()
    ResidentHome(page).wait()
    # The app consumed and cleared the one-shot provider token (a wrong key would
    # leave it behind and only surface later as a dashboard timeout).
    assert page.evaluate(
        "key => window.localStorage.getItem(key)", E2E_GOOGLE_TOKEN_KEY) is None

    Shell(page).open_profile()
    expect(page.get_by_text("Ahmet Yılmaz", exact=False).first).to_be_visible()
    expect(page.get_by_text("ahmet.yilmaz@begonya.com", exact=False).first).to_be_visible()
    by_id(page, "btn_my_permissions").click()
    expect(by_id(page, "permission_group_payments")).to_be_visible()
    expect(page.get_by_text("Aidatı çevrimiçi ödeme", exact=False).first).to_be_visible()


@pytest.mark.smoke
@pytest.mark.role_homeowner
@pytest.mark.covers("SC-06-04-03")
@pytest.mark.gui_id("GUI-06-08")
def test_logout_returns_to_login_screen(login_as, login_page, page):
    login_as("homeowner")
    ResidentHome(page).wait()
    Shell(page).logout()
    page.wait_for_selector('[flt-semantics-identifier="login_submit"]', timeout=10_000)
    assert ResidentHome(page).page.locator('[flt-semantics-identifier="hero_balance_amount"]').count() == 0


@pytest.mark.smoke
@pytest.mark.role_saas
@pytest.mark.covers("SC-06-06-01")
@pytest.mark.gui_id("GUI-06-06")
def test_saas_admin_must_change_bootstrap_password(login_page, page, api, actors, stack):
    stack.sql("UPDATE users SET must_change_password=true WHERE email='admin@sitepulse.io';")
    login_page.login(actors["saas"]["email"], actors["saas"]["password"])
    saas = SaasAdmin(page)
    saas.must_change_password_banner.wait_for(timeout=10_000)

    new_password = "E2E-Changed-Admin-2"
    saas.change_password(actors["saas"]["password"], new_password)
    saas.must_change_password_banner.wait_for(state="detached", timeout=15_000)

    # The backend now accepts only the new password and no longer asks for a change.
    session = api.login(actors["saas"]["email"], new_password)
    assert session.user["must_change_password"] is False
    with pytest.raises(Exception):
        api.login(actors["saas"]["email"], actors["saas"]["password"])


# ---------------------------------------------------------------- P1 (core)

@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.covers("SC-06-02-05")
@pytest.mark.gui_id("GUI-06-05")
def test_clear_login_cache_empties_the_fields(login_page, page):
    fill(page, "login_email", "mehmet.demir@begonya.com")
    fill(page, "login_password", "to-be-cleared")
    by_id(page, "btn_clear_login_cache").click()
    # Flutter web leaves the old text in the DOM input of a field without focus.
    # Focusing a field again makes the app write its current value into the input.
    for field in ("login_email", "login_password"):
        by_id(page, field).first.click()
        page.wait_for_function(
            "id => document.querySelector(`[flt-semantics-identifier=\"${id}\"] input`)?.value === ''",
            arg=field, timeout=10_000)
        assert input_value(page, field) == ""


@pytest.mark.core
@pytest.mark.role_homeowner
@pytest.mark.covers("SC-06-04-02")
@pytest.mark.gui_id("GUI-06-07")
def test_homeowner_changes_password_from_profile_and_logs_in_again(login_as, login_page, page, api, actors):
    homeowner = actors["homeowner"]
    new_password = "E2E-Homeowner-Changed-7"
    login_as("homeowner")
    ResidentHome(page).wait()

    profile = Shell(page).open_profile()
    profile.change_password(homeowner["password"], new_password)
    profile.logout()
    by_id(page, "login_submit").wait_for(timeout=10_000)
    login_page.login(homeowner["email"], new_password)

    ResidentHome(page).wait()
    with pytest.raises(ApiError):
        api.login(homeowner["email"], homeowner["password"])


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.covers("SC-06-04-04")
@pytest.mark.gui_id("GUI-06-08")
def test_profile_logout_and_browser_back_stay_logged_out(login_as, page):
    login_as("manager")
    ManagerCockpit(page).wait()

    Shell(page).open_profile().logout()
    by_id(page, "login_submit").wait_for(timeout=10_000)
    page.go_back()
    by_id(page, "login_submit").wait_for(timeout=10_000)
    assert by_id(page, "btn_open_unified_dues_center").count() == 0


@pytest.mark.core
@pytest.mark.role_homeowner
@pytest.mark.covers("SC-06-01-01")
@pytest.mark.gui_id("GUI-06-09")
def test_homeowner_sees_no_manager_actions_and_api_refuses_them(login_as, page, api, actors):
    login_as("homeowner")
    ResidentHome(page).wait()
    for manager_only in ("btn_open_unified_dues_center", "btn_cockpit_manage_residents", "role_path_manager_cockpit",
                         "btn_open_add_site"):
        assert by_id(page, manager_only).count() == 0, manager_only

    homeowner = api.login(**actors["homeowner"])
    with pytest.raises(ApiError, match="-> 403"):
        api.call("GET", f"/api/v1/site-admin/home-owners?site_id={homeowner.user['site_id']}", homeowner.token)


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.covers("SC-06-04-05")
@pytest.mark.gui_id("GUI-06-10")
def test_manager_switches_between_cockpit_and_own_flat(login_as, page):
    login_as("manager")
    ManagerCockpit(page).wait()
    assert nav_tab_count(page) == 4  # Home, dues, residents, and finance (Profile is the avatar)

    by_id(page, "role_path_my_flat").click()
    by_id(page, "btn_open_unified_dues_center").wait_for(state="detached", timeout=10_000)
    assert nav_tab_count(page) == 2  # Ana Sayfa, Dairem: no 'Aidat Yönetimi' in the owner view

    by_id(page, "role_path_manager_cockpit").click()
    ManagerCockpit(page).wait()
    assert nav_tab_count(page) == 4


@pytest.mark.core
@pytest.mark.role_homeowner
@pytest.mark.covers("SC-06-04-06")
@pytest.mark.gui_id("GUI-06-08")
def test_logout_asks_for_confirmation_and_cancel_keeps_the_session(login_as, page):
    login_as("homeowner")
    ResidentHome(page).wait()
    assert by_id(page, "btn_header_logout").count() == 0  # no one-tap logout in the app bar

    Shell(page).open_profile().logout(confirm=False)
    by_id(page, "btn_confirmation_cancel").wait_for(state="detached", timeout=5_000)
    assert by_id(page, "login_submit").count() == 0
    by_id(page, "btn_logout").wait_for(timeout=5_000)  # still on the profile sheet, still signed in


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.gui_id("GUI-X-07")
def test_each_tab_has_a_url_and_browser_back_returns_to_it(login_as, page):
    login_as("manager")
    ManagerCockpit(page).wait()
    page.wait_for_url("**/manager/home", timeout=10_000)

    Shell(page).nav("residents")
    page.wait_for_url("**/manager/residents", timeout=10_000)
    Shell(page).nav("dues")
    page.wait_for_url("**/manager/dues", timeout=10_000)

    page.go_back()
    page.wait_for_url("**/manager/residents", timeout=10_000)
    by_id(page, "add_resident_btn").wait_for(timeout=15_000)


@pytest.fixture
def dev_routes_enabled(stack):
    """Run the backend with the development routes on, then put the default back."""
    env = stack.backend.extra_env
    try:
        env["SITEPULSE_ENABLE_DEV_ROUTES"] = "true"
        stack.restart_backend()
        yield
    finally:
        env["SITEPULSE_ENABLE_DEV_ROUTES"] = "false"
        stack.restart_backend()


@pytest.mark.core
@pytest.mark.role_manager
@pytest.mark.covers("SC-06-05-08")
def test_dev_quick_login_lists_active_accounts_and_signs_in(
    dev_routes_enabled, actors, page
):
    # Scope: the browser proves the panel lists an active account and signs in. Hiding
    # suspended-site users and rejecting unknown accounts is covered by the API test
    # `dev_quick_login_lists_active_users_and_rejects_unknown_or_suspended_sites`.
    LoginPage(page, st.web_base()).open()
    by_id(page, "btn_toggle_dev_quick_login").click()
    manager_pick = by_id(page, f"dev_quick_login_{actors['manager']['email']}")
    expect(manager_pick).to_be_visible(timeout=15_000)
    manager_pick.click()
    expect(by_id(page, "btn_open_unified_dues_center")).to_be_visible(timeout=20_000)
