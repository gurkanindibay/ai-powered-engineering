"""Collector for Claude Code JSONL logs (~/.claude/projects/*/*.jsonl)."""
from __future__ import annotations

from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
from typing import Any, Dict, Optional

from .base import BaseCollector
from ..ledger import TokenLedger, normalize_iso_utc
from ..probe import RATE_LIMIT_RE

FALLBACK_RATE_LIMIT_RESET_HOURS = 24


def _parse_utc(raw: str) -> Optional[datetime]:
    try:
        dt = datetime.fromisoformat(str(raw).replace("Z", "+00:00"))
        if dt.tzinfo is None:
            dt = dt.replace(tzinfo=timezone.utc)
        return dt.astimezone(timezone.utc)
    except ValueError:
        return None


def _extract_claude_error_text(data: dict[str, Any], msg: Any) -> str:
    parts: list[str] = []
    for candidate in (data.get("error"), data.get("content")):
        if isinstance(candidate, str):
            parts.append(candidate)
    if isinstance(msg, dict):
        content = msg.get("content")
        if isinstance(content, str):
            parts.append(content)
        elif isinstance(content, list):
            for block in content:
                if isinstance(block, dict) and isinstance(block.get("text"), str):
                    parts.append(block["text"])
    return " ".join(parts)


class ClaudeCollector(BaseCollector):
    def __init__(self, ledger: TokenLedger):
        super().__init__(ledger, "claude")

    def collect(self, source_override: Optional[Path] = None) -> Dict[str, Any]:
        base_dir = Path(source_override or (Path.home() / ".claude" / "projects")).resolve()
        new_events = 0
        files_scanned = 0

        if not base_dir.exists():
            return {"provider": "claude", "files_scanned": 0, "new_events": 0}

        jsonl_files = sorted(base_dir.rglob("*.jsonl"), key=lambda p: (p.stat().st_mtime, str(p)))
        now_utc = datetime.now(timezone.utc)
        latest_limit: Optional[tuple[datetime, str, Optional[str], str]] = None
        latest_usage_dt: Optional[datetime] = None
        for file_path in jsonl_files:
            files_scanned += 1
            str_path = str(file_path)
            offset = self.get_cursor(str_path)

            try:
                file_size = file_path.stat().st_size
                if offset > file_size:
                    # File was truncated or rotated
                    offset = 0

                last_valid_offset = offset
                with open(file_path, "r", encoding="utf-8", errors="replace") as f:
                    f.seek(offset)
                    line_no = 0
                    while True:
                        line_start = f.tell()
                        line = f.readline()
                        if not line:
                            break
                        if not line.endswith("\n"):
                            # Unterminated trailing line (partially written); stop and resume later
                            f.seek(line_start)
                            break
                        last_valid_offset = f.tell()
                        line_no += 1
                        line_str = line.strip()
                        if not line_str:
                            continue

                        try:
                            data = json.loads(line_str)
                        except json.JSONDecodeError:
                            continue

                        msg = data.get("message")
                        timestamp = str(data.get("timestamp") or "").strip()
                        if not timestamp:
                            timestamp = now_utc.isoformat()
                        obs_dt = _parse_utc(timestamp) or now_utc
                        if data.get("isApiErrorMessage") or data.get("error") == "rate_limit":
                            err_text = _extract_claude_error_text(data, msg)
                            if RATE_LIMIT_RE.search(err_text) or data.get("error") == "rate_limit":
                                model_name = str((msg.get("model") if isinstance(msg, dict) else None) or "claude-opus-5-5")
                                explicit_reset = data.get("reset_at") or data.get("resetAt")
                                reset_iso = (
                                    normalize_iso_utc(str(explicit_reset))
                                    if explicit_reset
                                    else (obs_dt + timedelta(hours=FALLBACK_RATE_LIMIT_RESET_HOURS)).isoformat()
                                )
                                reset_dt = _parse_utc(reset_iso)
                                # Ignore stale historical rate limits already past expiry
                                if reset_dt is not None and reset_dt > now_utc:
                                    if latest_limit is None or obs_dt >= latest_limit[0]:
                                        latest_limit = (obs_dt, model_name, reset_iso, timestamp)
                        if not isinstance(msg, dict):
                            continue
                        usage = msg.get("usage")
                        if not isinstance(usage, dict):
                            continue

                        session_id = str(data.get("sessionId") or file_path.stem)
                        # Key on message.id (or requestId) to avoid duplicate counting of multi-block turns
                        msg_id = msg.get("id") or data.get("requestId")
                        if msg_id:
                            source_key = f"claude:{session_id}:{msg_id}"
                        else:
                            uuid_val = str(data.get("uuid") or f"line_{line_no}_{line_start}")
                            source_key = f"claude:{session_id}:{uuid_val}"

                        model = str(msg.get("model") or "claude-sonnet-5-5")

                        input_tokens = int(usage.get("input_tokens") or 0)
                        output_tokens = int(usage.get("output_tokens") or 0)
                        cache_read = int(usage.get("cache_read_input_tokens") or 0)
                        cache_write = int(usage.get("cache_creation_input_tokens") or 0)
                        output_details = usage.get("output_tokens_details") or {}
                        reasoning = int(output_details.get("thinking_tokens") or 0)

                        inserted = self.ledger.record_usage_event(
                            source_event_key=source_key,
                            recorded_at=timestamp,
                            provider="claude",
                            harness="claude_code",
                            model=model,
                            session_id=session_id,
                            input_tokens=input_tokens,
                            output_tokens=output_tokens,
                            cache_read_tokens=cache_read,
                            cache_write_tokens=cache_write,
                            reasoning_tokens=reasoning,
                            accuracy="exact",
                            billing_mode="subscription",
                        )
                        if inserted:
                            new_events += 1
                        if latest_usage_dt is None or obs_dt > latest_usage_dt:
                            latest_usage_dt = obs_dt

                    self.set_cursor(str_path, last_valid_offset)
            except OSError:
                continue

        if latest_limit is not None and (latest_usage_dt is None or latest_limit[0] >= latest_usage_dt):
            _, model_name, reset_iso, limit_ts = latest_limit
            self.ledger.record_quota_snapshot(
                provider="claude",
                model_family=self.ledger.config.resolve_model_family(model_name),
                status="EXHAUSTED",
                reset_at=reset_iso,
                source="claude_jsonl",
                observed_at=limit_ts,
            )

        return {"provider": "claude", "files_scanned": files_scanned, "new_events": new_events}
