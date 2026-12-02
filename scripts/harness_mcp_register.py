#!/usr/bin/env python3
"""Register the harness MCP server (scripts/harness_mcp.py) with local MCP clients.

Clients: Claude Code (also used by T3 Code's Claude agents), Codex (also used by
T3 Code's Codex agents) and Antigravity. T3 Code has no MCP registry of its own;
it inherits the Claude and Codex entries.

The command is idempotent. A client config is backed up once before its first
change. Lifecycle control (start/stop/restart) is on by default and sets
HARNESS_ALLOW_LIFECYCLE_CONTROL=1 for the server; pass --no-lifecycle for a
read-only registration.
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

SERVER_NAME = "harness"
REPO_ROOT = Path(__file__).resolve().parent.parent
SERVER_SCRIPT = REPO_ROOT / "scripts" / "harness_mcp.py"
CLIENTS = ("claude", "codex", "antigravity")
LIFECYCLE_ENV = "HARNESS_ALLOW_LIFECYCLE_CONTROL"
CODEX_BEGIN = "# BEGIN harness-mcp (managed by scripts/harness_mcp_register.py)"
CODEX_END = "# END harness-mcp"


def _env(lifecycle: bool) -> dict[str, str]:
    return {LIFECYCLE_ENV: "1"} if lifecycle else {}


def _command() -> tuple[str, list[str]]:
    return sys.executable, [str(SERVER_SCRIPT)]


def _backup(path: Path) -> None:
    backup = path.with_name(path.name + ".harness-bak")
    if path.is_file() and not backup.exists():
        shutil.copy2(path, backup)


# --- Antigravity -----------------------------------------------------------

def _antigravity_path() -> Path:
    return Path.home() / ".gemini" / "config" / "mcp_config.json"


def antigravity(action: str, lifecycle: bool) -> dict[str, Any]:
    path = _antigravity_path()
    data = json.loads(path.read_text(encoding="utf-8")) if path.is_file() else {}
    servers = data.setdefault("mcpServers", {})
    if action == "check":
        return {"registered": SERVER_NAME in servers, "path": str(path)}
    if action == "remove":
        changed = servers.pop(SERVER_NAME, None) is not None
    else:
        command, args = _command()
        entry = {"command": command, "args": args, "type": "stdio", "env": _env(lifecycle)}
        changed = servers.get(SERVER_NAME) != entry
        servers[SERVER_NAME] = entry
    if changed:
        _backup(path)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(data, indent="\t") + "\n", encoding="utf-8")
    return {"registered": action != "remove", "changed": changed, "path": str(path)}


# --- Codex -----------------------------------------------------------------

def _codex_path() -> Path:
    return Path.home() / ".codex" / "config.toml"


def _codex_block(lifecycle: bool) -> str:
    command, args = _command()
    lines = [
        CODEX_BEGIN,
        f"[mcp_servers.{SERVER_NAME}]",
        f"command = {json.dumps(command)}",
        f"args = {json.dumps(args)}",
    ]
    if lifecycle:
        lines += ["", f"[mcp_servers.{SERVER_NAME}.env]", f'{LIFECYCLE_ENV} = "1"']
    lines.append(CODEX_END)
    return "\n".join(lines) + "\n"


def codex(action: str, lifecycle: bool) -> dict[str, Any]:
    path = _codex_path()
    text = path.read_text(encoding="utf-8") if path.is_file() else ""
    pattern = re.compile(re.escape(CODEX_BEGIN) + r".*?" + re.escape(CODEX_END) + r"\n?", re.S)
    stripped = pattern.sub("", text).rstrip("\n")
    managed = stripped != text.rstrip("\n")
    unmanaged = f"[mcp_servers.{SERVER_NAME}]" in stripped
    if action == "check":
        return {"registered": managed or unmanaged, "path": str(path)}
    if action == "remove":
        new = stripped + "\n" if stripped else ""
    else:
        if unmanaged:
            return {"registered": True, "changed": False, "path": str(path),
                    "note": "an unmanaged [mcp_servers.harness] entry exists; left untouched"}
        new = stripped + ("\n\n" if stripped else "") + _codex_block(lifecycle)
    changed = new != text
    if changed:
        _backup(path)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(new, encoding="utf-8")
    return {"registered": action != "remove", "changed": changed, "path": str(path)}


# --- Claude Code -----------------------------------------------------------

def _claude_run(exe: str, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run([exe, "mcp", *args], capture_output=True, text=True, timeout=60, check=False)


def claude(action: str, lifecycle: bool) -> dict[str, Any]:
    exe = shutil.which("claude")
    if exe is None:
        return {"registered": False, "error": "claude CLI not found on PATH"}
    present = _claude_run(exe, "get", SERVER_NAME).returncode == 0
    if action == "check":
        return {"registered": present}
    if present:
        _claude_run(exe, "remove", SERVER_NAME, "--scope", "user")
    if action == "remove":
        return {"registered": False, "changed": present}
    command, args = _command()
    cmd = ["add", SERVER_NAME, "--scope", "user"]
    for key, value in _env(lifecycle).items():
        cmd += ["-e", f"{key}={value}"]
    done = _claude_run(exe, *cmd, "--", command, *args)
    if done.returncode != 0:
        return {"registered": False, "error": (done.stderr or done.stdout).strip()[:300]}
    return {"registered": True, "changed": True}


HANDLERS = {"claude": claude, "codex": codex, "antigravity": antigravity}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("action", choices=("register", "check", "remove"), nargs="?", default="register")
    parser.add_argument("--client", choices=(*CLIENTS, "all"), default="all")
    parser.add_argument("--lifecycle", action=argparse.BooleanOptionalAction, default=True,
                        help=f"set {LIFECYCLE_ENV}=1 so the server may start/stop/restart the stack "
                             "(default: on; --no-lifecycle registers read-only)")
    parser.add_argument("--json", action="store_true", help="machine-readable output")
    args = parser.parse_args(argv)

    if not SERVER_SCRIPT.is_file():
        print(f"error: {SERVER_SCRIPT} not found", file=sys.stderr)
        return 2
    targets = CLIENTS if args.client == "all" else (args.client,)
    results = {name: HANDLERS[name](args.action, args.lifecycle) for name in targets}
    if args.action == "register":
        ok = all("error" not in r and r.get("registered") for r in results.values())
    else:
        ok = all("error" not in r for r in results.values())
    if args.json:
        print(json.dumps({"ok": ok, "action": args.action, "results": results}, indent=2, sort_keys=True))
    else:
        for name, info in results.items():
            state = info.get("error") or ("registered" if info.get("registered") else "not registered")
            extra = f" ({info['note']})" if info.get("note") else ""
            print(f"{name}: {state}{extra}")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
