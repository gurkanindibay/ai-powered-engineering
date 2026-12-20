"""#1365: UI-triggered flows for the block/unit form, account links, closed-period corrections and management terms."""
from __future__ import annotations

from datetime import date, timedelta

import pytest

from pages import LoginPage, ResidentsTab
from pages.governance import AccountLinkPage, ClosedPeriodPage, ManagementTermsPage
from support import stack as st
from support.flutter import by_id, fill
from support.journey_gui import journey_site, resident_email, open_dues_segment, sign_in_manager, sign_in_stepped_up
from support.professionals import activate, invite, manager_session, plant_token


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.covers("SC-12-11-01")
def test_manager_previews_and_creates_a_block_with_units_and_tariff(
    request, api, actors, stack, page, login_page,
):
    with journey_site(request, api, actors, stack, "F0") as fixture:
        site = int(fixture.site_id)
        sign_in_manager(page, login_page, fixture)
        form = ResidentsTab(page).open().start_add_block()
        form.fill("B Blok", start_unit=3, unit_count=4, total_floors=6,
                  house_type="Flat", monthly_dues="1.250,00")

        # The preview follows the typed range before anything is saved.
        assert form.preview_text() == "B-03 … B-06 • 4 daire"
        assert stack.sql(f"SELECT count(*) FROM blocks WHERE site_id = {site};") == "0"

        form.save()

        by_id(page, "block_form_name").wait_for(state="detached", timeout=15_000)
        assert stack.sql(
            f"SELECT block_name || ':' || total_floors FROM blocks WHERE site_id = {site};"
        ) == "B Blok:6"
        assert stack.sql(
            "SELECT string_agg(unit_number::text, ',' ORDER BY unit_number) FROM units "
            f"WHERE site_id = {site};"
        ) == "3,4,5,6"
        assert stack.sql(
            "SELECT count(*) || ':' || min(h.dues_amount) FROM units u JOIN house_types h ON h.id = u.house_type_id "
            f"WHERE u.site_id = {site} AND h.type_name = 'Flat';"
        ) == "4:1250.00"


# -- AccountLinkScreen (STORY-06-07) -------------------------------------------------------------

LINK_EMAIL = "e2e.link.auditor@example.com"
FIRST_PASSWORD = "First-Link-Pass-2026"
NEW_PASSWORD = "Second-Link-Pass-2026"


def _invite_auditor(api, actors):
    manager = manager_session(api, actors["manager"]["email"], actors["manager"]["password"])
    invite(api, manager, LINK_EMAIL, "AUDITOR")
    return manager


def _link_state(stack, purpose: str) -> str:
    return stack.sql(
        "SELECT count(*) FILTER (WHERE used_at IS NOT NULL) || '/' || count(*) FROM account_activations "
        f"WHERE purpose = '{purpose}' AND user_id = (SELECT id FROM users WHERE lower(email) = lower('{LINK_EMAIL}'));"
    )


@pytest.mark.role_auditor
@pytest.mark.core
@pytest.mark.covers("SC-06-07-01")
def test_invited_person_activates_the_account_through_the_emailed_link(
    api, actors, stack, page,
):
    _invite_auditor(api, actors)
    token = plant_token(stack, LINK_EMAIL, "ACTIVATE")
    assert _link_state(stack, "ACTIVATE") == "0/1"
    hash_before = stack.sql(f"SELECT coalesce(password_hash, '') FROM users WHERE lower(email) = lower('{LINK_EMAIL}');")

    link = AccountLinkPage(page).open(st.web_base(), "/activate", token)
    # A password that is too short or does not repeat is stopped by the form itself.
    link.set_password("short")
    by_id(page, "account_link_done").wait_for(state="detached", timeout=3_000)
    link.set_password(FIRST_PASSWORD, repeat=FIRST_PASSWORD + "x")
    by_id(page, "account_link_done").wait_for(state="detached", timeout=3_000)
    assert _link_state(stack, "ACTIVATE") == "0/1"

    link.set_password(FIRST_PASSWORD)
    assert "Şifreniz kaydedildi" in link.wait_done()

    assert stack.wait_sql(
        f"SELECT count(*) FROM account_activations WHERE purpose = 'ACTIVATE' AND used_at IS NOT NULL "
        f"AND user_id = (SELECT id FROM users WHERE lower(email) = lower('{LINK_EMAIL}'));", "1") == "1"
    assert stack.sql(
        f"SELECT password_hash <> '{hash_before}' FROM users WHERE lower(email) = lower('{LINK_EMAIL}');"
    ) == "t"

    # The link leads to the sign-in page, where the new password works.
    link.go_to_login()
    by_id(page, "login_submit").wait_for(timeout=15_000)
    LoginPage(page, st.web_base()).login(LINK_EMAIL, FIRST_PASSWORD)
    by_id(page, "login_submit").wait_for(state="detached", timeout=20_000)


@pytest.mark.role_auditor
@pytest.mark.core
@pytest.mark.covers("SC-06-07-01")
def test_person_resets_a_forgotten_password_through_the_emailed_link(
    api, actors, stack, page,
):
    _invite_auditor(api, actors)
    activate(api, stack, LINK_EMAIL, FIRST_PASSWORD)
    api.call("POST", "/api/v1/auth/forgot-password", body={"email": LINK_EMAIL})
    assert stack.wait_sql(
        "SELECT count(*) FROM account_activations WHERE purpose = 'PASSWORD_RESET' AND used_at IS NULL "
        f"AND user_id = (SELECT id FROM users WHERE lower(email) = lower('{LINK_EMAIL}'));", "1") == "1"
    token = plant_token(stack, LINK_EMAIL, "PASSWORD_RESET")

    link = AccountLinkPage(page).open(st.web_base(), "/reset-password", token)
    link.set_password(NEW_PASSWORD)
    link.wait_done()

    assert _link_state(stack, "PASSWORD_RESET") == "1/1"
    assert api.login(LINK_EMAIL, NEW_PASSWORD).token


@pytest.mark.core
@pytest.mark.covers("SC-06-07-01")
def test_a_link_without_a_token_says_so_and_returns_to_sign_in(stack, page):
    link = AccountLinkPage(page).open(st.web_base(), "/activate", "")
    assert "Bağlantı eksik" in link.wait_failed()
    by_id(page, "account_link_password").wait_for(state="detached", timeout=3_000)
    page.get_by_role("button", name="Giriş ekranına git").click()
    by_id(page, "login_submit").wait_for(timeout=15_000)


# -- ClosedPeriodPage correction path (STORY-07-11) ----------------------------------------------

@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.covers("SC-07-11-16")
def test_manager_requests_a_credit_note_from_the_closed_month_correction_paths(
    request, api, actors, stack, page, login_page,
):
    with journey_site(request, api, actors, stack, "F7") as fixture:
        site = int(fixture.site_id)
        period_id = stack.sql(
            f"SELECT id FROM dues_periods WHERE site_id = {site} AND period_name = 'Eylül 2026';"
        )
        due_id, principal = stack.sql(
            "SELECT l.id || '|' || l.principal_amount FROM dues_liabilities l JOIN units u ON u.id = l.unit_id "
            f"WHERE u.site_id = {site} AND l.period = 'Eylül 2026' AND l.status <> 'PAID' "
            "AND l.paid_amount = 0 ORDER BY l.id LIMIT 1;"
        ).split("|")
        assert stack.sql(f"SELECT count(*) FROM accrual_corrections WHERE site_id = {site};") == "0"
        sign_in_manager(page, login_page, fixture)
        open_dues_segment(page, 0).open_periods()

        closed = ClosedPeriodPage(page).open(period_id)
        closed.open_correction_paths()
        closed.choose_path("CR-1")

        by_id(page, "btn_submit_correction").wait_for(timeout=15_000)
        fill(page, "correction_due_id_field", due_id)
        fill(page, "correction_amount_field", "100,00")
        fill(page, "correction_reason_field", "Wrong tariff applied in the closed month")
        by_id(page, "btn_submit_correction").click()

        by_id(page, "btn_submit_correction").wait_for(state="detached", timeout=15_000)
        row = stack.wait_sql(
            "SELECT status || '|' || kind || '|' || amount || '|' || due_id FROM accrual_corrections "
            f"WHERE site_id = {site};",
            f"PENDING|CREDIT_NOTE|100.00|{due_id}",
        )
        assert row == f"PENDING|CREDIT_NOTE|100.00|{due_id}"
        # A request changes nothing until it is approved: the liability keeps its principal.
        assert stack.sql(f"SELECT principal_amount FROM dues_liabilities WHERE id = {due_id};") == principal


# -- ManagementTermsPage (STORY-11-12) -------------------------------------------------------------

DECISION_DATE = "2026-03-01"


def _record_decision(api, manager, title: str) -> str:
    decision = api.call("POST", "/api/v1/assembly/decisions", manager.token, body={
        "decided_on": DECISION_DATE, "title": title, "text": title,
    })
    return str(decision["id"])


def _user_id(stack, email: str) -> str:
    return stack.sql(f"SELECT id FROM users WHERE lower(email) = lower('{email}');")


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.covers("SC-11-12-27")
@pytest.mark.allow_client_errors(404, url=r"/api/v1/site-admin/home-owners\?site_id=1$")  # #1406: seeded session, the app asks for default site 1 before it attaches the signed-in manager's own site
def test_manager_sets_term_length_and_assembly_schedule_and_elects_an_auditor(
    request, api, actors, stack, page,
):
    with journey_site(request, api, actors, stack, "F5") as fixture:
        site = int(fixture.site_id)
        manager = manager_session(api, fixture.manager_email, fixture.manager_password)
        invite(api, manager, LINK_EMAIL, "AUDITOR")
        activate(api, stack, LINK_EMAIL, FIRST_PASSWORD)
        auditor_id = _user_id(stack, LINK_EMAIL)
        stack.restart_backend()  # the election options come from the backend's loaded users
        manager = manager_session(api, fixture.manager_email, fixture.manager_password)
        decision_id = _record_decision(api, manager, "E2E election decision")
        sign_in_stepped_up(page, api, fixture.manager_email, fixture.manager_password)

        terms = ManagementTermsPage(page).open()
        terms.set_term_years(2)
        assert stack.wait_sql(f"SELECT management_term_years FROM sites WHERE id = {site};", "2") == "2"

        terms.plan_assembly_month(3, "Article 12 of the management plan")
        assert stack.wait_sql(
            f"SELECT assembly_plan_month || ':' || assembly_plan_article FROM sites WHERE id = {site};",
            "3:Article 12 of the management plan",
        ) == "3:Article 12 of the management plan"

        terms.pick_decision(decision_id)
        terms.add_auditor(auditor_id)
        terms.save_election()
        assert stack.wait_sql(
            "SELECT count(*) FROM management_terms "
            f"WHERE site_id = {site} AND user_id = {auditor_id} AND role = 'AUDITOR' "
            f"AND starts_on = DATE '{DECISION_DATE}' AND ends_before IS NULL;",
            "1",
        ) == "1"
        # The page reloads and lists the new term.
        page.get_by_text("Deniz Kaya", exact=False).first.wait_for(timeout=10_000)


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.covers("SC-11-12-28")
@pytest.mark.allow_client_errors(404, url=r"/api/v1/site-admin/home-owners\?site_id=1$")  # #1406: seeded session, the app asks for default site 1 before it attaches the signed-in manager's own site
def test_manager_elects_a_successor_with_a_seven_day_overlap(
    request, api, actors, stack, page,
):
    with journey_site(request, api, actors, stack, "F5") as fixture:
        site = int(fixture.site_id)
        manager = manager_session(api, fixture.manager_email, fixture.manager_password)
        invite(api, manager, LINK_EMAIL, "ACCOUNTANT", full_name="Selin Arslan")
        activate(api, stack, LINK_EMAIL, FIRST_PASSWORD)
        successor_id = _user_id(stack, LINK_EMAIL)
        stack.restart_backend()
        manager = manager_session(api, fixture.manager_email, fixture.manager_password)
        decision_id = _record_decision(api, manager, "E2E successor election")
        outgoing_id = _user_id(stack, fixture.manager_email)
        sign_in_stepped_up(page, api, fixture.manager_email, fixture.manager_password)

        terms = ManagementTermsPage(page).open()
        terms.pick_decision(decision_id)
        terms.add_manager(successor_id)
        terms.choose_handover_days(7)
        terms.save_election()

        assert stack.wait_sql(
            "SELECT count(*) FROM management_terms "
            f"WHERE site_id = {site} AND user_id = {successor_id} AND role = 'SITE_MANAGER' AND ends_before IS NULL;",
            "1",
        ) == "1"
        overlap_end = stack.sql(
            f"SELECT ends_before FROM management_terms WHERE site_id = {site} AND user_id = {outgoing_id} "
            "AND role = 'SITE_MANAGER' AND ends_before IS NOT NULL ORDER BY starts_on DESC LIMIT 1;"
        )
        site_today = api.call("GET", "/api/v1/management-terms", manager.token)["site_today"]
        # The outgoing manager's term ends 7 days after the later of the decision date and today.
        expected_end = (
            date.fromisoformat(max(DECISION_DATE, site_today)) + timedelta(days=7)
        ).isoformat()
        assert overlap_end == expected_end


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.covers("SC-11-12-29")
@pytest.mark.allow_client_errors(404, url=r"/api/v1/site-admin/home-owners\?site_id=1$")  # #1406: seeded session, the app asks for default site 1 before it attaches the signed-in manager's own site
def test_incoming_manager_completes_the_handover_and_ends_the_overlap(
    request, api, actors, stack, page,
):
    with journey_site(request, api, actors, stack, "F5") as fixture:
        site = int(fixture.site_id)
        manager = manager_session(api, fixture.manager_email, fixture.manager_password)
        successor_email = resident_email(stack, fixture, "Ahmet Yılmaz")
        successor_id = _user_id(stack, successor_email)
        # The elected successor is a resident of the site who now holds the manager role.
        stack.sql(f"UPDATE users SET role = 'SITE_MANAGER' WHERE id = {successor_id};")
        stack.restart_backend()
        manager = manager_session(api, fixture.manager_email, fixture.manager_password)
        decision_id = _record_decision(api, manager, "E2E successor election")
        api.call("POST", "/api/v1/management-terms/elections", manager.token, body={
            "decision_id": int(decision_id), "manager_user_ids": [successor_id], "handover_days": 7,
        })
        overlap_end = stack.sql(
            f"SELECT max(ends_before) FROM management_terms WHERE site_id = {site} AND role = 'SITE_MANAGER' "
            "AND ends_before IS NOT NULL;"
        )
        overlap_open = (
            f"SELECT count(*) FROM management_terms WHERE site_id = {site} AND role = 'SITE_MANAGER' "
            f"AND ends_before = DATE '{overlap_end}';"
        )
        assert overlap_end and int(stack.sql(overlap_open)) >= 1

        sign_in_stepped_up(page, api, successor_email, fixture.manager_password)
        terms = ManagementTermsPage(page).open()
        terms.complete_handover()

        by_id(page, "complete_handover_button").wait_for(state="detached", timeout=15_000)
        assert stack.sql(overlap_open) == "0"
        assert stack.sql(
            f"SELECT count(*) FROM management_terms WHERE site_id = {site} AND user_id = {successor_id} "
            "AND role = 'SITE_MANAGER' AND ends_before IS NULL;"
        ) == "1"
