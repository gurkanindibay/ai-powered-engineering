#!/usr/bin/env python3
"""Share transient blocker/fix notices among concurrently working agents.

When an agent encounters a shared blocker (such as a failing check on
`origin/master`, a broken shared fixture, or an infra outage) or opens a PR to
fix one, it posts a notice here so other working agents do not waste tokens
re-diagnosing or duplicating the fix.

Notices live in local state shared by all worktrees of the clone:
`<main checkout>/.agents/local/agent-notices.json` (override with
`$AGENT_NOTICES_STATE`), protected by POSIX `fcntl` locking.

Usage:
    python3 scripts/agent_notify.py post --sender "Mihaloğlu Ali Bey" --kind blocker --ref "#1118" --message "Fixing utc-now-in-backend-test in bank_multi_debtor_tests.rs on PR #1118" [--ttl-hours 24] [--json]
    python3 scripts/agent_notify.py list [--all] [--json]
    python3 scripts/agent_notify.py resolve (--id <id> | --ref <ref>) [--by <name>] [--json]
    python3 scripts/agent_notify.py peers [--exclude-session <id>] [--json]

Exit codes: 0 ok, 1 nothing matched to resolve, 2 usage or file error.
"""

from __future__ import annotations

import argparse
import contextlib
import fcntl
import json
import os
import subprocess
import sys
import time
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Iterator

STATE_RELATIVE = Path(".agents") / "local" / "agent-notices.json"
NAMES_STATE_RELATIVE = Path(".agents") / "local" / "agent-names.json"
DEFAULT_TTL_HOURS = 24
LOCK_TIMEOUT_SECONDS = 10.0
VALID_KINDS = ("blocker", "fix", "info")


class NotifyError(Exception):
    """Usage or file failure (exit 2)."""


def _repo_root() -> Path:
    return Path(__file__).resolve().parents[1]


def default_state_path(env: dict[str, str], relative: Path = STATE_RELATIVE, env_key: str = "AGENT_NOTICES_STATE") -> Path:
    if env.get(env_key):
        return Path(env[env_key])
    done = subprocess.run(
        ["git", "-C", str(_repo_root()), "rev-parse", "--path-format=absolute", "--git-common-dir"],
        capture_output=True,
        text=True,
        check=False,
    )
    if done.returncode != 0:
        raise NotifyError(f"cannot locate the main checkout: {done.stderr.strip()}")
    return Path(done.stdout.strip()).parent / relative


@contextlib.contextmanager
def _locked_state(path: Path) -> Iterator[dict]:
    path.parent.mkdir(parents=True, exist_ok=True)
    lock_path = path.with_suffix(".lock")
    with open(lock_path, "a+", encoding="utf-8") as lock_fh:
        deadline = time.monotonic() + LOCK_TIMEOUT_SECONDS
        while True:
            try:
                fcntl.flock(lock_fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    raise NotifyError(f"timed out waiting for lock on {lock_path}")
                time.sleep(0.05)
        try:
            if path.exists():
                try:
                    data = json.loads(path.read_text(encoding="utf-8"))
                except (OSError, ValueError) as exc:
                    raise NotifyError(f"cannot read {path}: {exc}") from exc
                if not isinstance(data, dict) or not isinstance(data.get("notices"), list):
                    data = {"notices": []}
            else:
                data = {"notices": []}
            yield data
            tmp = path.with_suffix(".tmp")
            tmp.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
            os.replace(tmp, path)
        finally:
            fcntl.flock(lock_fh.fileno(), fcntl.LOCK_UN)


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _parse_ts(raw: str | None) -> datetime | None:
    if not raw:
        return None
    try:
        return datetime.fromisoformat(raw)
    except ValueError:
        return None


def _is_active(notice: dict, now: datetime) -> bool:
    if notice.get("resolved_at"):
        return False
    exp = _parse_ts(notice.get("expires_at"))
    return exp is None or exp > now


def post_notice(
    state_path: Path,
    *,
    sender: str,
    kind: str,
    message: str,
    ref: str | None = None,
    ttl_hours: int = DEFAULT_TTL_HOURS,
) -> tuple[dict, bool]:
    if kind not in VALID_KINDS:
        raise NotifyError(f"invalid kind {kind!r}; expected one of {', '.join(VALID_KINDS)}")
    if ttl_hours <= 0:
        raise NotifyError("--ttl-hours must be positive")
    clean_sender = sender.strip()
    clean_message = message.strip()
    clean_ref = ref.strip() if ref else None
    if not clean_sender or not clean_message:
        raise NotifyError("--sender and --message must be non-empty")

    now = _now()
    with _locked_state(state_path) as data:
        # Prune notices until 7 days after they expire (including resolved ones) to keep state compact.
        cutoff = now - timedelta(days=7)
        data["notices"] = [
            n for n in data["notices"]
            if (_parse_ts(n.get("expires_at")) or now) > cutoff
        ]
        for existing in data["notices"]:
            if (
                _is_active(existing, now)
                and existing.get("kind") == kind
                and existing.get("ref") == clean_ref
                and existing.get("message") == clean_message
            ):
                # Returning inside _locked_state still rewrites the file so the prune pass above persists.
                return existing, False
        notice = {
            "id": uuid.uuid4().hex[:8],
            "kind": kind,
            "ref": clean_ref,
            "sender": clean_sender,
            "message": clean_message,
            "created_at": now.isoformat(),
            "expires_at": (now + timedelta(hours=ttl_hours)).isoformat(),
            "resolved_at": None,
            "resolved_by": None,
        }
        data["notices"].append(notice)
        return notice, True


def list_notices(state_path: Path, *, include_all: bool = False) -> list[dict]:
    if not state_path.exists():
        return []
    try:
        data = json.loads(state_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise NotifyError(f"cannot read {state_path}: {exc}") from exc
    notices = data.get("notices", [])
    if include_all:
        return list(notices)
    now = _now()
    return [n for n in notices if _is_active(n, now)]


def resolve_notices(
    state_path: Path,
    *,
    notice_id: str | None = None,
    ref: str | None = None,
    resolved_by: str | None = None,
) -> list[dict]:
    clean_id = notice_id.strip() if notice_id else None
    clean_ref = ref.strip() if ref else None
    if not clean_id and not clean_ref:
        raise NotifyError("provide --id or --ref to resolve")
    if not state_path.exists():
        return []
    now = _now()
    resolved: list[dict] = []
    with _locked_state(state_path) as data:
        for n in data["notices"]:
            if not _is_active(n, now):
                continue
            if clean_id and n.get("id") != clean_id:
                continue
            if clean_ref and n.get("ref") != clean_ref:
                continue
            n["resolved_at"] = now.isoformat()
            n["resolved_by"] = resolved_by.strip() if resolved_by else None
            resolved.append(n)
    return resolved


def _agent_is_alive(entry: dict, now: datetime) -> bool:
    if not entry.get("updated_at"):
        return True
    try:
        import agent_names
    except ImportError:
        scripts_dir = str(Path(__file__).resolve().parent)
        if scripts_dir not in sys.path:
            sys.path.insert(0, scripts_dir)
        import agent_names
    try:
        normalized = {"issues": entry.get("issues") or [], "updated_at": entry["updated_at"]}
        return agent_names.alive(normalized, now)
    except (KeyError, ValueError):
        return False


def list_peers(names_state_path: Path, *, exclude_session: str | None = None) -> list[dict]:
    if not names_state_path.exists():
        return []
    try:
        data = json.loads(names_state_path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        raise NotifyError(f"cannot read {names_state_path}: {exc}") from exc
    entries = data.get("reservations") or data.get("agents") or []
    if isinstance(entries, dict):
        entries = list(entries.values())
    now = _now()
    peers = []
    for entry in entries:
        if not isinstance(entry, dict):
            continue
        if not _agent_is_alive(entry, now):
            continue
        session = entry.get("session") or ""
        if exclude_session and session == exclude_session:
            continue
        peers.append(
            {
                "name": entry.get("name"),
                "model": entry.get("model"),
                "harness": entry.get("harness"),
                "session": session,
                "issues": entry.get("issues") or [],
            }
        )
    return peers


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_post = sub.add_parser("post", help="Post a shared notice for other working agents")
    p_post.add_argument("--sender", required=True, help="Agent name (e.g. 'Mihaloğlu Ali Bey')")
    p_post.add_argument("--kind", default="blocker", choices=VALID_KINDS, help="Notice kind")
    p_post.add_argument("--ref", help="Related PR or issue (e.g. '#1118')")
    p_post.add_argument("--message", required=True, help="Concise notice text")
    p_post.add_argument("--ttl-hours", type=int, default=DEFAULT_TTL_HOURS, help="Expiry in hours (default 24)")
    p_post.add_argument("--json", action="store_true", help="Emit JSON output")

    p_list = sub.add_parser("list", help="List active shared notices")
    p_list.add_argument("--all", action="store_true", help="Include resolved and expired notices")
    p_list.add_argument("--json", action="store_true", help="Emit JSON output")

    p_res = sub.add_parser("resolve", help="Mark matching notice(s) resolved")
    p_res.add_argument("--id", dest="notice_id", help="Notice ID to resolve")
    p_res.add_argument("--ref", help="Resolve all active notices for this ref (e.g. '#1118')")
    p_res.add_argument("--by", dest="resolved_by", help="Agent name resolving the notice")
    p_res.add_argument("--json", action="store_true", help="Emit JSON output")

    p_peers = sub.add_parser("peers", help="List currently reserved working agents")
    p_peers.add_argument("--exclude-session", help="Omit this session ID")
    p_peers.add_argument("--json", action="store_true", help="Emit JSON output")

    return parser


def main(argv: list[str] | None = None, env: dict[str, str] | None = None) -> int:
    env_map = os.environ if env is None else env
    args = build_parser().parse_args(argv)
    try:
        state_path = default_state_path(env_map)
        if args.cmd == "post":
            notice, created = post_notice(
                state_path,
                sender=args.sender,
                kind=args.kind,
                message=args.message,
                ref=args.ref,
                ttl_hours=args.ttl_hours,
            )
            if args.json:
                print(json.dumps({"created": created, "notice": notice}, ensure_ascii=False))
            else:
                tag = "posted" if created else "already active"
                ref_part = f" ({notice['ref']})" if notice.get("ref") else ""
                print(f"[{tag}] {notice['id']} [{notice['kind']}]{ref_part} {notice['sender']}: {notice['message']}")
            return 0

        if args.cmd == "list":
            notices = list_notices(state_path, include_all=args.all)
            if args.json:
                print(json.dumps({"notices": notices}, ensure_ascii=False))
            elif not notices:
                print("No active agent notices.")
            else:
                now = _now()
                for n in notices:
                    ref_part = f" ({n['ref']})" if n.get("ref") else ""
                    if n.get("resolved_at"):
                        status = "resolved"
                    elif _is_active(n, now):
                        status = "active"
                    else:
                        status = "expired"
                    print(f"{n['id']} [{n['kind']}/{status}]{ref_part} {n['sender']}: {n['message']}")
            return 0

        if args.cmd == "resolve":
            resolved = resolve_notices(
                state_path,
                notice_id=args.notice_id,
                ref=args.ref,
                resolved_by=args.resolved_by,
            )
            if args.json:
                print(json.dumps({"resolved": resolved}, ensure_ascii=False))
            elif not resolved:
                print("No matching active notices to resolve.")
            else:
                for n in resolved:
                    print(f"[resolved] {n['id']} ({n.get('ref') or '-'}): {n['message']}")
            return 0 if resolved else 1

        if args.cmd == "peers":
            names_path = default_state_path(env_map, relative=NAMES_STATE_RELATIVE, env_key="AGENT_NAMES_STATE")
            peers = list_peers(names_path, exclude_session=args.exclude_session)
            if args.json:
                print(json.dumps({"peers": peers}, ensure_ascii=False))
            elif not peers:
                print("No active peer agents.")
            else:
                for p in peers:
                    issues = ", ".join(f"#{i}" for i in p["issues"]) if p["issues"] else "-"
                    print(f"{p['name'] or '-'} ({p['model'] or '-'}) {p['harness']}/{p['session']} [{issues}]")
            return 0
    except NotifyError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
