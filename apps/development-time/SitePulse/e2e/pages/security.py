"""Security and audit page ('Denetim kayıtları' in the profile sheet): filters, pagination, export."""
from __future__ import annotations

import re
from playwright.sync_api import Page, Response

from support.flutter import by_id, by_id_prefix, fill, input_value, text_of, wait_for_frames
from pages.shell import Shell

AUDIT_EVENTS_PATH = "/api/v1/audit/events"
_EVENT_ID = re.compile(r"^audit_event_(\d+)$")


def _is_list_call(response: Response) -> bool:
    return response.request.method == "GET" and AUDIT_EVENTS_PATH in response.url


class SecurityCenter:
    """Audit list of the manager's own site, as the page shows it."""

    def __init__(self, page: Page):
        self.page = page

    def open(self) -> "SecurityCenter":
        """Avatar -> profile sheet -> audit records; waits for the first page of events."""
        Shell(self.page).open_profile()
        with self.page.expect_response(_is_list_call):
            by_id(self.page, "btn_security_center").click()
        by_id(self.page, "security_filter_apply").wait_for(timeout=15_000)
        self.settled()
        return self

    def settled(self) -> "SecurityCenter":
        """Wait until the list stops loading and the frame carrying its rows is painted."""
        by_id(self.page, "security_list_loading").wait_for(state="detached", timeout=15_000)
        wait_for_frames(self.page)
        return self

    # -- what the list shows -------------------------------------------------
    def event_ids(self) -> list[int]:
        """Event ids of the rows on screen, in display order (newest first)."""
        ids = self.page.eval_on_selector_all(
            "[flt-semantics-identifier^='audit_event_']", "els => els.map(e => e.getAttribute('flt-semantics-identifier'))"
        )
        return [int(m.group(1)) for i in ids if (m := _EVENT_ID.match(i))]

    def wait_for_event_count(self, expected: int, timeout_ms: int = 15_000) -> list[int]:
        self.page.wait_for_function(
            """([expected]) => [...document.querySelectorAll("[flt-semantics-identifier^='audit_event_']")]
                .filter(e => /^audit_event_\\d+$/.test(e.getAttribute('flt-semantics-identifier'))).length === expected""",
            arg=[expected],
            timeout=timeout_ms,
        )
        return self.event_ids()

    def filter_label(self, key: str) -> str:
        return text_of(by_id(self.page, f"security_filter_{key}"))

    # -- filters -------------------------------------------------------------
    def choose(self, key: str, option: str) -> "SecurityCenter":
        """Open the period/category/outcome selector and pick `option` (draft only, not applied yet)."""
        by_id(self.page, f"security_filter_{key}").click()
        by_id(self.page, f"security_filter_{key}_option_{option}").click()
        by_id(self.page, f"security_filter_{key}_option_{option}").wait_for(state="detached", timeout=10_000)
        return self

    def type_into(self, key: str, value: str) -> "SecurityCenter":
        fill(self.page, f"security_filter_{key}", value)
        return self

    def typed(self, key: str) -> str:
        return input_value(self.page, f"security_filter_{key}")

    def apply(self) -> Response:
        """Press 'Apply filters'; returns the list response so a test can read the query it sent."""
        with self.page.expect_response(_is_list_call) as call:
            by_id(self.page, "security_filter_apply").click()
        self.settled()
        return call.value

    def clear(self) -> Response:
        with self.page.expect_response(_is_list_call) as call:
            by_id(self.page, "security_filter_clear").click()
        self.settled()
        return call.value

    # -- pagination ------------------------------------------------------------
    def has_more(self) -> bool:
        return by_id(self.page, "security_more").count() > 0

    def load_more(self) -> Response:
        with self.page.expect_response(_is_list_call) as call:
            by_id(self.page, "security_more").click()
        self.settled()
        return call.value

    # -- access-event toggle ---------------------------------------------------
    def toggle_access_events(self) -> Response:
        with self.page.expect_response(_is_list_call) as call:
            by_id(self.page, "security_show_access_events").click()
        self.settled()
        return call.value

    # -- export ------------------------------------------------------------------
    def export(self):
        """Press the export button and return the browser download it starts."""
        with self.page.expect_download(timeout=30_000) as download:
            by_id(self.page, "security_export").click()
        return download.value
