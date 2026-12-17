from __future__ import annotations

from playwright.sync_api import Error as PlaywrightError, Page

from support.flutter import by_id, fill, wait_for_app

class LoginPage:
    def __init__(self, page: Page, base_url: str):
        self.page = page
        self.base_url = base_url

    def open(self) -> "LoginPage":
        try:
            self.page.context.clear_cookies(name="sitepulse_refresh_token")
        except PlaywrightError:
            pass
        try:
            self.page.add_init_script("window.localStorage.removeItem('sitepulse.e2e_session');")
        except PlaywrightError:
            pass
        self.page.goto(self.base_url)
        wait_for_app(self.page)
        by_id(self.page, "login_submit").wait_for()
        return self

    def login(self, email: str, password: str) -> None:
        """Sign in on the single form; the server decides the account's role."""
        # Fields may be prefilled; fill() clears them first.
        fill(self.page, "login_email", email)
        fill(self.page, "login_password", password)
        by_id(self.page, "login_submit").click()

    @property
    def error_banner(self):
        return by_id(self.page, "login_error_banner")

    def is_shown(self) -> bool:
        return by_id(self.page, "login_submit").count() > 0
