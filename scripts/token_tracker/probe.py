"""Live canary probe for verifying provider quota and responsiveness.

Sends a minimal non-interactive prompt via the CLI templates configured in
``config/engineering-harness/launchers.json`` to verify whether a provider/model
still accepts requests. Uses no SQLite database; optional caching uses a small
local JSON file (0600) or runs completely statelessly when ``cache_path=None``.
"""
from __future__ import annotations

from datetime import datetime, timedelta, timezone, tzinfo
from functools import partial
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from typing import Any, Callable, Dict, List, Optional, Tuple
import uuid
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_LAUNCHERS_PATH = REPO_ROOT / "config" / "engineering-harness" / "launchers.json"

# Quota/rate-limit wording, taken from the installed CLIs and provider docs:
#   Claude  : "You've hit your session|weekly|Opus|Sonnet|fast|monthly spend limit",
#             "You're out of extra usage|usage credits", "Credit balance too low",
#             {"type":"rate_limit_error"}
#   Codex   : "You've hit your usage limit ... try again at ...", "Usage limit
#             reached", "Your included usage is exhausted", "usage_limit_reached"
#   Gemini  : "You have exhausted your capacity on this model. Your quota will
#             reset after 2s", RESOURCE_EXHAUSTED, QUOTA_EXHAUSTED,
#             RATE_LIMIT_EXCEEDED, MODEL_CAPACITY_EXHAUSTED
#   OpenCode: "Free usage limit reached", insufficient_quota, rate_limit_exceeded
RATE_LIMIT_RE = re.compile(
    r"hit your (?:[\w']+ ){0,3}limit|usage limit (?:reached|exceeded)|"
    r"usage_limit_reached|included usage is exhausted|"
    r"out of (?:extra )?usage|credit balance (?:is )?too low|workspace credit limit|"
    r"rate[_ ]limit(?:_error|_exceeded)?|"
    r"quota(?: has been)? (?:exceeded|reached|exhausted)|quota[_ ]exhausted|"
    r"quota will reset|exhausted your capacity|(?:model_)?capacity_exhausted|"
    r"resource[_ ]exhausted|insufficient[_ ]quota|too many requests|"
    r"(?:status[: ]*|\bhttp )429\b",
    re.IGNORECASE,
)

DEFAULT_PROBE_MODELS: Dict[str, str] = {
    "claude": "claude-haiku-5-5",
    "codex": "gpt-6.1-sol",
    "gemini": "gemini-3.8-flash",
    "antigravity": "gemini-4-neon-low",
}

DEFAULT_PROBE_PROMPT = "Reply with OK"
DEFAULT_PROBE_TTL_SECONDS = 300
DEFAULT_PROBE_TIMEOUT_SECONDS = 20.0
DEFAULT_PROBE_IDLE_TIMEOUT_SECONDS = 0
INACTIVE_TIMEOUT_REASON = "inactive_timeout"
CACHE_FRESHNESS_SECONDS = 3600

ProbeRunner = Callable[[List[str], float], Tuple[int, str, str]]


def default_probe_cache_path() -> Path:
    return REPO_ROOT / ".agents" / "local" / "probe_cache.json"


def default_probe_activity_path() -> Path:
    return REPO_ROOT / ".agents" / "local" / "probe_activity.json"


def write_json_0600(path: Path, payload: Dict[str, Any]) -> None:
    """Atomically write JSON with a unique 0600 temp file (zero SQLite)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.parent / f".{path.name}.{os.getpid()}.{uuid.uuid4().hex[:8]}.tmp"
    try:
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump(payload, handle, indent=2, sort_keys=True)
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)
    except Exception:
        try:
            tmp.unlink(missing_ok=True)
        except OSError:
            pass
        raise


def read_probe_activity(activity_path: Optional[Path]) -> Optional[Dict[str, Any]]:
    if not activity_path or not activity_path.is_file():
        return None
    try:
        data = json.loads(activity_path.read_text(encoding="utf-8"))
        return dict(data) if isinstance(data, dict) else None
    except (OSError, ValueError):
        return None


def touch_probe_activity(
    activity_path: Optional[Path],
    *,
    active: bool = True,
    reason: str = "activity",
    now: Optional[datetime] = None,
) -> Dict[str, Any]:
    """Record activation or user/coordinator activity so detection stays awake."""
    ts = (now or datetime.now(timezone.utc)).isoformat()
    payload: Dict[str, Any] = {
        "schema_version": 1,
        "active": bool(active),
        "last_activity_at": ts,
        "reason": reason,
    }
    if activity_path is not None:
        write_json_0600(activity_path, payload)
    return payload


def deactivate_probe(
    activity_path: Optional[Path],
    *,
    reason: str = "manual_deactivate",
    now: Optional[datetime] = None,
) -> Dict[str, Any]:
    """Mark token expiration detection dormant until an explicit activation arrives."""
    existing = read_probe_activity(activity_path) or {}
    ts = (now or datetime.now(timezone.utc)).isoformat()
    payload: Dict[str, Any] = {
        "schema_version": 1,
        "active": False,
        "last_activity_at": existing.get("last_activity_at") or ts,
        "deactivated_at": ts,
        "reason": reason,
    }
    if activity_path is not None:
        write_json_0600(activity_path, payload)
    return payload


def detection_window_state(
    activity_path: Optional[Path],
    *,
    idle_timeout_seconds: Optional[int] = DEFAULT_PROBE_IDLE_TIMEOUT_SECONDS,
    now: Optional[datetime] = None,
) -> Dict[str, Any]:
    """Return whether token expiration detection is currently active or dormant."""
    current = read_probe_activity(activity_path)
    if current is None:
        return {"active": True, "dormant": False, "reason": "no_activity_state"}
    if current.get("active") is False:
        return {
            "active": False,
            "dormant": True,
            "reason": str(current.get("reason") or "deactivated"),
            "last_activity_at": current.get("last_activity_at"),
        }
    if idle_timeout_seconds is not None and idle_timeout_seconds > 0:
        last_dt = _parse_iso_utc(current.get("last_activity_at"))
        ref_now = now or datetime.now(timezone.utc)
        if last_dt is not None:
            idle_sec = (ref_now - last_dt).total_seconds()
            if idle_sec >= idle_timeout_seconds:
                deactivate_probe(activity_path, reason=INACTIVE_TIMEOUT_REASON, now=ref_now)
                return {
                    "active": False,
                    "dormant": True,
                    "reason": INACTIVE_TIMEOUT_REASON,
                    "idle_seconds": int(idle_sec),
                    "last_activity_at": current.get("last_activity_at"),
                }
            return {
                "active": True,
                "dormant": False,
                "reason": str(current.get("reason") or "active"),
                "idle_seconds": int(idle_sec),
                "last_activity_at": current.get("last_activity_at"),
            }
    return {"active": True, "dormant": False, "reason": str(current.get("reason") or "active")}


_RESET_DURATION_RE = re.compile(
    r"(?:resets?|retry|try again)(?:[- ]after)?(?: in|:)?\s+"
    r"(?:(?P<d>\d+)\s*d(?:ays?)?(?![A-Za-z])\s*)?(?:(?P<h>\d+)\s*h(?:ours?|rs?)?(?![A-Za-z])\s*)?"
    r"(?:(?P<m>\d+)\s*m(?:in(?:ute)?s?)?(?![A-Za-z])\s*)?"
    r"(?:(?P<s>\d+(?:\.\d+)?)\s*s(?:ec(?:ond)?s?)?(?![A-Za-z]))?",
    re.IGNORECASE,
)
_RETRY_AFTER_SECONDS_RE = re.compile(r"retry[-_ ]after[\"': =]+(\d+)\b", re.IGNORECASE)
_RESET_ABSOLUTE_RE = re.compile(
    r"(?:resets?|reset_at|resetAt)(?: at|[\"':= ]+)\s*(\d{4}-\d{2}-\d{2}T[0-9:.]+(?:Z|[+-]\d{2}:?\d{2})?)",
    re.IGNORECASE,
)


_MONTHS = {m: i for i, m in enumerate(
    ("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"), start=1)}
_TZ = r"(?:\s*\((?P<tz>[A-Za-z_]+/[A-Za-z_/+-]+|UTC)\))?"
_CLOCK = r"(?P<hour>\d{1,2})(?::(?P<min>\d{2}))?\s*(?P<ampm>am|pm)"
_RESET_CALENDAR_RE = re.compile(
    r"(?:resets?(?:\s+on)?|try again at)\s+(?P<mon>[A-Za-z]{3,9})\.?\s+(?P<day>\d{1,2})(?:st|nd|rd|th)?"
    r"(?:,?\s+(?P<year>\d{4}))?"
    r"(?:,?\s+(?:at\s+)?" + _CLOCK.replace("(?P<ampm>am|pm)", "(?P<ampm>am|pm)?") + r")?" + _TZ,
    re.IGNORECASE,
)
_WEEKDAYS = ("mon", "tue", "wed", "thu", "fri", "sat", "sun")
_RESET_WEEKDAY_RE = re.compile(
    r"resets?\s+(?:on\s+)?(?P<wd>mon|tue|wed|thu|fri|sat|sun)[a-z]*\.?,?\s+(?:at\s+)?" + _CLOCK + _TZ,
    re.IGNORECASE,
)
_RESET_CLOCK_RE = re.compile(r"(?:resets?|try again at)\s+(?:at\s+)?" + _CLOCK + _TZ, re.IGNORECASE)


def _zone(match: "re.Match[str]", base: datetime) -> tzinfo:
    zone: tzinfo = base.astimezone().tzinfo or timezone.utc
    if match.group("tz"):
        try:
            zone = ZoneInfo(match.group("tz"))
        except (ZoneInfoNotFoundError, ValueError):
            pass
    return zone


def _hour_of(match: "re.Match[str]") -> int:
    hour = int(match.group("hour") or 0)
    ampm = (match.group("ampm") or "").lower()
    if ampm == "pm" and hour < 12:
        hour += 12
    elif ampm == "am" and hour == 12:
        hour = 0
    return hour


def _parse_calendar_reset(text: str, base: datetime) -> Optional[str]:
    """Parse reset wall-clock text that carries no full date.

    Understands "resets Nov 30, 1am", "try again at Dec 11th, 2026 3:42 PM",
    "resets Mon 12:00am" and "resets 7pm (Europe/Sofia)". Without a year the
    current one is used, or the next when that moment has already passed;
    a weekday or bare time means the next occurrence. The zone is the explicit
    ``(Region/City)`` suffix, else the machine's local zone.
    """
    match = _RESET_CALENDAR_RE.search(text)
    if match:
        month = _MONTHS.get(match.group("mon")[:3].lower())
        if month is not None:
            zone = _zone(match, base)
            local_now = base.astimezone(zone)
            years = (
                [int(match.group("year"))]
                if match.group("year")
                else range(local_now.year, local_now.year + 5)
            )
            for year in years:
                try:
                    candidate = datetime(year, month, int(match.group("day")), _hour_of(match),
                                         int(match.group("min") or 0), tzinfo=zone)
                except ValueError:
                    continue
                if candidate > local_now:
                    return candidate.astimezone(timezone.utc).isoformat()
            return None
    match = _RESET_WEEKDAY_RE.search(text)
    if match:
        zone = _zone(match, base)
        local_now = base.astimezone(zone)
        ahead = (_WEEKDAYS.index(match.group("wd").lower()[:3]) - local_now.weekday()) % 7
        candidate = (local_now + timedelta(days=ahead)).replace(
            hour=_hour_of(match), minute=int(match.group("min") or 0), second=0, microsecond=0)
        if candidate <= local_now:
            candidate += timedelta(days=7)
        return candidate.astimezone(timezone.utc).isoformat()
    match = _RESET_CLOCK_RE.search(text)
    if match:
        zone = _zone(match, base)
        local_now = base.astimezone(zone)
        candidate = local_now.replace(hour=_hour_of(match), minute=int(match.group("min") or 0), second=0, microsecond=0)
        if candidate <= local_now:
            candidate += timedelta(days=1)
        return candidate.astimezone(timezone.utc).isoformat()
    return None


def parse_reset_at(text: str, now: Optional[datetime] = None) -> Optional[str]:
    """Return the provider-reported reset instant (UTC ISO) found in error text, if any.

    Understands "Resets in 68h53m26s", "retry after 120 seconds" and an absolute
    ISO timestamp after "resets at" / "reset_at".
    """
    if not text:
        return None
    base = now or datetime.now(timezone.utc)
    absolute = _RESET_ABSOLUTE_RE.search(text)
    if absolute:
        raw = absolute.group(1)
        parsed = _parse_iso_utc(raw if raw.endswith("Z") or "+" in raw[10:] or "-" in raw[10:] else raw + "Z")
        if parsed is not None and parsed > base:
            return parsed.isoformat()
    for match in _RESET_DURATION_RE.finditer(text):
        parts = {k: v for k, v in match.groupdict().items() if v}
        if not parts:
            continue
        delta = timedelta(
            days=int(parts.get("d", 0)), hours=int(parts.get("h", 0)),
            minutes=int(parts.get("m", 0)), seconds=float(parts.get("s", 0)),
        )
        if delta.total_seconds() > 0:
            return (base + delta).isoformat()
    seconds = _RETRY_AFTER_SECONDS_RE.search(text)
    if seconds and int(seconds.group(1)) > 0:
        return (base + timedelta(seconds=int(seconds.group(1)))).isoformat()
    return _parse_calendar_reset(text, base)


def is_quota_error_text(text: str) -> bool:
    """Return True when CLI output indicates a quota/rate-limit failure."""
    return bool(text and RATE_LIMIT_RE.search(text))


def load_launchers(path: Optional[Path] = None) -> Dict[str, Any]:
    target = Path(path).resolve() if path else DEFAULT_LAUNCHERS_PATH
    if not target.is_file():
        return {}
    data = json.loads(target.read_text(encoding="utf-8"))
    launchers = data.get("launchers") if isinstance(data, dict) else None
    return launchers if isinstance(launchers, dict) else {}


def build_probe_argv(
    provider: str,
    model: str,
    *,
    launchers_path: Optional[Path] = None,
    prompt: str = DEFAULT_PROBE_PROMPT,
) -> List[str]:
    """Render argv for a minimal non-interactive canary probe."""
    canon = provider.strip().lower()
    entry = load_launchers(launchers_path).get(canon)
    if not isinstance(entry, dict) or not isinstance(entry.get("argv"), list):
        raise ValueError(f"No CLI launcher template configured for provider '{provider}'")
    substitutions = {"prompt": prompt, "model": model, "effort": "low"}
    return [str(token).format(**substitutions) for token in entry["argv"]]


def _default_runner(
    argv: List[str],
    timeout_seconds: float,
    *,
    cwd: Optional[Path] = None,
) -> Tuple[int, str, str]:
    completed = subprocess.run(
        argv,
        cwd=cwd or Path(tempfile.gettempdir()),
        capture_output=True,
        text=True,
        timeout=timeout_seconds,
        check=False,
    )
    return completed.returncode, completed.stdout or "", completed.stderr or ""


def _parse_iso_utc(raw: Optional[str]) -> Optional[datetime]:
    if not raw:
        return None
    try:
        dt = datetime.fromisoformat(str(raw).replace("Z", "+00:00"))
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.astimezone(timezone.utc)
    except ValueError:
        return None


def read_probe_cache(cache_path: Optional[Path]) -> Dict[str, Dict[str, Any]]:
    """Load cached probe results from JSON without touching any database."""
    if not cache_path or not cache_path.is_file():
        return {}
    try:
        data = json.loads(cache_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}
    providers = data.get("providers") if isinstance(data, dict) else None
    if not isinstance(providers, dict):
        return {}
    return {str(k).lower(): dict(v) for k, v in providers.items() if isinstance(v, dict)}


def _write_probe_cache(cache_path: Optional[Path], provider: str, record: Dict[str, Any]) -> None:
    if not cache_path:
        return
    current = read_probe_cache(cache_path)
    current[provider] = dict(record)
    write_json_0600(cache_path, {"schema_version": 1, "providers": current})


def _extract_payload_errors(payload: dict[str, Any]) -> Tuple[bool, List[str]]:
    err_obj = payload.get("error")
    is_err = bool(
        payload.get("is_error")
        or err_obj
        or str(payload.get("type") or "").lower() in ("error", "turn.failed")
    )
    if not is_err:
        return False, []
    err_bits: List[str] = []
    for k in ("error", "result", "message"):
        val = payload.get(k)
        if isinstance(val, str) and val:
            err_bits.append(val)
        elif isinstance(val, dict):
            msg = val.get("message")
            if isinstance(msg, str) and msg:
                err_bits.append(msg)
    return True, err_bits


def _extract_json_error_flag(stdout: str) -> Tuple[bool, str]:
    """Detect structured JSON or multi-line JSONL error responses even on exit 0."""
    stripped = stdout.strip()
    if not stripped.startswith("{"):
        return False, ""
    objects: List[dict[str, Any]] = []
    try:
        parsed = json.loads(stripped)
        if isinstance(parsed, dict):
            objects.append(parsed)
    except json.JSONDecodeError:
        for line in stripped.splitlines():
            part = line.strip()
            if not part.startswith("{"):
                continue
            try:
                parsed = json.loads(part)
            except json.JSONDecodeError:
                continue
            if isinstance(parsed, dict):
                objects.append(parsed)
    all_bits: List[str] = []
    found_err = False
    for obj in objects:
        is_err, bits = _extract_payload_errors(obj)
        if is_err:
            found_err = True
            all_bits.extend(bits)
    return found_err, " ".join(all_bits)


def probe_provider(
    provider: str,
    *,
    model: Optional[str] = None,
    launchers_path: Optional[Path] = None,
    cache_path: Optional[Path] = None,
    activity_path: Optional[Path] = None,
    idle_timeout_seconds: Optional[int] = None,
    activate: bool = False,
    ttl_seconds: int = DEFAULT_PROBE_TTL_SECONDS,
    force: bool = False,
    timeout_seconds: float = DEFAULT_PROBE_TIMEOUT_SECONDS,
    runner: Optional[ProbeRunner] = None,
) -> Dict[str, Any]:
    """Send a minimal live message to ``provider``; stops after inactivity until activated."""
    canon = provider.strip().lower()
    chosen_model = (model or DEFAULT_PROBE_MODELS.get(canon) or "default").strip()
    now = datetime.now(timezone.utc)

    if activate:
        touch_probe_activity(activity_path, active=True, reason="explicit_activate", now=now)
    elif idle_timeout_seconds is not None and not force:
        win = detection_window_state(activity_path, idle_timeout_seconds=idle_timeout_seconds, now=now)
        if win["dormant"]:
            return {
                "provider": canon,
                "model": chosen_model,
                "status": "DORMANT",
                "healthy": False,
                "cached": False,
                "probed": False,
                "dormant": True,
                "reason": win["reason"],
                "last_activity_at": win.get("last_activity_at"),
            }

    if not force and cache_path is not None:
        cached_entry = read_probe_cache(cache_path).get(canon)
        # Zero-token check: a recorded quota failure stays valid until the
        # provider-reported reset instant. Without a parseable reset_at this
        # falls through to the TTL check below, which re-probes when stale.
        if cached_entry and str(cached_entry.get("status") or "").upper() == "EXHAUSTED":
            reset_dt = _parse_iso_utc(cached_entry.get("reset_at"))
            if reset_dt is not None and reset_dt > now:
                return {
                    **cached_entry,
                    "provider": canon,
                    "model": chosen_model,
                    "status": "EXHAUSTED",
                    "healthy": False,
                    "cached": True,
                    "probed": False,
                    "reason": "reset_pending",
                }
        if cached_entry:
            snap_status = str(cached_entry.get("status") or "").upper()
            obs_dt = _parse_iso_utc(cached_entry.get("observed_at"))
            if (
                ttl_seconds > 0
                and obs_dt is not None
                and (now - obs_dt) < timedelta(seconds=ttl_seconds)
            ):
                return {
                    **cached_entry,
                    "provider": canon,
                    "model": chosen_model,
                    "status": snap_status,
                    "healthy": snap_status == "HEALTHY",
                    "cached": True,
                    "probed": False,
                    "reason": "ttl_cache",
                }

    try:
        argv = build_probe_argv(canon, chosen_model, launchers_path=launchers_path)
    except ValueError as exc:
        return {
            "provider": canon,
            "model": chosen_model,
            "status": "UNAVAILABLE",
            "healthy": False,
            "cached": False,
            "probed": False,
            "reason": "missing_launcher",
            "detail": str(exc),
        }

    if runner is None and argv and shutil.which(argv[0]) is None:
        # Zero-token check: the CLI binary is not installed.
        return {
            "provider": canon,
            "model": chosen_model,
            "status": "UNAVAILABLE",
            "healthy": False,
            "cached": False,
            "probed": False,
            "reason": "cli_not_installed",
            "detail": f"{argv[0]} not found on PATH",
        }

    if runner is None:
        # Codex requires a trusted repository as its working directory. Other
        # provider CLIs should stay outside the repository so project-specific
        # instructions and setup cannot affect a quota-only canary.
        runner_cwd = REPO_ROOT if canon == "codex" else Path(tempfile.gettempdir())
        exec_runner = partial(_default_runner, cwd=runner_cwd)
    else:
        exec_runner = runner
    try:
        returncode, stdout, stderr = exec_runner(argv, timeout_seconds)
    except FileNotFoundError as exc:
        return {
            "provider": canon,
            "model": chosen_model,
            "status": "UNAVAILABLE",
            "healthy": False,
            "cached": False,
            "probed": False,
            "reason": "cli_not_installed",
            "detail": str(exc),
        }
    except subprocess.TimeoutExpired:
        return {
            "provider": canon,
            "model": chosen_model,
            "status": "ERROR",
            "healthy": False,
            "cached": False,
            "probed": True,
            "reason": "probe_timeout",
            "detail": f"Timed out after {timeout_seconds}s",
        }

    combined = "\n".join(part for part in (stdout.strip(), stderr.strip()) if part).strip()
    json_is_error, json_err_text = _extract_json_error_flag(stdout)
    error_surface = "\n".join(part for part in (json_err_text.strip(), combined) if part).strip()
    now_iso = now.isoformat()

    # Cache definitive quota and healthy results only. Generic errors include
    # refreshable auth failures: keep them transient so a later dispatcher retry
    # can observe credentials that were reloaded after this probe.
    if is_quota_error_text(error_surface):
        result = {
            "provider": canon,
            "model": chosen_model,
            "status": "EXHAUSTED",
            "healthy": False,
            "cached": False,
            "probed": True,
            "source": "live_probe",
            "observed_at": now_iso,
            "reason": "quota_error",
            "detail": error_surface[:240],
            "reset_at": parse_reset_at(error_surface, now),
        }
        _write_probe_cache(cache_path, canon, result)
        return result

    if returncode == 0 and not json_is_error and combined:
        result = {
            "provider": canon,
            "model": chosen_model,
            "status": "HEALTHY",
            "healthy": True,
            "cached": False,
            "probed": True,
            "source": "live_probe",
            "observed_at": now_iso,
            "reason": "probe_succeeded",
            "detail": combined[:120],
        }
        _write_probe_cache(cache_path, canon, result)
        return result

    return {
        "provider": canon,
        "model": chosen_model,
        "status": "ERROR",
        "healthy": False,
        "cached": False,
        "probed": True,
        "source": "live_probe",
        "observed_at": now_iso,
        "reason": f"probe_exit_{returncode}" if returncode != 0 else "empty_or_error_response",
        "detail": error_surface[:240],
    }


def probe_all_providers(
    *,
    providers: Optional[List[str]] = None,
    launchers_path: Optional[Path] = None,
    cache_path: Optional[Path] = None,
    activity_path: Optional[Path] = None,
    idle_timeout_seconds: Optional[int] = None,
    activate: bool = False,
    ttl_seconds: int = DEFAULT_PROBE_TTL_SECONDS,
    force: bool = False,
    timeout_seconds: float = DEFAULT_PROBE_TIMEOUT_SECONDS,
    runner: Optional[ProbeRunner] = None,
) -> Dict[str, Dict[str, Any]]:
    """Run ``probe_provider`` across all requested or default providers."""
    targets = providers or list(DEFAULT_PROBE_MODELS.keys())
    now = datetime.now(timezone.utc)
    if activate:
        touch_probe_activity(activity_path, active=True, reason="explicit_activate", now=now)
    elif idle_timeout_seconds is not None and not force:
        win = detection_window_state(activity_path, idle_timeout_seconds=idle_timeout_seconds, now=now)
        if win["dormant"]:
            return {
                p: {
                    "provider": p,
                    "model": DEFAULT_PROBE_MODELS.get(p, "default"),
                    "status": "DORMANT",
                    "healthy": False,
                    "cached": False,
                    "probed": False,
                    "dormant": True,
                    "reason": win["reason"],
                    "last_activity_at": win.get("last_activity_at"),
                }
                for p in targets
            }
    return {
        p: probe_provider(
            p,
            launchers_path=launchers_path,
            cache_path=cache_path,
            activity_path=activity_path,
            idle_timeout_seconds=None,
            activate=False,
            ttl_seconds=ttl_seconds,
            force=force,
            timeout_seconds=timeout_seconds,
            runner=runner,
        )
        for p in targets
    }


def apply_probe_results(
    health: Dict[str, Any],
    probe_results: Optional[Dict[str, Dict[str, Any]]] = None,
    *,
    cache_path: Optional[Path] = None,
    max_age_seconds: int = CACHE_FRESHNESS_SECONDS,
) -> Dict[str, Any]:
    """Merge live probe outcomes (or fresh cached probes) into a health dict in memory."""
    merged = json.loads(json.dumps(health or {"status": "HEALTHY", "providers": {}}))
    providers = merged.setdefault("providers", {})
    source_map: Dict[str, Dict[str, Any]] = {}
    if cache_path is not None:
        source_map.update(read_probe_cache(cache_path))
    if probe_results:
        source_map.update({str(k).lower(): v for k, v in probe_results.items() if isinstance(v, dict)})

    now = datetime.now(timezone.utc)
    for name, res in source_map.items():
        status = str(res.get("status") or "").upper()
        if status not in ("HEALTHY", "EXHAUSTED", "ERROR", "UNAVAILABLE"):
            continue
        obs_dt = _parse_iso_utc(res.get("observed_at"))
        if obs_dt is not None and max_age_seconds > 0 and (now - obs_dt) > timedelta(seconds=max_age_seconds):
            continue
        entry = providers.setdefault(name, {"status": status, "burn": {}})
        # Preserve hard monetary spend exhaustion (e.g. copilot API USD budget cap)
        if status == "HEALTHY" and name == "copilot" and entry.get("status") == "EXHAUSTED":
            continue
        entry["status"] = status
        entry["status_basis"] = "probe"
        entry["probe_observed_at"] = res.get("observed_at")
        entry["probe_reason"] = res.get("reason")
        if status == "EXHAUSTED" and res.get("reset_at") and not entry.get("reset_at"):
            entry["reset_at"] = res.get("reset_at")
            entry["reset_source"] = "provider_reported"

    statuses = {str(info.get("status", "HEALTHY")).upper() for info in providers.values() if isinstance(info, dict)}
    if "EXHAUSTED" in statuses:
        merged["status"] = "EXHAUSTED"
    elif "THROTTLED" in statuses:
        merged["status"] = "THROTTLED"
    else:
        merged["status"] = "HEALTHY"
    return merged
