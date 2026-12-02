"""Make user-installed agent CLIs resolvable by harness services.

Services started outside a login shell (T3, systemd user units, the watchdog)
inherit a minimal PATH without ``~/.local/bin`` or ``~/.opencode/bin``, so
launchers such as ``agy``, ``opencode``, ``codex`` and ``claude`` fail with
``[Errno 2] No such file or directory``.
"""
from __future__ import annotations

import os
from pathlib import Path
from typing import MutableMapping

USER_TOOL_DIRS = (".local/bin", ".opencode/bin", ".cargo/bin", "bin")


def ensure_user_tool_path(env: MutableMapping[str, str] | None = None, home: Path | None = None) -> list[str]:
    """Append existing user tool directories missing from PATH; return the added ones."""
    target = os.environ if env is None else env
    base = home if home is not None else Path.home()
    current = [p for p in target.get("PATH", "").split(os.pathsep) if p]
    added: list[str] = []
    for rel in USER_TOOL_DIRS:
        candidate = str(base / rel)
        if candidate not in current and Path(candidate).is_dir():
            current.append(candidate)
            added.append(candidate)
    target["PATH"] = os.pathsep.join(current)
    return added
