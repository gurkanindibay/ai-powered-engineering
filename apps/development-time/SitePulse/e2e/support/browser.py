"""Which Chromium the browser suites launch."""
from __future__ import annotations

from pathlib import Path

# Claude cloud sessions ship one Chromium build at this path and cannot download the
# build that the pinned Playwright release expects.
PREINSTALLED_CHROMIUM = Path("/opt/pw-browsers/chromium")


def chromium_fallback(playwright, preinstalled: Path = PREINSTALLED_CHROMIUM) -> dict:
    """Launch options for the preinstalled Chromium, only when Playwright's own build is missing."""
    if Path(playwright.chromium.executable_path).exists() or not preinstalled.exists():
        return {}
    return {"executable_path": str(preinstalled)}
