"""Security center (audit records): filters, pagination, access-event toggle and export in a real browser.

The audit rows themselves are arranged in SQL (the table is append-only and no UI creates 100+
events); every action under test (filtering, paging, exporting) is driven through the page, and
the rendered rows are compared with what PostgreSQL holds for the manager's site.
"""
from __future__ import annotations

import csv
import time
from urllib.parse import parse_qs, urlparse

import pytest

from pages import ManagerCockpit, SecurityCenter, Shell
from support.flutter import by_id
from support.journey_gui import sign_in_stepped_up

PAGE_SIZE = 100
AUDIT_EVENTS = "/api/v1/audit/events"
BULK = 112  # more than one page of ordinary events (pagination test only)


def _site_and_manager(stack, actors) -> tuple[int, int]:
    row = stack.sql(f"SELECT site_id || ',' || id FROM users WHERE email = '{actors['manager']['email']}';")
    site, manager = row.strip().split(",")
    return int(site), int(manager)


def _arrange_events(stack, site: int, manager: int, bulk: int = 0) -> str:
    """A page and a half of routine events plus a few distinctive ones, all in the manager's site.

    `audit_events` is append-only and survives the per-test reset, so every call tags its distinctive
    rows with a fresh run number (used as actor id) that earlier rows lack. Resource types are real table
    names, because the record-type picker only offers types it can name.
    Returns that run number.
    """
    run = str(int(time.time() * 1000) % 10**9 + 10**9)
    insert = (
        "INSERT INTO audit_events(request_id, actor_kind, actor_id, site_id, action, resource_type, outcome, "
        "occurred_at, changes) "
    )
    if bulk:
        stack.sql(
            insert
            + f"SELECT 'e2e-bulk-' || n, 'USER', '{manager}', {site}, 'DUES_PERIOD_REVIEWED', 'dues_period', "
            f"'SUCCESS', now() - (n || ' minutes')::interval, '{{}}'::jsonb FROM generate_series(1, {bulk}) n;"
        )
        # A period operation can also produce a generic table-trigger event.
        # Include a lone trigger event as well, so the paging oracle exercises
        # the same-request deduplication boundary.
        stack.sql(
            insert
            + f"VALUES ('e2e-paired-{run}', 'USER', '{manager}', {site}, 'DUES_PERIOD_REVIEWED', 'dues_period', 'SUCCESS', now(), '{{}}'::jsonb),"
            f"('e2e-paired-{run}', 'USER', '{manager}', {site}, 'dues_periods.UPDATE', 'dues_periods', 'SUCCESS', now(), '{{}}'::jsonb),"
            f"('e2e-lone-{run}', 'USER', '{manager}', {site}, 'dues_periods.UPDATE', 'dues_periods', 'SUCCESS', now(), '{{}}'::jsonb);"
        )
    stack.sql(
        insert
        + f"VALUES ('e2e-denied-1-{run}', 'USER', '{run}-a', {site}, 'PAYMENT_REVERSED', 'payment_receipts', 'DENIED', now() - interval '2 minutes', '{{}}'::jsonb),"
        f"('e2e-denied-2-{run}', 'USER', '{run}-a', {site}, 'PAYMENT_REVERSED', 'payment_receipts', 'DENIED', now() - interval '3 minutes', '{{}}'::jsonb),"
        f"('e2e-failure-1-{run}', 'USER', '{run}-b', {site}, 'BANK_STATEMENT_IMPORTED', 'bank_accounts', 'FAILURE', now() - interval '4 minutes', '{{}}'::jsonb),"
        f"('e2e-old-1-{run}', 'USER', '{run}-b', {site}, 'LEDGER_ADJUSTED', 'dues_liabilities', 'SUCCESS', now() - interval '40 days', '{{}}'::jsonb);"
    )
    return run


def _db_ids(stack, site: int, where: str = "TRUE", include_access: bool = False) -> list[int]:
    access = "" if include_access else "AND e.action NOT IN ('AUDIT_LOG_READ','AUDIT_LOG_EXPORTED')"
    # Keep in sync with backend/src/audit_filter.rs::ONE_ROW_PER_ACTION_SQL.
    dedup = (
        "AND NOT (e.action = 'dues_periods.UPDATE' AND EXISTS ("
        "SELECT 1 FROM audit_events x "
        "WHERE x.request_id = e.request_id "
        "AND x.site_id IS NOT DISTINCT FROM e.site_id "
        "AND starts_with(x.action, 'DUES_PERIOD_')"
        "))"
    )
    out = stack.sql(
        f"SELECT e.event_id FROM audit_events e WHERE e.site_id = {site} {access} {dedup} AND ({where}) ORDER BY e.event_id DESC;"
    )
    return [int(x) for x in out.split("\n") if x.strip()]


def _query(response) -> dict[str, str]:
    return {k: v[0] for k, v in parse_qs(urlparse(response.url).query).items()}


def _open_center(login_as, page, stack, actors, bulk: int = 0, api=None):
    """Sign the manager in (with a fresh password check when `api` is given) and open the audit page."""
    site, manager = _site_and_manager(stack, actors)
    run = _arrange_events(stack, site, manager, bulk)
    if api is None:
        login_as("manager")
    else:
        sign_in_stepped_up(page, api, actors["manager"]["email"], actors["manager"]["password"])
    ManagerCockpit(page).wait()
    return SecurityCenter(page).open(), site, run


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.area_auth
@pytest.mark.covers("SC-06-08-04")
@pytest.mark.covers("SC-06-08-10")
def test_audit_list_pages_through_the_sites_events(login_as, page, stack, actors):
    center, site, run = _open_center(login_as, page, stack, actors, bulk=BULK)
    expected = _db_ids(stack, site)
    assert len(expected) > PAGE_SIZE
    paired = stack.sql(
        f"SELECT event_id || ',' || action FROM audit_events WHERE site_id = {site} "
        f"AND request_id = 'e2e-paired-{run}' ORDER BY event_id;"
    ).splitlines()
    assert len(paired) == 2
    paired_ids = {action: int(event_id) for event_id, action in (row.split(",") for row in paired)}
    lone_id = int(stack.sql(
        f"SELECT event_id FROM audit_events WHERE site_id = {site} AND request_id = 'e2e-lone-{run}';"
    ))
    assert paired_ids["DUES_PERIOD_REVIEWED"] in expected
    assert paired_ids["dues_periods.UPDATE"] not in expected
    assert lone_id in expected

    assert center.event_ids() == expected[:PAGE_SIZE], "the first page is the newest 100 events of the site"
    assert center.has_more()

    response = center.load_more()
    assert _query(response)["before"] == str(expected[PAGE_SIZE - 1]), "the cursor is the last row shown"
    while center.has_more():
        center.load_more()
    shown = center.event_ids()
    assert shown == expected, "every page is appended in order until a short page ends the list"


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.area_auth
@pytest.mark.covers("SC-06-08-08")
@pytest.mark.covers("SC-06-08-10")
def test_audit_outcome_category_actor_and_resource_filters_narrow_the_list(login_as, page, stack, actors):
    center, site, run = _open_center(login_as, page, stack, actors)
    everything = _db_ids(stack, site)

    center.choose("outcome", "DENIED")
    assert center.filter_label("outcome").endswith("Reddedildi")
    assert _query(center.apply())["outcome"] == "DENIED"
    denied = _db_ids(stack, site, "outcome = 'DENIED'")
    assert len(denied) >= 2
    # Rows of earlier tests survive the reset, so a filter can match more than one page: the list shows
    # the newest PAGE_SIZE of the oracle (ids are ordered newest first on both sides).
    assert center.wait_for_event_count(min(len(denied), PAGE_SIZE)) == denied[:PAGE_SIZE]
    center.clear()
    assert center.filter_label("outcome").endswith("Tümü")
    assert center.wait_for_event_count(min(len(everything), PAGE_SIZE)) == everything[:PAGE_SIZE]

    center.choose("category", "PAYMENT")
    assert _query(center.apply())["action_category"] == "PAYMENT"
    # Same predicate as the backend category filter (`PAYMENT_%` or `PAYMENT.%`), first page only.
    payment = _db_ids(stack, site, "action LIKE 'PAYMENT\\_%' OR action LIKE 'PAYMENT.%'")
    assert len(payment) >= 2
    assert center.wait_for_event_count(min(len(payment), PAGE_SIZE)) == payment[:PAGE_SIZE]
    center.clear()

    center.choose("actor", f"{run}-b")
    assert _query(center.apply())["actor"] == f"{run}-b"
    by_actor = _db_ids(stack, site, f"actor_id = '{run}-b'")
    assert len(by_actor) == 2, "the failure and the old event belong to this actor"
    assert center.wait_for_event_count(2) == by_actor
    center.clear()
    assert center.filter_label("actor").endswith("Tümü"), "clearing resets the pickers"

    center.choose("resource_type", "bank_accounts")
    assert _query(center.apply())["resource_type"] == "bank_accounts"
    bank = _db_ids(stack, site, "resource_type = 'bank_accounts'")
    assert bank and center.wait_for_event_count(min(len(bank), PAGE_SIZE)) == bank[:PAGE_SIZE]
    center.clear()

    # Filters combine: the same actor narrowed by an outcome that actor never had shows the empty state.
    center.choose("actor", f"{run}-a")
    center.choose("outcome", "FAILURE")
    center.apply()
    assert center.wait_for_event_count(0) == []
    center.clear()


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.area_auth
@pytest.mark.covers("SC-06-08-08")
@pytest.mark.covers("SC-06-08-10")
def test_audit_period_filter_bounds_the_window(login_as, page, stack, actors):
    center, site, run = _open_center(login_as, page, stack, actors)
    both = _db_ids(stack, site, f"actor_id = '{run}-b'")
    assert len(both) == 2
    in_week = _db_ids(stack, site, f"actor_id = '{run}-b' AND occurred_at >= now() - interval '7 days'")
    assert len(in_week) == 1

    center.choose("actor", f"{run}-b")
    center.choose("period", "Last 7 days")
    query = _query(center.apply())
    assert {"from", "to"} <= set(query), "a period always sends both ends of the range"
    assert center.wait_for_event_count(1) == in_week

    center.choose("period", "Last 90 days")
    center.apply()
    assert sorted(center.wait_for_event_count(2)) == sorted(both), "the 40 day old event is inside 90 days"

    center.clear()
    assert center.filter_label("period").endswith("Tüm zamanlar")
    assert center.filter_label("actor").endswith("Tümü")


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.area_auth
@pytest.mark.covers("SC-06-08-07")
def test_audit_access_events_are_hidden_until_toggled(login_as, page, stack, actors):
    center, site, _ = _open_center(login_as, page, stack, actors)
    hidden = _db_ids(stack, site, "action IN ('AUDIT_LOG_READ','AUDIT_LOG_EXPORTED')", include_access=True)
    assert hidden, "opening the page records an access event"
    assert not set(hidden) & set(center.event_ids())

    center.choose("category", "AUDIT")
    center.apply()
    assert center.event_ids() == [], "access events stay out of an AUDIT category list while the switch is off"
    assert by_id(page, "security_list_loading").count() == 0

    assert _query(center.toggle_access_events())["include_access_events"] == "true"
    # The toggle's own list read records one more access event after its query ran, so the rows on
    # screen are every stored access event up to the newest one that existed before that read.
    shown = center.event_ids()
    stored = _db_ids(stack, site, "action LIKE 'AUDIT\\_%'", include_access=True)
    assert shown and shown[0] >= max(hidden), "the access events recorded before the toggle are listed"
    assert shown == [i for i in stored if i <= shown[0]][: len(shown)]


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.area_auth
@pytest.mark.covers("SC-06-08-03")
def test_audit_list_shows_error_state_and_recovers_on_retry(login_as, page, stack, actors):
    site, _ = _site_and_manager(stack, actors)
    login_as("manager")
    ManagerCockpit(page).wait()
    Shell(page).open_profile()

    # The browser is told the request failed (a dropped connection), so the failure stays client
    # side and the backend answers no unexpected 4xx/5xx.
    failing = {"on": True}

    def drop(route):
        route.abort("failed") if failing["on"] else route.continue_()

    page.route("**/api/v1/audit/events*", drop)
    by_id(page, "btn_security_center").click()
    by_id(page, "security_list_error").wait_for(timeout=15_000)
    assert by_id(page, "security_list_loading").count() == 0
    assert by_id(page, "security_filter_apply").count() == 1, "the filters stay usable beside the error"

    failing["on"] = False
    with page.expect_response(lambda r: AUDIT_EVENTS in r.url and r.ok):
        by_id(page, "security_list_error").get_by_role("button").first.click()
    center = SecurityCenter(page).settled()
    by_id(page, "security_list_error").wait_for(state="detached", timeout=10_000)
    assert center.event_ids() == _db_ids(stack, site)[:PAGE_SIZE]


@pytest.mark.role_manager
@pytest.mark.core
@pytest.mark.area_auth
@pytest.mark.covers("SC-06-08-11")
def test_audit_export_downloads_csv_of_the_active_filter(login_as, page, stack, actors, api):
    # Exporting needs a fresh password check (AuditLogExport is step-up gated), so the session is
    # stepped up before the page opens and the export is accepted at the first request.
    center, site, run = _open_center(login_as, page, stack, actors, api=api)

    center.choose("actor", f"{run}-a")
    center.apply()
    assert center.wait_for_event_count(2)

    download = center.export()
    assert download.suggested_filename.endswith(".csv")
    with open(download.path(), encoding="utf-8") as handle:
        rows = list(csv.DictReader(handle))
    expected = _db_ids(stack, site, f"actor_id = '{run}-a'", include_access=True)
    assert {int(r["event_id"]) for r in rows} == set(expected), "the file holds the filtered rows only"
    assert {r["outcome"] for r in rows} == {"DENIED"}

    done = by_id(page, "security_export_done")
    done.wait_for(timeout=20_000)
    assert by_id(page, "security_export_loading").count() == 0
    assert by_id(page, "security_export_error").count() == 0
    # The export is itself audited, with the filter that produced it.
    recorded = stack.sql(
        f"SELECT changes->'filters'->>'actor' FROM audit_events WHERE site_id = {site} "
        "AND action = 'AUDIT_LOG_EXPORTED' ORDER BY event_id DESC LIMIT 1;"
    ).strip()
    assert recorded == f"{run}-a"
