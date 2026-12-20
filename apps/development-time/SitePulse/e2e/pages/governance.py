"""Page objects for the governance, account-link and closed-period screens (#1365)."""
from __future__ import annotations

from playwright.sync_api import Page

from support.flutter import by_id, fill, text_of


class ManagementTermsPage:
    """'Yönetim dönemleri': term length, assembly schedule, election and handover."""

    def __init__(self, page: Page):
        self.page = page

    def open(self) -> "ManagementTermsPage":
        by_id(self.page, "management_terms_open").click()
        by_id(self.page, "management_term_years_1").wait_for(timeout=15_000)
        return self

    def set_term_years(self, years: int) -> None:
        by_id(self.page, f"management_term_years_{years}").click()

    def plan_assembly_month(self, month: int, article: str) -> None:
        by_id(self.page, "assembly_plan_month").click()
        by_id(self.page, f"assembly_plan_month_{month}").click()
        fill(self.page, "assembly_plan_article", article)
        by_id(self.page, "assembly_schedule_save").click()

    def pick_decision(self, decision_id: str | int) -> None:
        by_id(self.page, "election_decision").click()
        by_id(self.page, f"election_decision_{decision_id}").click()

    def add_manager(self, user_id: str | int) -> None:
        by_id(self.page, "election_add_manager").click()
        by_id(self.page, f"election_candidate_{user_id}").click()

    def add_auditor(self, user_id: str | int) -> None:
        by_id(self.page, "election_add_auditor").click()
        by_id(self.page, f"election_candidate_{user_id}").click()

    def choose_handover_days(self, days: int) -> None:
        by_id(self.page, f"election_handover_days_{days}").click()

    def save_election(self) -> None:
        by_id(self.page, "election_save").click()

    def complete_handover(self) -> None:
        by_id(self.page, "complete_handover_button").click()


class AccountLinkPage:
    """The page behind the link in an activation or password-reset e-mail."""

    def __init__(self, page: Page):
        self.page = page

    def open(self, base_url: str, route: str, token: str) -> "AccountLinkPage":
        from support.flutter import wait_for_app
        self.page.goto(f"{base_url}/#{route}?token={token}" if token else f"{base_url}/#{route}")
        wait_for_app(self.page)
        return self

    def set_password(self, password: str, repeat: str | None = None) -> None:
        by_id(self.page, "account_link_password").wait_for(timeout=15_000)
        fill(self.page, "account_link_password", password)
        fill(self.page, "account_link_password_repeat", password if repeat is None else repeat)
        by_id(self.page, "account_link_submit").click()

    def wait_done(self) -> str:
        done = by_id(self.page, "account_link_done")
        done.wait_for(timeout=15_000)
        return text_of(done)

    def wait_failed(self) -> str:
        failed = by_id(self.page, "account_link_failed")
        failed.wait_for(timeout=15_000)
        return text_of(failed)

    def go_to_login(self) -> None:
        by_id(self.page, "account_link_to_login").click()


class ClosedPeriodPage:
    """'Kapalı dönem' detail page of a closed billing period."""

    def __init__(self, page: Page):
        self.page = page

    def open(self, period_id: str | int) -> "ClosedPeriodPage":
        by_id(self.page, f"period_details_{period_id}").click()
        by_id(self.page, "closed_period_correction_paths").wait_for(timeout=15_000)
        return self

    def open_correction_paths(self) -> None:
        by_id(self.page, "closed_period_correction_paths").click()

    def choose_path(self, rule_code: str) -> None:
        by_id(self.page, f"correction_path_{rule_code}").click()
