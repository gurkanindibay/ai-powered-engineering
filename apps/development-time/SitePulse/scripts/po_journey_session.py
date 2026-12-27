#!/usr/bin/env python3
"""Isolated app stack and persistent browser for agent-driven journey testing.

Each tester number N gets its own database (sitepulse_journey_N), API port (8100+N), web port
(9100+N) and browser (control port 7000+N), so testers can run in parallel.

    python3 scripts/po_journey_session.py up N          # fresh database, backend and web app
    python3 scripts/po_journey_session.py browser N &   # headless browser, keeps its session
    python3 scripts/po_journey_session.py do N goto http://localhost:910N
    python3 scripts/po_journey_session.py do N tree     # visible elements with their index
    python3 scripts/po_journey_session.py down N

Browser commands (`do N <command>`): goto <url>, reload, back, tree [filter],
click <index|text=Label|id=identifier|x,y>, fill <target> <text>, type <text>, key <Key>,
scroll <dy>, wait <ms>, shot <name>, size <w> <h>, upload <file>, logs, clicks [reset].

Prerequisites: a release backend with `--features e2e`, the web bundle from
`scripts/gui_e2e.py build`, PostgreSQL with `psql`, and the E2E Python requirements.
DB_ADMIN_USER / DB_ADMIN_PASS name the schema owner, DB_USER / DB_PASS the runtime role.
Only localhost is used; every secret below is a throwaway test value.

Trust boundary: the browser control port has no authentication, so any local process can drive the
browser and queue an `upload` of any file this user can read. Run it only on a machine you trust.
"""
from __future__ import annotations

import argparse
import http.client
import http.server
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

SITEPULSE = Path(__file__).resolve().parent.parent
BUNDLE = SITEPULSE / "flutter" / "build" / "web-e2e"
STATE = SITEPULSE.parents[2] / ".agents" / "local" / "po-sessions"
BUILT_API = "http://localhost:8180"
ADMIN_EMAIL = "admin@sitepulse.io"
ADMIN_PASSWORD = "E2E-Bootstrap-Admin-1"


def ports(tester: int) -> dict[str, int]:
    if not 1 <= tester <= 99:
        raise ValueError("Tester number must be between 1 and 99")
    return {"api": 8100 + tester, "web": 9100 + tester, "control": 7000 + tester}


def session_dir(tester: int) -> Path:
    return STATE / f"t{tester}"


def database(tester: int) -> str:
    return f"sitepulse_journey_{tester}"


def point_bundle_at(javascript: str, api_port: int) -> str:
    """Retarget a built web bundle so one build serves every tester."""
    if BUILT_API not in javascript:
        raise ValueError(f"The web bundle was not built for {BUILT_API}; run gui_e2e.py build")
    return javascript.replace(BUILT_API, f"http://localhost:{api_port}")


def backend_env(tester: int, user: str, password: str) -> dict[str, str]:
    api, web = ports(tester)["api"], ports(tester)["web"]
    return {
        **os.environ,
        "DB_NAME": database(tester), "DB_USER": user, "DB_PASS": password,
        "DB_SSLMODE": "disable", "APP_ENV": "development", "RUST_LOG": "info",
        "SITEPULSE_BIND_ADDR": f"127.0.0.1:{api}",
        "SITEPULSE_JWT_SECRET": "journey-jwt-secret-0123456789abcdef0123",
        "SITEPULSE_BANK_WEBHOOK_SECRET": "journey-webhook-secret",
        "SITEPULSE_PAYMENT_WEBHOOK_SECRET": "journey-payment-webhook-secret",
        "SITEPULSE_BOOTSTRAP_ADMIN_EMAIL": ADMIN_EMAIL,
        "SITEPULSE_BOOTSTRAP_ADMIN_PASSWORD": ADMIN_PASSWORD,
        "SITEPULSE_PUBLIC_APP_URL": f"http://localhost:{web}",
        "SITEPULSE_PUBLIC_BASE_URL": f"http://localhost:{api}",
        "SITEPULSE_E2E": "true", "SITEPULSE_ENABLE_DEV_ROUTES": "false",
        "SITEPULSE_SEED_TEST_DATA": "false", "SITEPULSE_ALLOW_MOCK_GOOGLE_TOKENS": "true",
        "SITEPULSE_NOTIFICATION_SENDER": "LOG",
    }


def credentials() -> tuple[str, str, str, str]:
    names = ("DB_ADMIN_USER", "DB_ADMIN_PASS", "DB_USER", "DB_PASS")
    missing = [name for name in names if not os.environ.get(name)]
    if missing:
        raise ValueError(f"Set {', '.join(missing)}")
    return tuple(os.environ[name] for name in names)  # type: ignore[return-value]


def psql(db: str, sql: str, user: str, password: str) -> None:
    subprocess.run(
        ["psql", "-h", os.environ.get("DB_HOST", "127.0.0.1"), "-p", os.environ.get("DB_PORT", "5432"),
         "-U", user, "-d", db, "-v", "ON_ERROR_STOP=1", "-qc", sql],
        check=True, capture_output=True, text=True, env={**os.environ, "PGPASSWORD": password})


def healthy(url: str) -> bool:
    try:
        with urllib.request.urlopen(url, timeout=1) as response:
            return response.status == 200
    except OSError:
        return False


def command_of(pid: int) -> str:
    """The command line of a running process, or "" when there is none."""
    found = subprocess.run(["ps", "-ww", "-p", str(pid), "-o", "command="], capture_output=True, text=True,
                           check=False)
    return found.stdout.strip()


def remember(folder: Path, name: str, pid: int, marker: str) -> None:
    (folder / f"{name}.pid").write_text(f"{pid}\n{marker}", encoding="utf-8")


def down(tester: int, names: tuple[str, ...] = ("backend", "web", "browser")) -> dict:
    stopped = []
    for name in names:
        pidfile = session_dir(tester) / f"{name}.pid"
        if not pidfile.exists():
            continue
        pid, _, marker = pidfile.read_text(encoding="utf-8").partition("\n")
        # After a reboot the PID in a stale file can belong to someone else's process.
        if pid.isdigit() and marker and marker in command_of(int(pid)):
            try:
                os.kill(int(pid), signal.SIGTERM)
                stopped.append(name)
            except ProcessLookupError:
                pass
        pidfile.unlink()
    return {"tester": tester, "stopped": stopped}


def up(tester: int, binary: Path) -> dict:
    assigned = ports(tester)
    admin, admin_password, user, password = credentials()
    if not binary.is_file():
        raise ValueError(f"Backend binary not found: {binary}")
    down(tester, ("backend", "web"))  # a running browser keeps its session
    folder = session_dir(tester)
    folder.mkdir(parents=True, exist_ok=True)
    name = database(tester)
    psql("postgres", f"DROP DATABASE IF EXISTS {name} WITH (FORCE)", admin, admin_password)
    psql("postgres", f"CREATE DATABASE {name}", admin, admin_password)
    with open(folder / "migrate.log", "w", encoding="utf-8") as log:
        subprocess.run([str(binary)], cwd=SITEPULSE / "backend", check=True, stdout=log, stderr=log,
                       env={**backend_env(tester, admin, admin_password), "SITEPULSE_MIGRATIONS_ONLY": "true"})
    if user != admin:
        # The runtime role is not the table owner, so row-level security applies to it.
        psql(name, f'GRANT sitepulse_tenant TO "{user}"', admin, admin_password)

    web = folder / "web"
    shutil.rmtree(web, ignore_errors=True)
    shutil.copytree(BUNDLE, web)
    script = web / "main.dart.js"
    script.write_text(point_bundle_at(script.read_text(encoding="utf-8"), assigned["api"]), encoding="utf-8")
    for process, argv, cwd, env, marker in (
        ("backend", [str(binary)], SITEPULSE / "backend", backend_env(tester, user, password), str(binary)),
        ("web", [sys.executable, "-m", "http.server", str(assigned["web"]), "--bind", "127.0.0.1"],
         web, dict(os.environ), f"http.server {assigned['web']}"),
    ):
        with open(folder / f"{process}.log", "w", encoding="utf-8") as log:
            started = subprocess.Popen(argv, cwd=cwd, env=env, stdout=log, stderr=log, start_new_session=True)
        remember(folder, process, started.pid, marker)
    for _ in range(120):
        if healthy(f"http://127.0.0.1:{assigned['api']}/health") and healthy(f"http://127.0.0.1:{assigned['web']}/"):
            return {"tester": tester, "web": f"http://localhost:{assigned['web']}",
                    "api": f"http://localhost:{assigned['api']}", "database": name, "logs": str(folder)}
        time.sleep(0.5)
    down(tester, ("backend", "web"))
    raise ValueError(f"Stack did not become healthy; see {folder / 'backend.log'}")


def find_node(nodes: list[dict], target: str) -> dict:
    """Resolve an index, `id=...` or visible text, preferring exact button labels."""
    if target.isdigit():
        if int(target) < len(nodes):
            return nodes[int(target)]
    elif target.startswith("id="):
        for node in nodes:
            if node["id"] == target[3:]:
                return node
    else:
        text = target.removeprefix("text=")
        for matches in (lambda n: n["role"] == "button" and n["text"] == text,
                        lambda n: n["text"] == text,
                        lambda n: n["role"] == "button" and text in n["text"],
                        lambda n: text in n["text"]):
            for node in nodes:
                if matches(node):
                    return node
    raise ValueError(f"No visible element for {target}")


def describe(nodes: list[dict], wanted: str = "") -> str:
    lines = []
    for index, node in enumerate(nodes):
        line = f'[{index}] {node["role"] or "-"} "{node["text"]}"'
        line += f' value="{node["value"]}"' if node["value"] else ""
        line += f' #{node["id"]}' if node["id"] else ""
        line += f' ({node["flags"]})' if node["flags"] else ""
        line += f' @{node["x"]},{node["y"]} {node["w"]}x{node["h"]}'
        if wanted.lower() in line.lower():
            lines.append(line)
    return "\n".join(lines)


COLLECT = """() => {
  const out = [], seen = new Set();
  for (const el of document.querySelectorAll('flt-semantics, input, textarea, button, a, h1, h2, h3, p, label, select')) {
    const r = el.getBoundingClientRect();
    if (r.width < 1 || r.height < 1 || r.bottom < 0 || r.top > innerHeight || r.right < 0 || r.left > innerWidth) continue;
    let text = el.getAttribute('aria-label') || [...el.childNodes]
      .filter((c) => c.nodeType === 3 || c.tagName === 'SPAN').map((c) => c.textContent).join(' ').trim();
    const id = el.getAttribute('flt-semantics-identifier') || '';
    const role = el.getAttribute('role') || (el.tagName === 'FLT-SEMANTICS' ? '' : el.tagName.toLowerCase());
    const secret = el.type === 'password';
    const value = ['INPUT', 'TEXTAREA'].includes(el.tagName) && !secret ? el.value : '';
    if (!text && !id && !['button', 'textbox', 'checkbox', 'switch', 'input', 'textarea'].includes(role)) continue;
    const flags = [el.getAttribute('aria-disabled') === 'true' ? 'disabled' : '',
      el.getAttribute('aria-checked') ? 'checked=' + el.getAttribute('aria-checked') : ''].filter(Boolean).join(' ');
    const key = [role, text, id, Math.round(r.x), Math.round(r.y)].join('|');
    if (seen.has(key)) continue;
    seen.add(key);
    out.push({role, text: text.replace(/\\s+/g, ' ').slice(0, 200), id, value, flags,
      x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height)});
  }
  return out;
}"""


def serve_browser(tester: int, width: int, height: int) -> None:
    from playwright.sync_api import sync_playwright

    shots = session_dir(tester) / "shots"
    shots.mkdir(parents=True, exist_ok=True)
    state = {"events": [], "nodes": [], "clicks": 0, "upload": None}
    note = state["events"].append

    def on_download(download):
        target = shots / Path(download.suggested_filename).name
        download.save_as(target)
        note(f"download saved: {target}")

    def on_chooser(chooser):
        if state["upload"]:
            chooser.set_files(state["upload"])
            note(f"uploaded {state['upload']}")
            state["upload"] = None
        else:
            note("file chooser opened with no file queued (use: upload <file> first)")

    def watch(page):
        page.on("console", lambda m: m.type in ("error", "warning") and note(f"console.{m.type}: {m.text[:300]}"))
        page.on("pageerror", lambda error: note(f"pageerror: {str(error)[:300]}"))
        page.on("response", lambda r: r.status >= 400 and note(
            f"http {r.status} {r.request.method} {r.url.split('?')[0]} x-request-id={r.headers.get('x-request-id', '-')}"))
        page.on("download", on_download)
        page.on("dialog", lambda d: (note(f"dialog {d.type}: {d.message}"), d.accept()))
        page.on("filechooser", on_chooser)

    sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "e2e"))
    from support.browser import chromium_fallback

    with sync_playwright() as playwright:
        options = chromium_fallback(playwright)
        if executable := os.environ.get("PO_JOURNEY_CHROMIUM"):
            options["executable_path"] = executable
        if proxy := os.environ.get("HTTPS_PROXY"):
            # Flutter Web fetches its text fonts from fonts.gstatic.com.
            # Passed as Chromium flags so that loopback traffic never goes through the proxy.
            options["args"] = [f"--proxy-server={proxy}", "--proxy-bypass-list=localhost;127.0.0.1"]
        browser = playwright.chromium.launch(**options)
        context = browser.new_context(viewport={"width": width, "height": height}, locale="tr-TR",
                                      accept_downloads=True)
        context.on("page", lambda page: (watch(page), note("new page/popup opened")))
        page = context.new_page()

        def collect() -> list[dict]:
            state["nodes"] = page.evaluate(COLLECT)
            return state["nodes"]

        def click(target: str) -> None:
            if re.fullmatch(r"\d+,\d+", target):
                x, y = (int(part) for part in target.split(","))
            else:
                node = find_node(state["nodes"] if target.isdigit() else collect(), target)
                x, y = node["x"] + node["w"] / 2, node["y"] + node["h"] / 2
            page.mouse.click(x, y)
            state["clicks"] += 1
            page.wait_for_timeout(900)

        def run(command: str, rest: list[str]) -> str:
            if command in ("goto", "reload", "back"):
                {"goto": lambda: page.goto(rest[0]), "reload": page.reload, "back": page.go_back}[command]()
                page.wait_for_timeout(3000)
                return page.url
            if command == "tree":
                return f"{page.url}\n{describe(collect(), rest[0] if rest else '')}"
            if command == "click":
                click(" ".join(rest))
                return page.url
            if command == "fill":
                click(rest[0])
                page.keyboard.press("Control+a")
                page.keyboard.press("Delete")
                page.keyboard.type(" ".join(rest[1:]), delay=15)
            elif command == "type":
                page.keyboard.type(" ".join(rest), delay=15)
            elif command == "key":
                page.keyboard.press(rest[0])
            elif command == "scroll":
                size = page.viewport_size
                page.mouse.move(size["width"] / 2, size["height"] / 2)
                page.mouse.wheel(0, int(rest[0]))
            elif command == "wait":
                page.wait_for_timeout(int(rest[0]))
            elif command == "shot":
                target = shots / f"{Path(rest[0]).name}.jpg"
                page.screenshot(path=target, type="jpeg", quality=70)
                return str(target)
            elif command == "size":
                page.set_viewport_size({"width": int(rest[0]), "height": int(rest[1])})
                page.wait_for_timeout(1000)
            elif command == "upload":
                state["upload"] = str(Path(rest[0]).resolve())
                return "queued"
            elif command == "logs":
                out = "\n".join(state["events"]) or "(none)"
                state["events"].clear()
                return out
            elif command == "clicks":
                count = state["clicks"]
                if rest == ["reset"]:
                    state["clicks"] = 0
                return str(count)
            else:
                raise ValueError(f"Unknown command {command}")
            page.wait_for_timeout(700)
            return "ok"

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_POST(self) -> None:  # noqa: N802 (BaseHTTPRequestHandler API)
                try:
                    body = json.loads(self.rfile.read(int(self.headers.get("Content-Length") or 0)))
                    status, output = 200, run(body["command"], body["args"])
                except Exception as error:  # reported to the calling command, browser stays up
                    status, output = 500, str(error)
                self.send_response(status)
                self.end_headers()
                self.wfile.write(output.encode())

            def log_message(self, *args) -> None:
                pass

        # Single threaded on purpose: the Playwright sync API belongs to this thread.
        server = http.server.HTTPServer(("127.0.0.1", ports(tester)["control"]), Handler)
        remember(session_dir(tester), "browser", os.getpid(), "po_journey_session")
        print(f"browser for tester {tester} ready", flush=True)
        server.serve_forever()


def send(tester: int, command: str, args: list[str]) -> tuple[int, str]:
    connection = http.client.HTTPConnection("127.0.0.1", ports(tester)["control"], timeout=120)
    try:
        connection.request("POST", "/", json.dumps({"command": command, "args": args}))
        response = connection.getresponse()
        return response.status, response.read().decode()
    finally:
        connection.close()


def parser() -> argparse.ArgumentParser:
    root = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    root.add_argument("--json", action="store_true", help="print machine-readable results")
    commands = root.add_subparsers(dest="action", required=True)
    for name, text in (("up", "start a fresh stack"), ("down", "stop the stack"),
                       ("browser", "run the tester's browser"), ("do", "send a browser command")):
        sub = commands.add_parser(name, help=text)
        sub.add_argument("tester", type=int)
        if name == "up":
            sub.add_argument("--binary", type=Path,
                             default=SITEPULSE / "backend" / "target" / "release" / "sitepulse-backend")
        if name == "browser":
            sub.add_argument("--width", type=int, default=1280)
            sub.add_argument("--height", type=int, default=800)
        if name == "do":
            sub.add_argument("command")
            sub.add_argument("args", nargs=argparse.REMAINDER)
    return root


def main(argv: list[str] | None = None) -> int:
    args = parser().parse_args(argv)
    try:
        if args.action == "up":
            result = up(args.tester, args.binary)
        elif args.action == "down":
            result = down(args.tester)
        elif args.action == "browser":
            serve_browser(args.tester, args.width, args.height)
            return 0
        else:
            status, output = send(args.tester, args.command, args.args)
            print(json.dumps({"ok": status == 200, "output": output}) if args.json else output)
            return 0 if status == 200 else 1
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 1
    print(json.dumps(result) if args.json else "\n".join(f"{key}: {value}" for key, value in result.items()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
