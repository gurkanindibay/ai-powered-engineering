"""Restricted Playwright actions shared by visible and headless journey runs."""

from __future__ import annotations

import ipaddress
import re
from time import monotonic
from urllib.parse import urlsplit, urlunsplit

from pm_ledger_health import redact_text
from .claude import BudgetExceeded


def local_origin(url: str) -> tuple[str, str, int]:
    try:
        parsed = urlsplit(url)
        host = parsed.hostname
        local = host == "localhost" or (
            host is not None and ipaddress.ip_address(host).is_loopback
        )
        if local and parsed.scheme in {"http", "https"} and not (parsed.username or parsed.password):
            return parsed.scheme, host, parsed.port or (443 if parsed.scheme == "https" else 80)
    except ValueError:
        pass
    raise ValueError("Journeys only support local HTTP or HTTPS Workbench URLs")


# Flutter Web downloads its text fonts from here; without them screenshots show no text.
FONT_ORIGIN = ("https", "fonts.gstatic.com")


def safe_url(url: str) -> str:
    parsed = urlsplit(url)
    return redact_text(urlunsplit((parsed.scheme, parsed.hostname or "", parsed.path, "", "")))


class Browser:
    def __init__(self, context, web_url: str, api_url: str, output, clicks: int, *, interactive: bool = False):
        self.context = context
        self.web_url = web_url
        self.origins = {local_origin(web_url), local_origin(api_url)}
        self.output = output
        self.click_limit = clicks
        self.started = monotonic()
        self.clicks = 0
        self.taking_over = False
        if interactive:
            context.expose_binding("__poManualClick", self.manual_click)
            context.add_init_script("""(() => {
                document.addEventListener('click', () => {
                    window.__poManualClick().catch(() => {});
                }, true);
            })()""")
        self.steps = []
        self.console = []
        self.network = []
        self.blocked = set()
        self.context.route("**/*", self.route)
        self.context.on("response", self.response)
        self.context.on("requestfailed", self.request_failed)
        self.context.on("page", self.attach_page)
        self.context.set_default_timeout(7000)
        self.page = context.new_page()

    def manual_click(self, _source):
        """Count clicks made while the operator controls the visible browser."""
        if self.taking_over:
            self.clicks += 1

    def begin_takeover(self):
        # Dispatch any queued agent click bindings before counting operator clicks.
        self.page.wait_for_timeout(100)
        self.taking_over = True

    def end_takeover(self):
        # The synchronous Playwright connection dispatches queued browser events
        # while a Playwright call is in progress.
        self.page.wait_for_timeout(100)
        self.taking_over = False
        if self.clicks > self.click_limit:
            raise BudgetExceeded("The operator exceeded the journey click budget")

    def route(self, route):
        url = route.request.url
        try:
            allowed = local_origin(url) in self.origins
        except ValueError:
            parsed = urlsplit(url)
            allowed = route.request.method == "GET" and (parsed.scheme, parsed.netloc) == FONT_ORIGIN
        if allowed:
            route.continue_()
        else:
            self.blocked.add(url)
            route.abort()

    def attach_page(self, page):
        page.on("pageerror", lambda error: self.console.append(redact_text(str(error))))
        page.on("console", self.console_message)

    def console_message(self, message):
        # Requests the runner blocked itself are not defects of the app.
        if message.type == "error" and message.location.get("url") not in self.blocked:
            self.console.append(redact_text(message.text))

    def response(self, response):
        if response.status >= 400:
            self.network.append({
                "url": safe_url(response.url),
                "status": response.status,
                "request_id": redact_text(response.header_value("x-request-id")) or None,
            })

    def request_failed(self, request):
        if request.failure != "net::ERR_ABORTED" and request.url not in self.blocked:
            self.network.append({"url": safe_url(request.url), "failure": request.failure, "request_id": None})

    def login(self, account: dict):
        from pages.login import LoginPage
        from support.flutter import track_text_connections

        track_text_connections(self.context)
        login = LoginPage(self.page, self.web_url).open()
        login.login(account["email"], account["password"])
        login.error_banner.wait_for(state="hidden")
        self.page.locator('[flt-semantics-identifier="login_submit"]').wait_for(state="hidden")

    def perform(self, command: dict):
        action = command["action"]
        if action == "observe":
            return
        if action == "back":
            self.page.go_back(wait_until="domcontentloaded")
            return
        if action == "tab":
            index = int(command["target"])
            if not 0 <= index < len(self.context.pages):
                raise ValueError("Tab index is out of range")
            self.page = self.context.pages[index]
            self.page.bring_to_front()
            return
        target = command["target"]
        if action == "navigate":
            if not target.startswith("/") or target.startswith("//") or "\\" in target:
                raise ValueError("Navigation needs an application-relative path")
            self.page.goto(self.web_url.rstrip("/") + target, wait_until="domcontentloaded")
            return
        if target.startswith("id:"):
            identifier = target[3:]
            if not re.fullmatch(r"[A-Za-z0-9_-]+", identifier):
                raise ValueError("Invalid semantics identifier")
            locator = self.page.locator(f'[flt-semantics-identifier="{identifier}"]')
        else:
            locator = self.page.get_by_text(target, exact=True)
        if action == "click":
            if self.clicks >= self.click_limit:
                raise BudgetExceeded("The journey reached its click budget")
            self.clicks += 1
            known_pages = set(self.context.pages)
            locator.click()
            if new_pages := [page for page in self.context.pages if page not in known_pages]:
                self.page = new_pages[-1]
                self.page.wait_for_load_state("domcontentloaded")
        elif action == "fill":
            if target.startswith("id:"):
                from support.flutter import fill

                fill(self.page, identifier, command["value"])
            else:
                locator.fill(command["value"])

    def settle(self, interval: int = 500, attempts: int = 12) -> None:
        """Wait, within a bound, until the screen semantics stop changing."""
        previous = None
        for _ in range(attempts):
            self.page.wait_for_timeout(interval)
            current = self.page.locator("body").aria_snapshot(timeout=7000)
            if current == previous:
                return
            previous = current

    def capture(self, narration: str) -> dict:
        self.settle()
        number = len(self.steps) + 1
        filename = f"step-{number:03d}.png"
        self.page.screenshot(path=self.output / filename, animations="disabled")
        source = self.page.locator("body")
        tree = source.aria_snapshot(timeout=7000)
        identifiers = self.page.locator("[flt-semantics-identifier]").evaluate_all(
            """nodes => nodes.map(node => `${node.getAttribute('flt-semantics-identifier')} ${node.getAttribute('aria-label') || node.textContent || ''}`)"""
        )
        step = {
            "number": number, "narration": redact_text(narration), "tree": redact_text(tree + "\n" + "\n".join(identifiers)),
            "screenshot": f"{self.output.name}/{filename}",
            "url": safe_url(self.page.url),
            "tabs": [safe_url(page.url) for page in self.context.pages],
            "console": self.console, "network": self.network,
            "elapsed": round(monotonic() - self.started, 2), "clicks": self.clicks,
        }
        self.steps.append(step)
        self.console = []
        self.network = []
        return step
