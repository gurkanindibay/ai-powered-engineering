from __future__ import annotations

from decimal import Decimal

from playwright.sync_api import Page

from support.flutter import by_id, scroll_into_view, text_of
from support.money import parse_try


class ResidentHome:
    """Homeowner / resident dashboard (hero balance card)."""

    def __init__(self, page: Page):
        self.page = page

    def wait(self) -> "ResidentHome":
        """Wait until the server has answered, so the home shows its final values.

        The hero card renders at once with a zero balance and no movements, so its
        presence alone proves nothing. The app adds the ``resident_dashboard_ready`` marker
        once the dashboard request has a final answer (data or a refusal).

        It covers the first load only: the marker stays while the unit is fetched again, so
        after an action such as a payment, wait for the expected value instead.
        """
        by_id(self.page, "resident_dashboard_ready").wait_for(state="attached", timeout=20_000)
        by_id(self.page, "hero_balance_amount").wait_for(timeout=20_000)
        return self

    def balance(self) -> Decimal:
        return parse_try(text_of(by_id(self.page, "hero_balance_amount")))

    def balance_label(self) -> str:
        return text_of(by_id(self.page, "hero_balance_label"))

    def overdue_badge_visible(self) -> bool:
        return by_id(self.page, "hero_overdue_badge").count() > 0

    def iban_text(self) -> str:
        return text_of(by_id(self.page, "virtual_iban_text"))

    def copy_iban(self) -> None:
        button = by_id(self.page, "btn_copy_iban")
        button.wait_for(timeout=10_000)
        scroll_into_view(self.page, button)
        button.click()
