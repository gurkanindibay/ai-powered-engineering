"""Run and issue detail, command receipts and confirmation details for the cockpit.

Everything here reads the existing command history and control state. Commands
are still validated by the console actions and acknowledged by the coordinator.
"""
from __future__ import annotations

from typing import Any

from scripts.engineering_harness import routing
from scripts.token_tracker.quotas import decimal_str, money

from .queries import read_json_safe
from .store import ConsoleError, normalize_budget_provider, utc_now_iso

_SUMMARY_KEYS = ("note", "to", "reason", "usd", "status", "require_approval")
_ACK_STATE = {"applied": "acknowledged", "deferred": "deferred", "failed": "failed"}


def _scope_label(target_type: str, target_id: Any) -> str:
    if target_type == "all":
        return "all work"
    if target_type == "issue":
        return f"issue #{target_id}"
    return f"{target_type} {target_id}"


def _target_label(issue: int | None, run_id: str | None) -> str:
    parts = ([f"issue #{issue}"] if issue is not None else []) + ([f"run {run_id}"] if run_id else [])
    return " and ".join(parts)


class RunControlsMixin:
    """Detail view and receipts, mixed into ConsoleService."""

    # --- receipts ----------------------------------------------------------

    def command_receipts(
        self, *, limit: int = 25, target_type: str | None = None, target_id: str | int | None = None,
    ) -> list[dict[str, Any]]:
        """Command history as three separate facts: accepted, acknowledged, observed."""
        commands = self.store.list_commands(limit=limit, target_type=target_type, target_id=target_id)
        return [self._receipt(command) for command in commands]

    def _receipt(self, command: dict[str, Any]) -> dict[str, Any]:
        ack = command.get("ack")
        payload = command.get("payload") or {}
        # Provider checks and review activation run inside the console and store
        # their own outcome; no coordinator step follows them.
        console_outcome = payload.get("outcome") if ack is None else None
        failure = None
        if ack:
            state = _ACK_STATE.get(ack["status"], ack["status"])
            if state == "failed":
                result = ack.get("result") or {}
                failure = result.get("error") or result.get("reason") or "no reason was recorded"
        elif console_outcome:
            state = "failed" if console_outcome == "failed" else "completed"
            if state == "failed":
                failure = payload.get("error") or payload.get("reason") or "no reason was recorded"
        else:
            state = "pending"
        return {
            "command_id": command["command_id"],
            "command": command["command"],
            "target_type": command["target_type"],
            "target_id": command["target_id"],
            "scope": _scope_label(command["target_type"], command["target_id"]),
            "actor": command["actor"],
            "transport": command["transport"],
            "summary": {key: payload[key] for key in _SUMMARY_KEYS if payload.get(key) not in (None, "")},
            "state": state,
            "accepted_at": command["created_at"],
            "acknowledged_at": ack["acknowledged_at"] if ack else None,
            "acknowledged_by": ack["executor"] if ack else None,
            "failure_reason": failure,
            "observed": self._observed_outcome(command, console_outcome),
        }

    def _observed_outcome(self, command: dict[str, Any], console_outcome: Any) -> str | None:
        """What stored state shows happened, or None when nothing shows an effect.

        An acknowledgement alone is never reported as an outcome.
        """
        name, command_id = command["command"], command["command_id"]
        result = (command.get("ack") or {}).get("result") or {}
        if console_outcome:
            return f"console recorded the outcome: {console_outcome}"
        if name in ("pause", "takeover"):
            held = self.store.db.execute("SELECT 1 FROM pauses WHERE command_id=?", (command_id,)).fetchone()
            return "this pause is in force" if held else "this pause is no longer in force"
        if name == "resume":
            key = "all" if command["target_type"] == "all" else f"{command['target_type']}:{command['target_id']}"
            held = self.store.db.execute("SELECT 1 FROM pauses WHERE scope_key=?", (key,)).fetchone()
            return "this scope is paused again" if held else "this scope has no pause of its own"
        if name == "steer":
            note = self.store.db.execute(
                "SELECT consumed_at FROM steering_notes WHERE command_id=?", (command_id,)
            ).fetchone()
            if note and note["consumed_at"]:
                return f"the note was delivered with a dispatch at {note['consumed_at']}"
            return None
        if name in ("handover", "pin") and result.get("handover_id"):
            return f"checkpoint {result['handover_id']} was {result.get('status') or 'processed'}"
        if name == "kill":
            return self._observed_kill(result)
        return None

    @staticmethod
    def _observed_kill(result: dict[str, Any]) -> str | None:
        facts: list[str] = []
        signals = result.get("process_kills") or []
        if signals:
            exited = sum(1 for item in signals if item.get("exited"))
            facts.append(f"{exited} of {len(signals)} lease process(es) exited")
        if result.get("run_cancel"):
            facts.append(f"run status is {result['run_cancel'].get('status')}")
        if result.get("t3_task_cancel_required"):
            facts.append(f"{len(result['t3_task_cancel_required'])} T3 task(s) still need cancelling")
        return "; ".join(facts) or None

    # --- detail view -------------------------------------------------------

    def work_detail(self, *, issue: int | None = None, run_id: str | None = None) -> dict[str, Any]:
        """One issue or run with the state its controls act on."""
        if (issue is None) == (not run_id):
            raise ConsoleError("detail requires exactly one of issue or run")
        target_type, target_id = ("issue", str(issue)) if issue is not None else ("run", str(run_id))
        board = self.active_board(issue=issue, run_id=run_id)
        checkpoint = None
        if issue is not None:
            work = next((item for item in board["items"] if item["issue"] == issue), None)
            envelopes = [e for e in board["handovers"] if e.get("issue") == issue]
            checkpoint = max(envelopes, key=lambda e: str(e.get("created_at") or ""), default=None)
        else:
            work = next((run for run in board["runs"] if run["run_id"] == run_id), None)
            if work is None:
                raise ConsoleError(f"unknown run: {run_id}")
        pause = self.store.is_paused(issue=issue, run_id=run_id)
        notes = [
            note for note in self.store.state_snapshot()["pending_steering"]
            if note["target_type"] == target_type and str(note["target_id"]) == target_id
        ]
        return {
            "observed_at": utc_now_iso(),
            "target_type": target_type,
            "target_id": target_id,
            "scope": _scope_label(target_type, target_id),
            "work": work,
            "pause": pause,
            # A wider pause (all work) stays in force when this scope is resumed.
            "pause_is_own_scope": bool(pause) and pause["scope_key"] == f"{target_type}:{target_id}",
            "pin": self.store.get_pin(issue=issue, run_id=run_id),
            "pending_steering": notes,
            "checkpoint": checkpoint,
            "destinations": self._handover_destinations(),
            "receipts": self.command_receipts(limit=15, target_type=target_type, target_id=target_id),
        }

    def _handover_destinations(self) -> list[dict[str, Any]]:
        registry = read_json_safe(self.registry_path) or {}
        health = self.provider_health().get("providers", {})
        destinations: dict[str, dict[str, Any]] = {}
        for target in registry.get("targets", []):
            if isinstance(target, dict) and target.get("review_only", False):
                continue
            if not isinstance(target, dict) or not target.get("provider"):
                continue
            name = str(target["provider"])
            pool = routing.canonical_provider(target)
            # The ledger status is what the handover's exhaustion check reads.
            destinations[name] = {
                "name": name, "quota_pool": pool,
                "ledger_status": health.get(pool, {}).get("status", "UNKNOWN"),
            }
        return [destinations[name] for name in sorted(destinations)]

    # --- confirmation ------------------------------------------------------

    def confirmation_for(self, action: str, payload: dict[str, Any]) -> dict[str, Any]:
        """Describe the target of an action that needs confirmation.

        The phrase names the action and its target, so a confirmation given for
        one target cannot be replayed against another.
        """
        if action == "set_budget":
            return self._budget_confirmation(payload)
        issue = payload.get("issue")
        issue = int(issue) if issue not in (None, "") else None
        run_id = str(payload.get("run_id") or "") or None
        if action == "approve":
            handover_id = str(payload.get("handover_id") or "") or None
            if issue is not None:
                label = f"issue #{issue}"
            elif run_id:
                label = f"run {run_id}"
            elif handover_id:
                label = f"handover {handover_id}"
            else:
                raise ConsoleError("approve requires --issue, --run, or --handover-id")
            return {"phrase": f"approve {label}", "title": f"Approve {label}?",
                    "details": ["Lets work that waits on an approval gate be dispatched and spend quota."]}
        if issue is None and not run_id:
            raise ConsoleError(f"{action} requires --issue or --run")
        label = _target_label(issue, run_id)
        details = self._interrupted_work(issue, run_id)
        if action == "kill":
            details.append("Stops verified worker processes, cancels the run and captures uncommitted work.")
            return {"phrase": f"kill {label}", "title": f"Kill {label}?", "details": details}
        release = bool(payload.get("release_claim", False))
        details.append("Pauses automation for this target so you can take over.")
        details.append("The issue claim will be released." if release else "The issue claim is kept.")
        suffix = " releasing its claim" if release else ""
        return {"phrase": f"takeover {label}{suffix}", "title": f"Take over {label}{suffix}?", "details": details}

    def _interrupted_work(self, issue: int | None, run_id: str | None) -> list[str]:
        board = self.active_board(issue=issue, run_id=run_id)
        details: list[str] = []
        if issue is not None:
            details.extend(
                f"{lease.get('agent_name') or lease.get('harness')} · session {lease.get('session')} · "
                f"pid {lease.get('pid') or 'unknown'} · branch {lease.get('branch') or 'unknown'} · "
                f"worktree {lease.get('worktree') or 'unknown'}"
                for lease in board["leases"]
            )
        if run_id:
            run = next((r for r in board["runs"] if r["run_id"] == run_id), None)
            details.append(f"run {run_id} · status {run['status'] if run else 'not found'}")
        return details or ["No live lease or run was found for this target."]

    def _budget_confirmation(self, payload: dict[str, Any]) -> dict[str, Any]:
        provider = normalize_budget_provider(str(payload.get("provider") or "copilot-deepseek"))
        amount = decimal_str(money(str(payload.get("usd") or "")), places=2)
        current = decimal_str(self._effective_paid_budget(self._quota_config()), places=2)
        return {
            "phrase": f"set {provider} budget to {amount}",
            "title": f"Change the {provider} budget to ${amount}?",
            "details": [f"Current paid overflow cap: ${current}", f"New cap: ${amount}"],
        }
