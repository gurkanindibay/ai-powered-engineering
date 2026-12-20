"""Allow-list matching for backend 4xx responses seen by the e2e page guard (#1363).

A test that intentionally provokes a client error declares it with
``@pytest.mark.allow_client_errors(...)``. Each positional argument is either

* an ``int`` HTTP status (``409``), or
* a ``str`` regular expression searched in ``"<status> <METHOD> <url>"``
  (``r"^409 POST .*/api/units"``).

The optional ``url`` keyword is a regular expression the response URL must match; it narrows
integer statuses (``allow_client_errors(409, url=r"/api/units$")``). A marker without arguments
is rejected: an allowance must name what it allows.
"""
from __future__ import annotations

import json
import re
from collections.abc import Iterable


# 4xx that the app itself provokes in normal use, so no test should have to declare them. Keep this
# list to exact method + path; a status code alone is never allowed everywhere.
GLOBAL_ALLOWED = (
    # The login screen's dev quick-login panel probes the Development-only user list; the E2E
    # backend runs without dev routes, so the answer is always 404.
    r"^404 GET \S+/api/v1/dev/users$",
    # Before anyone is signed in, the app preloads the SaaS site list and statistics for the
    # quick-login shortcuts (DashboardController._initData, tracked in #1407). Both routes need a session, so the
    # call is answered 401 and the session probe `auth/refresh` is answered 401 as well.
    r"^401 GET \S+/api/v1/saas/(sites|stats)$",
    r"^401 POST \S+/api/v1/auth/refresh$",
    # "No bank account yet" for a site is a 404 on the optional bank-account resource, which the
    # manager screens read to decide whether to show the set-up prompt.
    r"^404 GET \S+/api/v1/site-admin/bank-account/\d+$",
)
_GLOBAL = [re.compile(p) for p in GLOBAL_ALLOWED]


def parse_allowances(markers: Iterable) -> list[tuple[int | None, re.Pattern]]:
    """Turn marker objects into ``(status or None, pattern)`` pairs."""
    allowances: list[tuple[int | None, re.Pattern]] = []
    for marker in markers:
        url = marker.kwargs.get("url")
        unknown = set(marker.kwargs) - {"url"}
        if unknown:
            raise ValueError(f"allow_client_errors: unknown keyword(s) {sorted(unknown)}")
        if not marker.args:
            raise ValueError("allow_client_errors needs at least one status code or pattern")
        for arg in marker.args:
            if isinstance(arg, bool) or not isinstance(arg, (int, str)):
                raise ValueError(f"allow_client_errors: unsupported argument {arg!r}")
            if isinstance(arg, int):
                if not 400 <= arg <= 499:
                    raise ValueError(f"allow_client_errors: {arg} is not a 4xx status")
                allowances.append((arg, re.compile(url or "")))
            else:
                if url is not None:
                    raise ValueError("allow_client_errors: url= only narrows integer statuses")
                allowances.append((None, re.compile(arg)))
    return allowances


def is_allowed(allowances: list[tuple[int | None, re.Pattern]], status: int, method: str, url: str) -> bool:
    line = f"{status} {method} {url}"
    if any(p.search(line) for p in _GLOBAL):
        return True
    for code, pattern in allowances:
        if code is None:
            if pattern.search(line):
                return True
        elif code == status and pattern.search(url):
            return True
    return False


def _error_object(text: str) -> dict | None:
    try:
        body = json.loads(text)
    except (TypeError, ValueError):
        return None
    error = body.get("error") if isinstance(body, dict) else None
    return error if isinstance(error, dict) else None


def is_step_up_body(text: str) -> bool:
    """True when the body's `error.code` is exactly STEP_UP_REQUIRED (the app's password re-prompt)."""
    error = _error_object(text)
    return error is not None and error.get("code") == "STEP_UP_REQUIRED"


def body_excerpt(text: str) -> str:
    """Only the error `code` and `message` of a refused response; never raw body text (it may hold PII)."""
    error = _error_object(text)
    if error is None:
        return "<non-JSON error body>"
    code = str(error.get("code", ""))[:60]
    message = str(error.get("message", ""))[:160]
    return f"{code}: {message}" if message else code or "<no error code>"
